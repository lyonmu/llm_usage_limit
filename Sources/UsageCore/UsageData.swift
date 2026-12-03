import Foundation

public enum QuotaPeriod: String, CaseIterable, Sendable {
    case rolling, weekly, monthly
}

public struct Quota: Decodable, Equatable, Sendable {
    public enum Status: String, Decodable, Sendable {
        case ok
        case rateLimited = "rate-limited"
    }

    public let status: Status
    public let percent: Int
    public let resetsAt: Date

    public var reachedLimit: Bool { status == .rateLimited || percent == 100 }
}

public struct QuotaSnapshot: Decodable, Equatable, Sendable {
    public let rolling: Quota
    public let weekly: Quota
    public let monthly: Quota

    public subscript(period: QuotaPeriod) -> Quota {
        switch period {
        case .rolling: rolling
        case .weekly: weekly
        case .monthly: monthly
        }
    }

    public var highest: QuotaPeriod {
        QuotaPeriod.allCases.reduce(.rolling) { best, next in
            self[next].percent > self[best].percent ? next : best
        }
    }

    static func decode(_ data: Data) throws -> Self {
        struct Response: Decodable {
            let usage: QuotaSnapshot
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = parseISO8601(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO 8601 date")
            }
            return date
        }

        let quota = try decoder.decode(Response.self, from: data).usage
        guard QuotaPeriod.allCases.allSatisfy({ (0...100).contains(quota[$0].percent) }) else {
            throw UsageFailure.invalidResponse
        }
        return quota
    }

    private static func parseISO8601(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}

public struct ModelUsage: Equatable, Identifiable, Sendable {
    public struct ID: Hashable, Sendable {
        public let provider: String
        public let model: String
    }

    public let id: ID
    public let requests: Int64
    public let tokens: Int64

    public var displayName: String {
        switch id.model {
        case "deepseek-v4.1-flash": "DeepSeek V4.1 Flash"
        case "glm-5.3": "GLM-5.3"
        case "grok-4.7": "Grok 4.7"
        default: id.model
        }
    }
}

public struct ModelDay: Equatable, Sendable {
    public let day: String
    public let leaders: [ModelUsage]
    public let totalRequests: Int64

    public func share(of model: ModelUsage) -> Double {
        guard totalRequests > 0 else { return 0 }
        return Double(model.requests) / Double(totalRequests)
    }
}

public enum UTCDay {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    public static func label(at date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func nextStart(after date: Date) -> Date {
        calendar.dateInterval(of: .day, for: date)?.end ?? date.addingTimeInterval(86_400)
    }
}
