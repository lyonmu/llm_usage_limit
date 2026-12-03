import Foundation
import XCTest
@testable import UsageCore

final class ClientTests: XCTestCase {
    @MainActor
    func testOfficialRequestsSendRequiredHeadersAndDecodeSuccessfulResponses() async throws {
        let client = makeClient()
        let quotas = try await client.quotas(key: "valid")
        XCTAssertEqual(quotas.monthly.percent, 100)
        let models = try await client.models(key: "valid", day: "2026-12-03")
        XCTAssertEqual(models.totalRequests, 17)
    }

    @MainActor
    func testHTTPFailuresAndContentTypeAreMapped() async {
        let client = makeClient()
        await assertFailure(.invalidKey) { try await client.quotas(key: "unauthorized") }
        await assertFailure(.forbidden) { try await client.models(key: "forbidden", day: "2026-12-03") }
        await assertFailure(.http(503)) { try await client.quotas(key: "unavailable") }
        await assertFailure(.invalidResponse) { try await client.quotas(key: "wrong-content") }
        await assertFailure(.invalidKey) { try await client.quotas(key: "invalid\r\nheader") }

        do {
            _ = try await client.models(key: "limited", day: "2026-12-03")
            XCTFail("Expected a rate limit")
        } catch let UsageFailure.rateLimited(retryAt) {
            XCTAssertGreaterThan(retryAt ?? .distantPast, Date().addingTimeInterval(110))
        } catch {
            XCTFail("Unexpected failure: \(error)")
        }
    }

    private func makeClient() -> OpenCodeUsageClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [OpenCodeStub.self]
        return OpenCodeUsageClient(configuration: config)
    }

    @MainActor
    private func assertFailure<Value: Sendable>(_ expected: UsageFailure,
                     _ action: () async throws -> Value) async {
        do {
            _ = try await action()
            XCTFail("Expected \(expected)")
        } catch {
            XCTAssertEqual(error as? UsageFailure, expected)
        }
    }
}

private final class OpenCodeStub: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, request.httpMethod == "GET",
              let authorization = request.value(forHTTPHeaderField: "Authorization")
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let endpoint: (type: String, fixture: String)
        switch url.absoluteString {
        case "https://opencode.ai/inference/go/v1/usage": endpoint = ("application/json", "quota.json")
        case "https://opencode.ai/console/api/v2/usage/export?range=7d": endpoint = ("text/csv", "usage.csv")
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        guard request.value(forHTTPHeaderField: "Accept") == endpoint.type else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        var headers = ["Content-Type": "\(endpoint.type); charset=utf-8"]
        let status: Int
        switch authorization {
        case "Bearer valid": status = 200
        case "Bearer unauthorized": status = 401
        case "Bearer forbidden": status = 403
        case "Bearer unavailable": status = 503
        case "Bearer limited":
            status = 429
            headers["Retry-After"] = "120"
        case "Bearer wrong-content":
            status = 200
            headers["Content-Type"] = "text/html"
        default:
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if status == 200, let fixture = Bundle.module.url(forResource: endpoint.fixture, withExtension: nil,
                                                         subdirectory: "Fixtures"),
           let data = try? Data(contentsOf: fixture) {
            client?.urlProtocol(self, didLoad: data)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
