import Foundation
import CryptoKit

/// Distinguishes which isolated vault context is currently unlocked in memory.
public enum VaultScope: String, Codable, Sendable, Equatable {
    case primary
    case decoy
}

/// Codable Keychain envelope storing PBKDF2 parameters and the AES-GCM wrapped 256-bit Vault Master Key.
/// Plaintext PIN and raw master key are NEVER persisted here.
public struct WrappedVaultCredential: Codable, Sendable {
    public let formatVersion: Int
    public let partitionID: String
    public let pbkdf2Salt: Data
    public let pbkdf2Iterations: Int
    public let wrappedMasterKey: Data
    public let pinLength: Int
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        formatVersion: Int = 1,
        partitionID: String,
        pbkdf2Salt: Data,
        pbkdf2Iterations: Int,
        wrappedMasterKey: Data,
        pinLength: Int,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.formatVersion = formatVersion
        self.partitionID = partitionID
        self.pbkdf2Salt = pbkdf2Salt
        self.pbkdf2Iterations = pbkdf2Iterations
        self.wrappedMasterKey = wrappedMasterKey
        self.pinLength = pinLength
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Creates a brand new credential with a fresh random partition ID, 32-byte salt, and random 256-bit VMK.
    public static func createNew(
        pin: String,
        scope: VaultScope,
        iterations: Int = CryptoEngine.defaultPBKDF2Iterations
    ) throws -> (credential: WrappedVaultCredential, masterKey: SymmetricKey) {
        let salt = try CryptoEngine.randomBytes(count: 32)
        let partitionEntropy = try CryptoEngine.randomBytes(count: 12)
        let partitionID = partitionEntropy.map { String(format: "%02x", $0) }.joined()
        let masterKey = try CryptoEngine.generateMasterKey()

        let kek = try CryptoEngine.deriveKeyPBKDF2(
            secret: pin,
            salt: salt,
            iterations: iterations
        )
        let masterKeyRaw = masterKey.withUnsafeBytes { Data($0) }
        let aad = credentialAAD(partitionID: partitionID, scope: scope)
        let wrapped = try CryptoEngine.seal(plaintext: masterKeyRaw, using: kek, aad: aad)

        let credential = WrappedVaultCredential(
            partitionID: partitionID,
            pbkdf2Salt: salt,
            pbkdf2Iterations: iterations,
            wrappedMasterKey: wrapped,
            pinLength: pin.count
        )
        return (credential, masterKey)
    }

    /// Attempts to unwrap the 256-bit Vault Master Key using the candidate PIN.
    /// Throws `CryptoEngineError.authenticationFailed` if the PIN is wrong or envelope was tampered with.
    public func unwrapMasterKey(pin: String, scope: VaultScope) throws -> SymmetricKey {
        let kek = try CryptoEngine.deriveKeyPBKDF2(
            secret: pin,
            salt: pbkdf2Salt,
            iterations: pbkdf2Iterations
        )
        let aad = Self.credentialAAD(partitionID: partitionID, scope: scope)
        let rawKey = try CryptoEngine.open(
            combinedCiphertext: wrappedMasterKey,
            using: kek,
            aad: aad
        )
        return SymmetricKey(data: rawKey)
    }

    /// Re-wraps an existing Vault Master Key under a new PIN and fresh random salt without re-encrypting vault files.
    public func rewrapped(
        withNewPIN newPIN: String,
        currentPIN: String,
        scope: VaultScope
    ) throws -> WrappedVaultCredential {
        let masterKey = try unwrapMasterKey(pin: currentPIN, scope: scope)
        let newSalt = try CryptoEngine.randomBytes(count: 32)
        let newKEK = try CryptoEngine.deriveKeyPBKDF2(
            secret: newPIN,
            salt: newSalt,
            iterations: pbkdf2Iterations
        )
        let rawKey = masterKey.withUnsafeBytes { Data($0) }
        let aad = Self.credentialAAD(partitionID: partitionID, scope: scope)
        let newWrapped = try CryptoEngine.seal(plaintext: rawKey, using: newKEK, aad: aad)

        return WrappedVaultCredential(
            formatVersion: formatVersion,
            partitionID: partitionID,
            pbkdf2Salt: newSalt,
            pbkdf2Iterations: pbkdf2Iterations,
            wrappedMasterKey: newWrapped,
            pinLength: newPIN.count,
            createdAt: createdAt,
            updatedAt: Date()
        )
    }

    private static func credentialAAD(partitionID: String, scope: VaultScope) -> Data {
        Data("com.ardacode.secretbox.vmk.\(scope.rawValue).\(partitionID)".utf8)
    }
}

/// Persistent failed-PIN counter and progressive backoff policy stored in Keychain so force-quitting never resets cooldowns.
/// Policy guarantees: NEVER wipes user files on failed PIN attempts.
public struct BackoffPolicyState: Codable, Sendable, Equatable {
    public var consecutiveFailures: Int
    public var lockedUntil: Date?
    public var lastFailureAt: Date?

    public init(consecutiveFailures: Int = 0, lockedUntil: Date? = nil, lastFailureAt: Date? = nil) {
        self.consecutiveFailures = consecutiveFailures
        self.lockedUntil = lockedUntil
        self.lastFailureAt = lastFailureAt
    }

    public func remainingLockoutSeconds(at now: Date = Date()) -> TimeInterval {
        guard let lockedUntil else { return 0 }
        return max(0, lockedUntil.timeIntervalSince(now))
    }

    public func isLockedOut(at now: Date = Date()) -> Bool {
        remainingLockoutSeconds(at: now) > 0
    }

    /// Progressive lockout schedule:
    /// Attempts 1..4: 0s cooldown
    /// Attempt 5    : 30s
    /// Attempt 6    : 60s
    /// Attempt 7    : 300s (5 min)
    /// Attempt 8    : 900s (15 min)
    /// Attempt 9+   : 3600s (60 min)
    public mutating func registerFailure(at now: Date = Date()) {
        consecutiveFailures += 1
        lastFailureAt = now
        let penaltySeconds: TimeInterval
        switch consecutiveFailures {
        case ..<5:
            penaltySeconds = 0
        case 5:
            penaltySeconds = 30
        case 6:
            penaltySeconds = 60
        case 7:
            penaltySeconds = 300
        case 8:
            penaltySeconds = 900
        default:
            penaltySeconds = 3600
        }

        if penaltySeconds > 0 {
            lockedUntil = now.addingTimeInterval(penaltySeconds)
        } else {
            lockedUntil = nil
        }
    }

    public mutating func reset() {
        consecutiveFailures = 0
        lockedUntil = nil
        lastFailureAt = nil
    }
}
