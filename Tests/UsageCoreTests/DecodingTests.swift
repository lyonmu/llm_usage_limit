import Foundation
import XCTest
@testable import UsageCore

final class DecodingTests: XCTestCase {
    func testQuotaReadsBothISO8601FormatsAndChoosesFirstHighest() throws {
        let quota = try QuotaSnapshot.decode(fixture("quota.json"))
        XCTAssertEqual(quota.rolling.percent, 0)
        XCTAssertEqual(quota.weekly.percent, 100)
        XCTAssertTrue(quota.weekly.reachedLimit)
        XCTAssertEqual(quota.highest, .weekly)
        XCTAssertEqual(quota.rolling.resetsAt.timeIntervalSince1970.truncatingRemainder(dividingBy: 1), 0.125)
    }

    func testQuotaRejectsOutOfRangePercentage() throws {
        let original = try String(decoding: fixture("quota.json"), as: UTF8.self)
        let bad = Data(original.replacingOccurrences(of: "\"percent\":100", with: "\"percent\":101").utf8)
        XCTAssertThrowsError(try QuotaSnapshot.decode(bad))
    }

    func testModelAggregationUsesAllRequestsAsDenominator() throws {
        let csv = try String(decoding: fixture("usage.csv"), as: UTF8.self)
        let wireData = Data(csv.replacingOccurrences(of: "\n", with: "\r\n").utf8)
        let today = try ModelExport.decode(wireData, day: "2026-12-03")
        XCTAssertEqual(today.leaders.map(\.id.provider), ["open", "open", "other"])
        XCTAssertEqual(today.leaders.map(\.id.model), ["alpha", "beta", "alpha"])
        XCTAssertEqual(today.leaders.map(\.requests), [8, 4, 4])
        XCTAssertEqual(today.leaders.map(\.tokens), [40, 6, 5])
        XCTAssertEqual(today.totalRequests, 17)
        XCTAssertEqual(today.share(of: try XCTUnwrap(today.leaders.first)), 8.0 / 17.0)
    }

    func testCSVHeaderOnlyAndMalformedCSV() throws {
        let header = "\u{FEFF}day,provider,model,requests,input_tokens,output_tokens"
        let empty = try ModelExport.decode(Data(header.utf8), day: "2026-12-03")
        XCTAssertTrue(empty.leaders.isEmpty)
        XCTAssertThrowsError(try ModelExport.decode(Data((header + "\n2026-12-03,\"unclosed").utf8), day: empty.day))
    }

    func testUTCDayAndRetryAfter() {
        let lastSecond = Date(timeIntervalSince1970: 1_796_342_399)
        XCTAssertEqual(UTCDay.label(at: lastSecond), "2026-12-03")
        XCTAssertEqual(UTCDay.label(at: UTCDay.nextStart(after: lastSecond)), "2026-12-04")
        XCTAssertEqual(OpenCodeUsageClient.retryDate("30", now: lastSecond), lastSecond.addingTimeInterval(30))
        XCTAssertEqual(OpenCodeUsageClient.retryDate("Thu, 03 Dec 2026 23:59:59 GMT"), lastSecond)
        XCTAssertNil(OpenCodeUsageClient.retryDate("invalid"))
    }

    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")))
    }
}
