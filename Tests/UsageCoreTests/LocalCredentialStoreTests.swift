import Foundation
import XCTest
@testable import UsageCore

final class LocalCredentialStoreTests: XCTestCase {
    @MainActor
    func testCredentialCanBeReopenedReplacedAndRemovedWithPrivatePermissions() async throws {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? manager.removeItem(at: directory) }
        let store = LocalCredentialStore(directory: directory)
        XCTAssertNil(try store.read())
        try store.remove()

        try store.write("first-key")
        XCTAssertEqual(try LocalCredentialStore(directory: directory).read(), "first-key")
        try store.write("second-key")
        XCTAssertEqual(try store.read(), "second-key")

        let file = directory.appendingPathComponent("api-key")
        XCTAssertEqual(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        XCTAssertEqual(try manager.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(try manager.contentsOfDirectory(atPath: directory.path), ["api-key"])

        try store.remove()
        XCTAssertNil(try store.read())
        try store.remove()
    }
}
