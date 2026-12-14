import Foundation
import XCTest
@testable import UsageCore

final class UsageStoreTests: XCTestCase {
    @MainActor
    func testIntervalsPersistAndManualRefreshResetsTheDeadline() async throws {
        let clock = TestClock()
        let defaults = try makeDefaults()
        let client = try TestClient()
        let keys = MemoryCredentials("go")
        let store = UsageStore(client: client, credentials: keys, defaults: defaults, now: { clock.date })
        await store.refresh(.quotas)?.value
        XCTAssertEqual(store.automaticDue(for: .quotas), clock.date.addingTimeInterval(3_600))
        store.setInterval(.daily)
        XCTAssertEqual(store.automaticDue(for: .quotas), clock.date.addingTimeInterval(86_400))
        store.setInterval(.weekly)
        XCTAssertEqual(store.automaticDue(for: .quotas), clock.date.addingTimeInterval(604_800))
        let reopened = UsageStore(client: client, credentials: keys, defaults: defaults)
        XCTAssertEqual(reopened.interval, .weekly)

        clock.date.addTimeInterval(50)
        await store.refresh(.quotas)?.value
        XCTAssertEqual(store.automaticDue(for: .quotas), clock.date.addingTimeInterval(604_800))
        let calls = await client.calls
        XCTAssertEqual(calls, [.quotas("go"), .quotas("go")])
    }

    @MainActor
    func testMenuBarPeriodDefaultsToRollingPersistsAndIgnoresInvalidValue() async throws {
        let client = try TestClient()
        let keys = MemoryCredentials("go")
        let defaults = try makeDefaults()
        let store = UsageStore(client: client, credentials: keys, defaults: defaults)
        XCTAssertEqual(store.menuBarPeriod, .rolling)

        store.setMenuBarPeriod(.monthly)
        XCTAssertEqual(store.menuBarPeriod, .monthly)
        let reopened = UsageStore(client: client, credentials: keys, defaults: defaults)
        XCTAssertEqual(reopened.menuBarPeriod, .monthly)
        // 纯展示设置，不应触发任何请求
        let calls = await client.calls
        XCTAssertTrue(calls.isEmpty)

        let invalid = try makeDefaults()
        invalid.set("yearly", forKey: "menuBarQuotaPeriod")
        let fallback = UsageStore(client: client, credentials: keys, defaults: invalid)
        XCTAssertEqual(fallback.menuBarPeriod, .rolling)
    }

    @MainActor
    func testModelQueriesOnlyWhenVisibleAndDropsPreviousUTCDay() async throws {
        let clock = TestClock()
        let client = try TestClient()
        let store = UsageStore(client: client, credentials: MemoryCredentials("go"),
                               defaults: try makeDefaults(), now: { clock.date })
        store.select(.models)
        XCTAssertNil(store.automaticDue(for: .models))
        store.showPanel(true)
        await store.refresh(.models)?.value
        let snapshot = try XCTUnwrap(store.modelSnapshot)
        XCTAssertEqual(snapshot.day, "2026-12-03")
        let calls = await client.calls
        XCTAssertEqual(calls.filter { if case .models = $0 { true } else { false } }, [.models("go", "2026-12-03")])

        store.showPanel(false)
        clock.date.addTimeInterval(1)
        store.showPanel(true)
        XCTAssertNil(store.modelSnapshot)
        XCTAssertEqual(store.automaticDue(for: .models), clock.date.addingTimeInterval(3_599))
        await store.refresh(.models)?.value
        XCTAssertEqual(store.modelSnapshot?.day, "2026-12-04")
    }

    @MainActor
    func testOneCredentialValidatesBothEndpointsAndKeepsPermissionFailuresSeparate() async throws {
        let client = try TestClient(modelForbiddenKey: "first")
        let keys = MemoryCredentials(nil)
        let store = UsageStore(client: client, credentials: keys, defaults: try makeDefaults())
        try await store.saveCredential(" first\n")
        XCTAssertEqual(keys.value, "first")
        XCTAssertEqual(store.apiKey, "first")
        XCTAssertNotNil(store.quotaSnapshot)
        XCTAssertNil(store.modelSnapshot)
        XCTAssertEqual(store.feed(.models).failure, .forbidden)

        try await store.saveCredential("shared")
        XCTAssertEqual(store.apiKey, "shared")
        XCTAssertNotNil(store.quotaSnapshot)
        XCTAssertNotNil(store.modelSnapshot)
        XCTAssertNil(store.feed(.models).failure)
        let calls = await client.calls
        XCTAssertEqual(calls.count, 4)
        XCTAssertTrue(calls.contains(.quotas("shared")))
        XCTAssertTrue(calls.contains { if case .models("shared", _) = $0 { true } else { false } })

        try store.removeCredential()
        XCTAssertNil(keys.value)
        XCTAssertNil(store.apiKey)
        XCTAssertNil(store.quotaSnapshot)
        XCTAssertNil(store.modelSnapshot)
    }

    @MainActor
    func testModelsOnlyCredentialDoesNotRequireGoSubscription() async throws {
        let client = try TestClient(quotaForbiddenKey: "models-only")
        let keys = MemoryCredentials(nil)
        let store = UsageStore(client: client, credentials: keys, defaults: try makeDefaults())
        try await store.saveCredential("models-only")
        XCTAssertEqual(keys.value, "models-only")
        XCTAssertEqual(store.feed(.quotas).failure, .forbidden)
        XCTAssertNotNil(store.modelSnapshot)
    }

    @MainActor
    func testRetryAfterBlocksManualAndAutomaticRequests() async throws {
        let clock = TestClock()
        let retryAt = clock.date.addingTimeInterval(7_200)
        let client = try TestClient(quotaRetryAt: retryAt)
        let store = UsageStore(client: client, credentials: MemoryCredentials("go"),
                               defaults: try makeDefaults(), now: { clock.date })
        await store.refresh(.quotas)?.value
        XCTAssertEqual(store.feed(.quotas).failure, .rateLimited(retryAt: retryAt))
        XCTAssertEqual(store.automaticDue(for: .quotas), retryAt)
        XCTAssertNil(store.refresh(.quotas))
        clock.date = retryAt
        await store.refresh(.quotas)?.value
        let calls = await client.calls
        XCTAssertEqual(calls.count, 2)
    }

    @MainActor
    func testCredentialReplacementIgnoresLateResponseAndFailureKeepsSavedKey() async throws {
        let client = try TestClient(waitForOldKey: true)
        let keys = MemoryCredentials("old")
        let store = UsageStore(client: client, credentials: keys, defaults: try makeDefaults())
        let original = try XCTUnwrap(store.refresh(.quotas))
        await client.waitForOldRequest()
        try await store.saveCredential("new")
        let new = try XCTUnwrap(store.quotaSnapshot)
        await client.finishOldRequest()
        await original.value
        XCTAssertEqual(store.quotaSnapshot, new)
        XCTAssertNil(store.feed(.quotas).failure)
        do {
            try await store.saveCredential("invalid")
            XCTFail("Expected a rejected credential")
        } catch let failure as UsageFailure {
            XCTAssertEqual(failure, .invalidKey)
        }
        XCTAssertEqual(keys.value, "new")
        XCTAssertEqual(store.quotaSnapshot, new)
    }

    private func makeDefaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "UsageCoreTests.\(UUID())"))
    }
}

@MainActor
private final class TestClock {
    var date = Date(timeIntervalSince1970: 1_796_342_399)
}

@MainActor
private final class MemoryCredentials: CredentialStoring {
    var value: String?

    init(_ value: String?) { self.value = value }

    func read() throws -> String? { value }
    func write(_ value: String) throws { self.value = value }
    func remove() throws { value = nil }
}

private actor TestClient: UsageProviding {
    enum Call: Equatable {
        case quotas(String)
        case models(String, String)
    }

    private(set) var calls: [Call] = []
    private let quotaResponse: QuotaSnapshot
    private let modelForbiddenKey: String?
    private let quotaForbiddenKey: String?
    private let quotaRetryAt: Date?
    private let waitForOldKey: Bool
    private var oldRequest: CheckedContinuation<QuotaSnapshot, Error>?
    private var oldRequestStarted: CheckedContinuation<Void, Never>?

    init(modelForbiddenKey: String? = nil, quotaForbiddenKey: String? = nil, quotaRetryAt: Date? = nil, waitForOldKey: Bool = false) throws {
        let fixture = try XCTUnwrap(Bundle.module.url(forResource: "quota", withExtension: "json",
                                                      subdirectory: "Fixtures"))
        quotaResponse = try QuotaSnapshot.decode(Data(contentsOf: fixture))
        self.modelForbiddenKey = modelForbiddenKey
        self.quotaForbiddenKey = quotaForbiddenKey
        self.quotaRetryAt = quotaRetryAt
        self.waitForOldKey = waitForOldKey
    }

    func quotas(key: String) async throws -> QuotaSnapshot {
        calls.append(.quotas(key))
        if waitForOldKey && key == "old" {
            return try await withCheckedThrowingContinuation { continuation in
                oldRequest = continuation
                oldRequestStarted?.resume()
                oldRequestStarted = nil
            }
        }
        if key == "invalid" { throw UsageFailure.invalidKey }
        if key == quotaForbiddenKey { throw UsageFailure.forbidden }
        if let quotaRetryAt { throw UsageFailure.rateLimited(retryAt: quotaRetryAt) }
        return quotaResponse
    }

    func models(key: String, day: String) async throws -> ModelDay {
        calls.append(.models(key, day))
        if key == "invalid" { throw UsageFailure.invalidKey }
        if key == modelForbiddenKey { throw UsageFailure.forbidden }
        return ModelDay(day: day, leaders: [], totalRequests: 0)
    }

    func waitForOldRequest() async {
        if oldRequest != nil { return }
        await withCheckedContinuation { oldRequestStarted = $0 }
    }

    func finishOldRequest() {
        oldRequest?.resume(throwing: UsageFailure.offline)
        oldRequest = nil
    }
}
