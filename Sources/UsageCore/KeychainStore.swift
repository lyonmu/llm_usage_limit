import Foundation
import Security

public enum CredentialKind: String, CaseIterable, Sendable {
    case go, console
}

@MainActor
public protocol CredentialStoring {
    func read(_ kind: CredentialKind) throws -> String?
    func write(_ value: String, for kind: CredentialKind) throws
    func remove(_ kind: CredentialKind) throws
}

@MainActor
public struct KeychainStore: CredentialStoring {
    private let service: String

    public init(service: String) {
        self.service = service
    }

    public func read(_ kind: CredentialKind) throws -> String? {
        var query = attributes(for: kind)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try requireSuccess(status)
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            throw UsageFailure.keychain(errSecDecode)
        }
        return value
    }

    public func write(_ value: String, for kind: CredentialKind) throws {
        var item = attributes(for: kind)
        let changes = [kSecValueData as String: Data(value.utf8)]
        let status = SecItemUpdate(item as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            item.merge(changes) { _, new in new }
            try requireSuccess(SecItemAdd(item as CFDictionary, nil))
        } else {
            try requireSuccess(status)
        }
    }

    public func remove(_ kind: CredentialKind) throws {
        let status = SecItemDelete(attributes(for: kind) as CFDictionary)
        if status != errSecItemNotFound { try requireSuccess(status) }
    }

    private func attributes(for kind: CredentialKind) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: kind.rawValue,
            kSecAttrSynchronizable as String: false,
        ]
    }

    private func requireSuccess(_ status: OSStatus) throws {
        if status != errSecSuccess { throw UsageFailure.keychain(status) }
    }
}
