import Combine
import Foundation

public enum UsageTab: String, CaseIterable, Sendable {
    case quotas, models
}

public enum RefreshInterval: String, CaseIterable, Sendable {
    case hourly, daily, weekly

    public var seconds: TimeInterval {
        switch self {
        case .hourly: 3_600
        case .daily: 86_400
        case .weekly: 604_800
        }
    }
}

public struct UsageFeed: Equatable, Sendable {
    public enum Snapshot: Equatable, Sendable {
        case quotas(QuotaSnapshot)
        case models(ModelDay)
    }

    public fileprivate(set) var snapshot: Snapshot?
    public fileprivate(set) var updatedAt: Date?
    public fileprivate(set) var lastAttemptAt: Date?
    public fileprivate(set) var isLoading = false
    public fileprivate(set) var failure: UsageFailure?
}

@MainActor
public final class UsageStore: ObservableObject {
    @Published public private(set) var tab: UsageTab = .quotas
    @Published public private(set) var interval: RefreshInterval
    @Published public private(set) var menuBarPeriod: QuotaPeriod
    @Published public private(set) var isValidating = false
    @Published public private(set) var apiKey: String?
    @Published public private(set) var credentialFailure: UsageFailure?
    @Published private var feeds: [UsageTab: UsageFeed] = [:]

    private let client: any UsageProviding
    private let credentials: any CredentialStoring
    private let defaults: UserDefaults
    private let now: () -> Date
    private var panelVisible = false
    private var started = false
    private var timer: Task<Void, Never>?
    private var pending: [UsageTab: (id: UUID, task: Task<Void, Never>)] = [:]

    private static let intervalKey = "automaticRequestInterval"
    private static let menuBarPeriodKey = "menuBarQuotaPeriod"

    public init(client: any UsageProviding, credentials: any CredentialStoring,
                defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() }) {
        self.client = client
        self.credentials = credentials
        self.defaults = defaults
        self.now = now
        interval = defaults.string(forKey: Self.intervalKey).flatMap(RefreshInterval.init(rawValue:)) ?? .hourly
        menuBarPeriod = defaults.string(forKey: Self.menuBarPeriodKey).flatMap(QuotaPeriod.init(rawValue:)) ?? .rolling
        do {
            apiKey = try credentials.read()
        } catch {
            credentialFailure = UsageFailure.classify(error)
        }
    }

    public func feed(_ tab: UsageTab) -> UsageFeed {
        feeds[tab] ?? UsageFeed()
    }

    public var quotaSnapshot: QuotaSnapshot? {
        guard case let .quotas(snapshot) = feed(.quotas).snapshot else { return nil }
        return snapshot
    }

    public var modelSnapshot: ModelDay? {
        guard case let .models(snapshot) = feed(.models).snapshot else { return nil }
        return snapshot
    }

    public func start() {
        started = true
        tick()
    }

    public func showPanel(_ visible: Bool) {
        panelVisible = visible
        tick()
    }

    public func select(_ tab: UsageTab) {
        self.tab = tab
        tick()
    }

    public func setInterval(_ interval: RefreshInterval) {
        self.interval = interval
        defaults.set(interval.rawValue, forKey: Self.intervalKey)
        tick()
    }

    public func setMenuBarPeriod(_ period: QuotaPeriod) {
        menuBarPeriod = period
        defaults.set(period.rawValue, forKey: Self.menuBarPeriodKey)
    }

    public func tick() {
        let date = now()
        discardOldModels(at: date)
        for tab in UsageTab.allCases {
            if let due = automaticDue(for: tab), due <= date {
                _ = request(tab, at: date)
            }
        }
        schedule()
    }

    @discardableResult
    public func refresh(_ tab: UsageTab) -> Task<Void, Never>? {
        let date = now()
        discardOldModels(at: date)
        if let retry = retryAt(for: tab), retry > date { return nil }
        let task = request(tab, at: date)
        schedule()
        return task
    }

    public func saveCredential(_ rawValue: String) async throws {
        guard !isValidating else { throw UsageFailure.validationInProgress }
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw UsageFailure.invalidKey }
        isValidating = true
        defer { isValidating = false }

        let startedAt = now()
        async let quota = Self.fetchResult(client, tab: .quotas, key: value, at: startedAt)
        async let models = Self.fetchResult(client, tab: .models, key: value, at: startedAt)
        let (quotaResult, modelResult) = await (quota, models)
        try Task.checkCancellation()
        if case let .failure(failure) = quotaResult, case .failure = modelResult {
            throw failure
        }

        try credentials.write(value)
        apiKey = value
        credentialFailure = nil
        for tab in UsageTab.allCases { reset(tab) }
        let completedAt = now()
        for (tab, result) in [(UsageTab.quotas, quotaResult), (.models, modelResult)] {
            updateFeed(tab) { $0.lastAttemptAt = startedAt }
            applyResult(result, tab: tab, at: completedAt)
        }
        tick()
    }

    public func removeCredential() throws {
        guard !isValidating else { throw UsageFailure.validationInProgress }
        try credentials.remove()
        apiKey = nil
        credentialFailure = nil
        for tab in UsageTab.allCases { reset(tab) }
        tick()
    }

    func automaticDue(for tab: UsageTab) -> Date? {
        let state = feed(tab)
        guard apiKey != nil, !state.isLoading, state.failure?.blocksAutomaticRequests != true,
              tab == .quotas || (panelVisible && self.tab == .models)
        else { return nil }

        let due = state.lastAttemptAt?.addingTimeInterval(interval.seconds) ?? .distantPast
        return max(due, retryAt(for: tab) ?? .distantPast)
    }

    private func retryAt(for tab: UsageTab) -> Date? {
        if case let .rateLimited(retryAt) = feed(tab).failure { return retryAt }
        return nil
    }

    private func request(_ tab: UsageTab, at date: Date) -> Task<Void, Never>? {
        if let task = pending[tab]?.task { return task }
        guard let key = apiKey else { return nil }
        let id = UUID()
        updateFeed(tab) {
            $0.lastAttemptAt = date
            $0.isLoading = true
        }
        let task = Task { [weak self, client] in
            let result = await Self.fetchResult(client, tab: tab, key: key, at: date)
            self?.finish(tab, id: id, result: result)
        }
        pending[tab] = (id, task)
        return task
    }

    private static func fetchResult(_ client: any UsageProviding, tab: UsageTab,
                                    key: String, at date: Date) async -> Result<UsageFeed.Snapshot, UsageFailure> {
        do {
            switch tab {
            case .quotas: return .success(.quotas(try await client.quotas(key: key)))
            case .models: return .success(.models(try await client.models(key: key, day: UTCDay.label(at: date))))
            }
        } catch {
            return .failure(UsageFailure.classify(error))
        }
    }

    private func finish(_ tab: UsageTab, id: UUID, result: Result<UsageFeed.Snapshot, UsageFailure>) {
        guard pending[tab]?.id == id else { return }
        pending[tab] = nil
        applyResult(result, tab: tab, at: now())
        tick()
    }

    private func applyResult(_ result: Result<UsageFeed.Snapshot, UsageFailure>, tab: UsageTab, at date: Date) {
        updateFeed(tab) {
            $0.isLoading = false
            switch result {
            case let .success(snapshot):
                $0.snapshot = snapshot
                $0.updatedAt = date
                $0.failure = nil
            case let .failure(failure):
                $0.failure = failure
            }
        }
    }

    private func discardOldModels(at date: Date) {
        guard let modelSnapshot, modelSnapshot.day != UTCDay.label(at: date) else { return }
        updateFeed(.models) {
            $0.snapshot = nil
            $0.updatedAt = nil
        }
    }

    private func reset(_ tab: UsageTab) {
        pending.removeValue(forKey: tab)?.task.cancel()
        feeds[tab] = nil
    }

    private func updateFeed(_ tab: UsageTab, _ apply: (inout UsageFeed) -> Void) {
        var state = feed(tab)
        apply(&state)
        feeds[tab] = state
    }

    private func schedule() {
        guard started else { return }
        timer?.cancel()
        let date = now()
        var candidates = UsageTab.allCases.compactMap { automaticDue(for: $0) }
        if panelVisible && tab == .models { candidates.append(UTCDay.nextStart(after: date)) }
        guard let due = candidates.min() else {
            timer = nil
            return
        }
        // Clamp the sleep to one week even if the server sends a distant Retry-After.
        let delay = min(RefreshInterval.weekly.seconds, max(0.05, due.timeIntervalSince(date)))
        timer = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch {
                return
            }
            self?.tick()
        }
    }
}
