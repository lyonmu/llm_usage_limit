import Foundation

enum ModelExport {
    static func decode(_ data: Data, day: String) throws -> ModelDay {
        guard var content = String(data: data, encoding: .utf8) else {
            throw UsageFailure.invalidResponse
        }
        if content.first == "\u{FEFF}" { content.removeFirst() }
        var csv = CSV(content)
        guard let header = try csv.next(), Set(header).count == header.count,
              let date = header.firstIndex(of: "day"),
              let provider = header.firstIndex(of: "provider"),
              let model = header.firstIndex(of: "model"),
              let requests = header.firstIndex(of: "requests"),
              let input = header.firstIndex(of: "input_tokens"),
              let output = header.firstIndex(of: "output_tokens")
        else { throw UsageFailure.invalidResponse }

        var totals: [ModelUsage.ID: ModelUsage] = [:]
        var totalRequests: Int64 = 0
        while let row = try csv.next() {
            guard row != [""] else { continue }
            guard row.count == header.count else { throw UsageFailure.invalidResponse }
            guard row[date] == day else { continue }
            guard !row[provider].isEmpty, !row[model].isEmpty,
                  let count = Int64(row[requests]), count >= 0,
                  let inputTokens = Int64(row[input]), inputTokens >= 0,
                  let outputTokens = Int64(row[output]), outputTokens >= 0
            else { throw UsageFailure.invalidResponse }

            let id = ModelUsage.ID(provider: row[provider], model: row[model])
            let previous = totals[id]
            totals[id] = try ModelUsage(
                id: id,
                requests: add(previous?.requests ?? 0, count),
                tokens: add(previous?.tokens ?? 0, add(inputTokens, outputTokens))
            )
            totalRequests = try add(totalRequests, count)
        }

        let leaders = totals.values.filter { $0.requests > 0 }.sorted {
            if $0.requests != $1.requests { return $0.requests > $1.requests }
            return ($0.id.provider, $0.id.model) < ($1.id.provider, $1.id.model)
        }
        return ModelDay(day: day, leaders: Array(leaders.prefix(3)), totalRequests: totalRequests)
    }

    private static func add(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
        let (sum, overflow) = lhs.addingReportingOverflow(rhs)
        guard !overflow else { throw UsageFailure.invalidResponse }
        return sum
    }
}

private struct CSV {
    private enum FieldState {
        case start, unquoted, quoted, closedQuote
    }

    private var characters: String.Iterator

    init(_ content: String) {
        characters = content.makeIterator()
    }

    mutating func next() throws -> [String]? {
        var fields: [String] = []
        var field = ""
        var state: FieldState = .start
        var readCharacter = false

        while let character = characters.next() {
            readCharacter = true
            switch (state, character) {
            case (.start, "\""):
                state = .quoted
            case (.quoted, "\""):
                state = .closedQuote
            case (.closedQuote, "\""):
                field.append(character)
                state = .quoted
            case (.quoted, _):
                field.append(character)
            case (_, ","):
                fields.append(field)
                field = ""
                state = .start
            case (_, "\n"), (_, "\r"), (_, "\r\n"):
                fields.append(field)
                return fields
            case (.closedQuote, _), (.unquoted, "\""):
                throw UsageFailure.invalidResponse
            case (.start, _), (.unquoted, _):
                field.append(character)
                state = .unquoted
            }
        }

        guard readCharacter else { return nil }
        guard state != .quoted else { throw UsageFailure.invalidResponse }
        fields.append(field)
        return fields
    }
}
