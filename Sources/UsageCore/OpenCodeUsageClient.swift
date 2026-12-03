import Foundation

public enum UsageFailure: Error, Equatable, Sendable {
    case invalidKey
    case forbidden
    case rateLimited(retryAt: Date?)
    case invalidResponse
    case offline
    case timeout
    case http(Int)
    case network
    case credentialStorage
    case validationInProgress

    public var blocksAutomaticRequests: Bool {
        switch self {
        case .invalidKey, .forbidden, .credentialStorage: true
        default: false
        }
    }

    public static func classify(_ error: Error) -> Self {
        if let failure = error as? Self { return failure }
        guard let urlError = error as? URLError else { return .network }
        switch urlError.code {
        case .notConnectedToInternet, .networkConnectionLost: return .offline
        case .timedOut: return .timeout
        default: return .network
        }
    }
}

public protocol UsageProviding: Sendable {
    func quotas(key: String) async throws -> QuotaSnapshot
    func models(key: String, day: String) async throws -> ModelDay
}

public final class OpenCodeUsageClient: UsageProviding {
    private let session: URLSession

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    public func quotas(key: String) async throws -> QuotaSnapshot {
        let data = try await get(.quotas, key: key)
        do {
            return try QuotaSnapshot.decode(data)
        } catch {
            throw UsageFailure.invalidResponse
        }
    }

    public func models(key: String, day: String) async throws -> ModelDay {
        try await ModelExport.decode(get(.models, key: key), day: day)
    }

    private enum Endpoint {
        case quotas, models

        var url: URL {
            switch self {
            case .quotas: URL(string: "https://opencode.ai/inference/go/v1/usage")!
            case .models: URL(string: "https://opencode.ai/console/api/v2/usage/export?range=7d")!
            }
        }

        var contentType: String {
            switch self {
            case .quotas: "application/json"
            case .models: "text/csv"
            }
        }
    }

    private func get(_ endpoint: Endpoint, key: String) async throws -> Data {
        guard !key.isEmpty, key.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else {
            throw UsageFailure.invalidKey
        }

        var request = URLRequest(url: endpoint.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "GET"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue(endpoint.contentType, forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw UsageFailure.invalidResponse }
        switch response.statusCode {
        case 200:
            guard response.mimeType == endpoint.contentType else { throw UsageFailure.invalidResponse }
            return data
        case 401: throw UsageFailure.invalidKey
        case 403: throw UsageFailure.forbidden
        case 429:
            throw UsageFailure.rateLimited(retryAt: Self.retryDate(response.value(forHTTPHeaderField: "Retry-After")))
        default: throw UsageFailure.http(response.statusCode)
        }
    }

    static func retryDate(_ value: String?, now: Date = Date()) -> Date? {
        guard let value else { return nil }
        let text = value.trimmingCharacters(in: .whitespaces)
        if let seconds = UInt64(text) { return now.addingTimeInterval(Double(seconds)) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)!
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss z"
        return formatter.date(from: text)
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}
