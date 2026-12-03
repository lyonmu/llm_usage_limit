import Darwin
import Foundation

@MainActor
public protocol CredentialStoring {
    func read() throws -> String?
    func write(_ value: String) throws
    func remove() throws
}

@MainActor
public struct LocalCredentialStore: CredentialStoring {
    private let directory: URL
    private var file: URL { directory.appendingPathComponent("api-key") }

    public init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenCodeUsage", isDirectory: true)
    }

    public func read() throws -> String? {
        do {
            let value = try String(contentsOf: file, encoding: .utf8)
            guard !value.isEmpty else { throw UsageFailure.credentialStorage }
            return value
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            throw UsageFailure.credentialStorage
        }
    }

    public func write(_ value: String) throws {
        let manager = FileManager.default
        let temp = directory.appendingPathComponent(".\(UUID().uuidString)")
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
            try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
            guard manager.createFile(atPath: temp.path, contents: nil,
                                     attributes: [.posixPermissions: 0o600]) else {
                throw UsageFailure.credentialStorage
            }
            defer { try? manager.removeItem(at: temp) }
            try Data(value.utf8).write(to: temp)
            guard rename(temp.path, file.path) == 0 else { throw UsageFailure.credentialStorage }
        } catch {
            throw UsageFailure.credentialStorage
        }
    }

    public func remove() throws {
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
            return
        } catch {
            throw UsageFailure.credentialStorage
        }
    }
}
