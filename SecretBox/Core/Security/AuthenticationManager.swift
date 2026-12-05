import Foundation
import CryptoKit
import LocalAuthentication
import Observation

public enum BiometricType: Sendable, Equatable {
    case none
    case faceID
    case touchID
    case opticID
}

public protocol BiometricAuthenticatorProtocol: Sendable {
    func availableBiometricType() -> BiometricType
    func authenticate(reason: String) async throws -> LAContext
}

public struct SystemBiometricAuthenticator: BiometricAuthenticatorProtocol {
    public init() {}

    public func availableBiometricType() -> BiometricType {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }
        switch context.biometryType {
        case .faceID:
            return .faceID
        case .touchID:
            return .touchID
        case .opticID:
            return .opticID
        case .none:
            return .none
        @unknown default:
            return .none
        }
    }

    public func authenticate(reason: String) async throws -> LAContext {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        let success = try await context.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics,
            localizedReason: reason
        )
        guard success else {
            throw AuthError.biometricAuthenticationFailed
        }
        return context
    }
}

public enum AuthError: LocalizedError, Equatable {
    case invalidPINFormat
    case pinMismatchConfirmation
    case duplicateVaultPIN
    case vaultNotConfigured
    case incorrectPIN(remainingLockoutSeconds: Int, attempts: Int)
    case lockedOut(remainingSeconds: Int)
    case biometricUnavailable
    case biometricAuthenticationFailed
    case internalKeychainFailure

    public var errorDescription: String? {
        switch self {
        case .invalidPINFormat:
            return String(localized: "auth.error.pin_format", defaultValue: "PIN must contain 6 to 8 digits.")
        case .pinMismatchConfirmation:
            return String(localized: "auth.error.pin_mismatch", defaultValue: "Entered PIN codes do not match.")
        case .duplicateVaultPIN:
            return String(localized: "auth.error.duplicate_pin", defaultValue: "Alternative vault PIN must be different from your primary PIN.")
        case .vaultNotConfigured:
            return String(localized: "auth.error.not_configured", defaultValue: "Vault has not been initialized yet.")
        case .incorrectPIN(let cooldown, _):
            if cooldown > 0 {
                return String(localized: "auth.error.incorrect_locked", defaultValue: "Incorrect PIN. Please wait \(cooldown) seconds.")
            }
            return String(localized: "auth.error.incorrect", defaultValue: "Incorrect PIN. Please try again.")
        case .lockedOut(let remaining):
            return String(localized: "auth.error.locked_out", defaultValue: "Too many attempts. Try again in \(remaining) seconds.")
        case .biometricUnavailable:
            return String(localized: "auth.error.biometric_unavailable", defaultValue: "Biometric authentication is not available on this device.")
        case .biometricAuthenticationFailed:
            return String(localized: "auth.error.biometric_failed", defaultValue: "Face ID authentication did not succeed.")
        case .internalKeychainFailure:
            return String(localized: "auth.error.keychain", defaultValue: "Secure Keychain storage could not be accessed.")
        }
    }
}

/// Active unlocked session holding derived domain keys strictly in volatile RAM until locked.
public struct UnlockedVaultSession: Sendable {
    public let scope: VaultScope
    public let keyRing: VaultKeyRing
    public let unlockedAt: Date
}

@Observable
@MainActor
public final class AuthenticationManager {
    private enum Account {
        static let primaryCredential = "sbx.vault.primary.credential.v1"
        static let decoyCredential = "sbx.vault.decoy.credential.v1"
        static let biometricMasterKey = "sbx.vault.primary.biometric.vmk.v1"
        static let backoffState = "sbx.vault.auth.backoff.v1"
        static let faceIDEnabledFlag = "sbx.vault.auth.faceid.enabled.v1"
    }

    public private(set) var activeSession: UnlockedVaultSession?
    public private(set) var isVaultConfigured: Bool = false
    public private(set) var isDecoyConfigured: Bool = false
    public private(set) var isFaceIDEnabled: Bool = false
    public private(set) var backoffState: BackoffPolicyState = BackoffPolicyState()

    private let keychain: KeychainStoreProtocol
    private let biometrics: BiometricAuthenticatorProtocol
    private let pbkdf2Iterations: Int
    private let clock: @Sendable () -> Date

    public var isUnlocked: Bool { activeSession != nil }

    public init(
        keychain: KeychainStoreProtocol = SystemKeychainService.shared,
        biometrics: BiometricAuthenticatorProtocol = SystemBiometricAuthenticator(),
        pbkdf2Iterations: Int = CryptoEngine.defaultPBKDF2Iterations,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.keychain = keychain
        self.biometrics = biometrics
        self.pbkdf2Iterations = pbkdf2Iterations
        self.clock = clock
        reloadPersistedMetadata()
    }

    public func reloadPersistedMetadata() {
        isVaultConfigured = (try? loadCredential(account: Account.primaryCredential)) != nil
        isDecoyConfigured = (try? loadCredential(account: Account.decoyCredential)) != nil
        if let flagData = try? keychain.load(account: Account.faceIDEnabledFlag, authenticationContext: nil),
           let flag = flagData.first {
            isFaceIDEnabled = (flag == 1)
        } else {
            isFaceIDEnabled = false
        }
        if let backoffData = try? keychain.load(account: Account.backoffState, authenticationContext: nil),
           let decoded = try? JSONDecoder().decode(BackoffPolicyState.self, from: backoffData) {
            backoffState = decoded
        } else {
            backoffState = BackoffPolicyState()
        }
    }

    public func supportedBiometricType() -> BiometricType {
        biometrics.availableBiometricType()
    }

    public static func isValidPIN(_ pin: String) -> Bool {
        guard (6...8).contains(pin.count) else { return false }
        return pin.unicodeScalars.allSatisfy { CharacterSet.decimalDigits.contains($0) }
    }

    /// Initializes the Primary Vault during Onboarding, creating a fresh random 256-bit VMK wrapped under the user's PIN.
    public func configurePrimaryVault(pin: String, confirmPIN: String, enableFaceID: Bool) async throws {
        guard Self.isValidPIN(pin) else { throw AuthError.invalidPINFormat }
        guard pin == confirmPIN else { throw AuthError.pinMismatchConfirmation }

        let (credential, masterKey) = try WrappedVaultCredential.createNew(
            pin: pin,
            scope: .primary,
            iterations: pbkdf2Iterations
        )
        try saveCredential(credential, account: Account.primaryCredential)

        var faceIDActivated = false
        if enableFaceID && biometrics.availableBiometricType() != .none {
            do {
                let rawKey = masterKey.withUnsafeBytes { Data($0) }
                try keychain.save(rawKey, account: Account.biometricMasterKey, requireBiometrics: true)
                try keychain.save(Data([1]), account: Account.faceIDEnabledFlag, requireBiometrics: false)
                faceIDActivated = true
            } catch {
                SafeLogger.record(.security, eventCode: "faceid_enroll_skipped", isError: false)
                faceIDActivated = false
            }
        } else {
            try? keychain.delete(account: Account.biometricMasterKey)
            try? keychain.save(Data([0]), account: Account.faceIDEnabledFlag, requireBiometrics: false)
        }

        backoffState.reset()
        persistBackoff()

        isVaultConfigured = true
        isFaceIDEnabled = faceIDActivated
        activeSession = UnlockedVaultSession(
            scope: .primary,
            keyRing: VaultKeyRing(masterKey: masterKey, partitionID: credential.partitionID),
            unlockedAt: clock()
        )
        SafeLogger.record(.security, eventCode: "primary_vault_configured")
    }

    /// Unlocks either Primary Vault or Decoy Vault depending on which valid PIN was supplied.
    @discardableResult
    public func unlockWithPIN(_ pin: String) throws -> UnlockedVaultSession {
        let now = clock()
        if backoffState.isLockedOut(at: now) {
            let remaining = Int(ceil(backoffState.remainingLockoutSeconds(at: now)))
            SafeLogger.record(.security, eventCode: "unlock_blocked_lockout")
            throw AuthError.lockedOut(remainingSeconds: max(1, remaining))
        }

        guard let primaryCred = try loadCredential(account: Account.primaryCredential) else {
            throw AuthError.vaultNotConfigured
        }

        // 1. Check Primary Vault credential
        if let masterKey = try? primaryCred.unwrapMasterKey(pin: pin, scope: .primary) {
            backoffState.reset()
            persistBackoff()
            let session = UnlockedVaultSession(
                scope: .primary,
                keyRing: VaultKeyRing(masterKey: masterKey, partitionID: primaryCred.partitionID),
                unlockedAt: now
            )
            activeSession = session
            SafeLogger.record(.security, eventCode: "primary_vault_unlocked")
            return session
        }

        // 2. Check Decoy (Alternative) Vault credential if configured
        if let decoyCred = try loadCredential(account: Account.decoyCredential),
           let decoyKey = try? decoyCred.unwrapMasterKey(pin: pin, scope: .decoy) {
            backoffState.reset()
            persistBackoff()
            let session = UnlockedVaultSession(
                scope: .decoy,
                keyRing: VaultKeyRing(masterKey: decoyKey, partitionID: decoyCred.partitionID),
                unlockedAt: now
            )
            activeSession = session
            SafeLogger.record(.security, eventCode: "decoy_vault_unlocked")
            return session
        }

        // 3. Register failure & progressive cooldown (NEVER deletes user files)
        backoffState.registerFailure(at: now)
        persistBackoff()
        let cooldown = Int(ceil(backoffState.remainingLockoutSeconds(at: now)))
        SafeLogger.record(.security, eventCode: "pin_verification_failed", isError: true)
        throw AuthError.incorrectPIN(
            remainingLockoutSeconds: cooldown,
            attempts: backoffState.consecutiveFailures
        )
    }

    /// Unlocks the Primary Vault via Face ID / Biometrics when enabled and not currently in brute-force cooldown.
    @discardableResult
    public func unlockWithBiometrics(localizedReason: String) async throws -> UnlockedVaultSession {
        let now = clock()
        if backoffState.isLockedOut(at: now) {
            let remaining = Int(ceil(backoffState.remainingLockoutSeconds(at: now)))
            throw AuthError.lockedOut(remainingSeconds: max(1, remaining))
        }

        guard isFaceIDEnabled, biometrics.availableBiometricType() != .none else {
            throw AuthError.biometricUnavailable
        }
        guard let primaryCred = try loadCredential(account: Account.primaryCredential) else {
            throw AuthError.vaultNotConfigured
        }

        do {
            let context = try await biometrics.authenticate(reason: localizedReason)
            guard let rawMasterKey = try keychain.load(
                account: Account.biometricMasterKey,
                authenticationContext: context
            ), rawMasterKey.count == 32 else {
                throw AuthError.biometricAuthenticationFailed
            }

            let masterKey = SymmetricKey(data: rawMasterKey)
            backoffState.reset()
            persistBackoff()
            let session = UnlockedVaultSession(
                scope: .primary,
                keyRing: VaultKeyRing(masterKey: masterKey, partitionID: primaryCred.partitionID),
                unlockedAt: clock()
            )
            activeSession = session
            SafeLogger.record(.security, eventCode: "biometric_unlock_succeeded")
            return session
        } catch let error as AuthError {
            SafeLogger.record(.security, eventCode: "biometric_unlock_failed", isError: true)
            throw error
        } catch {
            SafeLogger.record(.security, eventCode: "biometric_unlock_failed", isError: true)
            throw AuthError.biometricAuthenticationFailed
        }
    }

    /// Immediately locks the vault and releases all derived SymmetricKeys from active session state.
    public func lockVault() {
        guard activeSession != nil else { return }
        activeSession = nil
        SafeLogger.record(.security, eventCode: "vault_locked")
    }

    /// Verifies the active vault's PIN without mutating session state (used before destructive actions or PIN change).
    public func verifyCurrentVaultPIN(_ pin: String) throws -> Bool {
        let now = clock()
        if backoffState.isLockedOut(at: now) {
            let remaining = Int(ceil(backoffState.remainingLockoutSeconds(at: now)))
            throw AuthError.lockedOut(remainingSeconds: max(1, remaining))
        }
        let targetScope = activeSession?.scope ?? .primary
        let account = (targetScope == .primary) ? Account.primaryCredential : Account.decoyCredential
        guard let cred = try loadCredential(account: account) else {
            throw AuthError.vaultNotConfigured
        }
        do {
            _ = try cred.unwrapMasterKey(pin: pin, scope: targetScope)
            backoffState.reset()
            persistBackoff()
            return true
        } catch {
            backoffState.registerFailure(at: now)
            persistBackoff()
            let cooldown = Int(ceil(backoffState.remainingLockoutSeconds(at: now)))
            throw AuthError.incorrectPIN(
                remainingLockoutSeconds: cooldown,
                attempts: backoffState.consecutiveFailures
            )
        }
    }

    /// Changes the PIN of the currently active vault by re-wrapping its 256-bit VMK with a fresh random salt.
    public func changePIN(currentPIN: String, newPIN: String, confirmNewPIN: String) throws {
        guard Self.isValidPIN(newPIN) else { throw AuthError.invalidPINFormat }
        guard newPIN == confirmNewPIN else { throw AuthError.pinMismatchConfirmation }

        let targetScope = activeSession?.scope ?? .primary
        if targetScope == .primary,
           let decoyCred = try loadCredential(account: Account.decoyCredential),
           (try? decoyCred.unwrapMasterKey(pin: newPIN, scope: .decoy)) != nil {
            throw AuthError.duplicateVaultPIN
        }
        if targetScope == .decoy,
           let primaryCred = try loadCredential(account: Account.primaryCredential),
           (try? primaryCred.unwrapMasterKey(pin: newPIN, scope: .primary)) != nil {
            throw AuthError.duplicateVaultPIN
        }

        let account = (targetScope == .primary) ? Account.primaryCredential : Account.decoyCredential
        guard let existingCred = try loadCredential(account: account) else {
            throw AuthError.vaultNotConfigured
        }

        _ = try verifyCurrentVaultPIN(currentPIN)
        let updatedCred = try existingCred.rewrapped(
            withNewPIN: newPIN,
            currentPIN: currentPIN,
            scope: targetScope
        )
        try saveCredential(updatedCred, account: account)
        SafeLogger.record(.security, eventCode: "pin_changed_successfully")
    }

    /// Enables or disables Face ID for the Primary Vault (requires current Primary PIN when enabling).
    public func setFaceIDEnabled(_ enabled: Bool, primaryPIN: String?) throws {
        if enabled {
            guard biometrics.availableBiometricType() != .none else {
                throw AuthError.biometricUnavailable
            }
            guard let primaryPIN,
                  let primaryCred = try loadCredential(account: Account.primaryCredential) else {
                throw AuthError.vaultNotConfigured
            }
            let masterKey = try primaryCred.unwrapMasterKey(pin: primaryPIN, scope: .primary)
            let rawKey = masterKey.withUnsafeBytes { Data($0) }
            try keychain.save(rawKey, account: Account.biometricMasterKey, requireBiometrics: true)
            try keychain.save(Data([1]), account: Account.faceIDEnabledFlag, requireBiometrics: false)
            isFaceIDEnabled = true
            SafeLogger.record(.security, eventCode: "faceid_enabled")
        } else {
            try keychain.delete(account: Account.biometricMasterKey)
            try keychain.save(Data([0]), account: Account.faceIDEnabledFlag, requireBiometrics: false)
            isFaceIDEnabled = false
            SafeLogger.record(.security, eventCode: "faceid_disabled")
        }
    }

    /// Configures or updates the isolated Alternative (Decoy) Vault with its own independent salt, partition ID, and 256-bit VMK.
    public func configureDecoyVault(primaryPIN: String, decoyPIN: String, confirmDecoyPIN: String) throws -> String {
        guard Self.isValidPIN(decoyPIN) else { throw AuthError.invalidPINFormat }
        guard decoyPIN == confirmDecoyPIN else { throw AuthError.pinMismatchConfirmation }

        guard let primaryCred = try loadCredential(account: Account.primaryCredential) else {
            throw AuthError.vaultNotConfigured
        }
        // Authenticate owner of Primary Vault first
        _ = try primaryCred.unwrapMasterKey(pin: primaryPIN, scope: .primary)
        guard primaryPIN != decoyPIN else {
            throw AuthError.duplicateVaultPIN
        }

        let (decoyCred, _) = try WrappedVaultCredential.createNew(
            pin: decoyPIN,
            scope: .decoy,
            iterations: pbkdf2Iterations
        )
        try saveCredential(decoyCred, account: Account.decoyCredential)
        isDecoyConfigured = true
        SafeLogger.record(.security, eventCode: "decoy_vault_configured")
        return decoyCred.partitionID
    }

    /// Removes the Alternative Vault credential after verifying Primary PIN; caller also deletes the decoy partition files.
    public func removeDecoyVault(primaryPIN: String) throws -> String? {
        guard let primaryCred = try loadCredential(account: Account.primaryCredential) else {
            throw AuthError.vaultNotConfigured
        }
        _ = try primaryCred.unwrapMasterKey(pin: primaryPIN, scope: .primary)
        let oldPartition = try loadCredential(account: Account.decoyCredential)?.partitionID
        try keychain.delete(account: Account.decoyCredential)
        isDecoyConfigured = false
        if activeSession?.scope == .decoy {
            lockVault()
        }
        SafeLogger.record(.security, eventCode: "decoy_vault_removed")
        return oldPartition
    }

    /// Completely wipes all Keychain credentials after explicit PIN re-authentication (used by Wipe All Vault Data).
    public func wipeAllCredentialsAfterVerification(pin: String) throws -> [String] {
        _ = try verifyCurrentVaultPIN(pin)
        var partitions: [String] = []
        if let p1 = try loadCredential(account: Account.primaryCredential)?.partitionID {
            partitions.append(p1)
        }
        if let p2 = try loadCredential(account: Account.decoyCredential)?.partitionID {
            partitions.append(p2)
        }
        try keychain.deleteAll()
        activeSession = nil
        isVaultConfigured = false
        isDecoyConfigured = false
        isFaceIDEnabled = false
        backoffState = BackoffPolicyState()
        SafeLogger.record(.security, eventCode: "all_credentials_wiped")
        return partitions
    }

    // MARK: - Private Helpers

    private func saveCredential(_ credential: WrappedVaultCredential, account: String) throws {
        let data = try JSONEncoder().encode(credential)
        try keychain.save(data, account: account, requireBiometrics: false)
    }

    private func loadCredential(account: String) throws -> WrappedVaultCredential? {
        guard let data = try keychain.load(account: account, authenticationContext: nil) else {
            return nil
        }
        return try JSONDecoder().decode(WrappedVaultCredential.self, from: data)
    }

    private func persistBackoff() {
        if let encoded = try? JSONEncoder().encode(backoffState) {
            try? keychain.save(encoded, account: Account.backoffState, requireBiometrics: false)
        }
    }
}
