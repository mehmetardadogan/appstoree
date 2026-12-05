import Foundation
import Security
import LocalAuthentication

public enum KeychainError: LocalizedError, Equatable {
    case unexpectedStatus(OSStatus)
    case itemNotFound
    case accessControlCreationFailed

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain error (\(status))."
        case .itemNotFound:
            return "Requested security item was not found in Keychain."
        case .accessControlCreationFailed:
            return "Could not configure hardware Keychain access policy."
        }
    }
}

/// Protocol enabling deterministic unit testing while using hardware-backed iOS Keychain in production.
public protocol KeychainStoreProtocol: Sendable {
    func save(_ data: Data, account: String, requireBiometrics: Bool) throws
    func load(account: String, authenticationContext: LAContext?) throws -> Data?
    func delete(account: String) throws
    func deleteAll() throws
}

/// Production Keychain service enforcing `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` (never synced to iCloud Keychain or unencrypted backups).
public final class SystemKeychainService: KeychainStoreProtocol, Sendable {
    public static let shared = SystemKeychainService()
    private let serviceName: String

    public init(serviceName: String = "com.ardacode.secretbox.keychain") {
        self.serviceName = serviceName
    }

    public func save(_ data: Data, account: String, requireBiometrics: Bool = false) throws {
        try? delete(account: account)

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecValueData as String: data
        ]

        if requireBiometrics {
            var unmanagedError: Unmanaged<CFError>?
            guard let accessControl = SecAccessControlCreateWithFlags(
                nil,
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                .biometryCurrentSet,
                &unmanagedError
            ) else {
                SafeLogger.record(.security, eventCode: "keychain_acl_failed", isError: true)
                throw KeychainError.accessControlCreationFailed
            }
            query[kSecAttrAccessControl as String] = accessControl
        } else {
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        }

        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            SafeLogger.record(.security, eventCode: "keychain_save_failed", isError: true)
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func load(account: String, authenticationContext: LAContext? = nil) throws -> Data? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        if let authenticationContext {
            query[kSecUseAuthenticationContext as String] = authenticationContext
        }

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
        return item as? Data
    }

    public func delete(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    public func deleteAll() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.unexpectedStatus(status)
        }
    }
}

/// Thread-safe in-memory Keychain double strictly for unit testing without simulator entitlement friction.
public final class InMemoryKeychainService: KeychainStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: (data: Data, biometric: Bool)] = [:]
    public var simulateBiometricFailure = false

    public init() {}

    public func save(_ data: Data, account: String, requireBiometrics: Bool = false) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[account] = (data, requireBiometrics)
    }

    public func load(account: String, authenticationContext: LAContext? = nil) throws -> Data? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = storage[account] else { return nil }
        if entry.biometric && simulateBiometricFailure {
            throw KeychainError.unexpectedStatus(errSecAuthFailed)
        }
        return entry.data
    }

    public func delete(account: String) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: account)
    }

    public func deleteAll() throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
    }
}
