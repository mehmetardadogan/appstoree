import XCTest
import SwiftData
import CryptoKit
import LocalAuthentication
@testable import SecretBox

// MARK: - Test Doubles for Biometrics & StoreKit 2

private final class MockBiometricAuthenticator: BiometricAuthenticatorProtocol, @unchecked Sendable {
    var biometricType: BiometricType = .faceID
    var shouldSucceed: Bool = true

    func availableBiometricType() -> BiometricType {
        biometricType
    }

    func authenticate(reason: String) async throws -> LAContext {
        guard shouldSucceed else {
            throw AuthError.biometricAuthenticationFailed
        }
        return LAContext()
    }
}

private final class MockStoreKitBackend: StoreKitBackendProtocol, @unchecked Sendable {
    var simulatedOfflineError: Bool = false
    var simulatedPurchaseOutcome: PurchaseOutcome = .unlocked
    var entitledInStoreKitCache: Bool = false
    var displayPrice: String = "₺299,99"

    func fetchLifetimeProductInfo() async throws -> (id: String, displayName: String, displayPrice: String)? {
        if simulatedOfflineError {
            throw StoreError.storeCommunicationFailed("Offline")
        }
        return (LiveStoreKitBackend.lifetimeProductID, "SecretBox Lifetime Premium", displayPrice)
    }

    func purchaseLifetime() async throws -> PurchaseOutcome {
        if simulatedOfflineError {
            throw StoreError.storeCommunicationFailed("Offline")
        }
        if simulatedPurchaseOutcome == .unlocked {
            entitledInStoreKitCache = true
        }
        return simulatedPurchaseOutcome
    }

    func syncAndCheckActiveEntitlement() async throws -> Bool {
        if simulatedOfflineError {
            throw StoreError.storeCommunicationFailed("Offline")
        }
        return entitledInStoreKitCache
    }

    func checkCurrentCachedEntitlement() async -> Bool {
        entitledInStoreKitCache
    }
}

// MARK: - Comprehensive Security, Crypto, Storage, Backup & StoreKit Test Suite

final class SecretBoxSecurityAndVaultTests: XCTestCase {
    private var tempRootURL: URL!
    private var modelContainer: ModelContainer!

    override func setUpWithError() throws {
        try super.setUpWithError()
        SafeLogger.clearAuditEntriesForTesting()
        tempRootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SecretBoxUnitTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRootURL, withIntermediateDirectories: true)

        let schema = Schema([VaultItemRecord.self, VaultFolderRecord.self, SecureNoteRecord.self])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        modelContainer = try ModelContainer(for: schema, configurations: [config])
    }

    override func tearDownWithError() throws {
        if let tempRootURL {
            try? FileManager.default.removeItem(at: tempRootURL)
        }
        modelContainer = nil
        try super.tearDownWithError()
    }

    // 1. Correct & Incorrect PIN + Progressive Cooldown + Never Wipe Files on Wrong PIN
    @MainActor
    func testCorrectAndIncorrectPINWithProgressiveBackoff() async throws {
        let keychain = InMemoryKeychainService()
        let bio = MockBiometricAuthenticator()
        var simulatedNow = Date()
        let auth = AuthenticationManager(
            keychain: keychain,
            biometrics: bio,
            pbkdf2Iterations: 2_000,
            clock: { simulatedNow }
        )

        try await auth.configurePrimaryVault(pin: "135790", confirmPIN: "135790", enableFaceID: false)
        XCTAssertTrue(auth.isVaultConfigured)
        auth.lockVault()
        XCTAssertFalse(auth.isUnlocked)

        // 4 failed attempts -> 0s cooldown
        for expectedAttempt in 1...4 {
            XCTAssertThrowsError(try auth.unlockWithPIN("000000")) { error in
                guard case AuthError.incorrectPIN(let cooldown, let attempts) = error else {
                    return XCTFail("Expected incorrectPIN, got \(error)")
                }
                XCTAssertEqual(cooldown, 0)
                XCTAssertEqual(attempts, expectedAttempt)
            }
        }

        // 5th failure -> 30s cooldown
        XCTAssertThrowsError(try auth.unlockWithPIN("000000")) { error in
            guard case AuthError.incorrectPIN(let cooldown, let attempts) = error else {
                return XCTFail("Expected 30s cooldown")
            }
            XCTAssertEqual(cooldown, 30)
            XCTAssertEqual(attempts, 5)
        }

        // Immediate attempt during cooldown must throw lockedOut even with the right PIN
        XCTAssertThrowsError(try auth.unlockWithPIN("135790")) { error in
            guard case AuthError.lockedOut = error else {
                return XCTFail("Expected lockedOut during cooldown")
            }
        }

        // Advance simulated clock past 31 seconds -> valid PIN unlocks cleanly and resets failure counter
        simulatedNow = simulatedNow.addingTimeInterval(31)
        let session = try auth.unlockWithPIN("135790")
        XCTAssertEqual(session.scope, .primary)
        XCTAssertEqual(auth.backoffState.consecutiveFailures, 0)
    }

    // 2. Face ID Success & Failure
    @MainActor
    func testBiometricUnlockSuccessAndFailure() async throws {
        let keychain = InMemoryKeychainService()
        let bio = MockBiometricAuthenticator()
        let auth = AuthenticationManager(
            keychain: keychain,
            biometrics: bio,
            pbkdf2Iterations: 2_000
        )

        try await auth.configurePrimaryVault(pin: "246810", confirmPIN: "246810", enableFaceID: true)
        XCTAssertTrue(auth.isFaceIDEnabled)
        auth.lockVault()

        // Failure case
        bio.shouldSucceed = false
        do {
            _ = try await auth.unlockWithBiometrics(localizedReason: "Test failure")
            XCTFail("Expected biometric failure")
        } catch {
            XCTAssertFalse(auth.isUnlocked)
        }

        // Success case
        bio.shouldSucceed = true
        let unlocked = try await auth.unlockWithBiometrics(localizedReason: "Test success")
        XCTAssertEqual(unlocked.scope, .primary)
        XCTAssertTrue(auth.isUnlocked)
    }

    // 3 & 4. AES-256-GCM Seal/Open, Unique Nonces, AAD Binding & Wrong Key Rejection
    func testAES256GCMSealOpenUniqueNoncesAndWrongKey() throws {
        let keyA = try CryptoEngine.generateMasterKey()
        let keyB = try CryptoEngine.generateMasterKey()
        let message = Data("SecretBox-High-Security-Payload".utf8)
        let aad = Data("record-context-01".utf8)

        let cipher1 = try CryptoEngine.seal(plaintext: message, using: keyA, aad: aad)
        let cipher2 = try CryptoEngine.seal(plaintext: message, using: keyA, aad: aad)

        // Identical plaintexts produce completely distinct ciphertexts due to unique 96-bit random nonces
        XCTAssertNotEqual(cipher1, cipher2)

        let opened = try CryptoEngine.open(combinedCiphertext: cipher1, using: keyA, aad: aad)
        XCTAssertEqual(opened, message)

        // Wrong key must fail authentication
        XCTAssertThrowsError(try CryptoEngine.open(combinedCiphertext: cipher1, using: keyB, aad: aad)) { err in
            XCTAssertEqual(err as? CryptoEngineError, .authenticationFailed)
        }

        // Wrong AAD must fail authentication
        XCTAssertThrowsError(try CryptoEngine.open(combinedCiphertext: cipher1, using: keyA, aad: Data("tampered-aad".utf8)))
    }

    // 5 & 7. Multi-Chunk Large Video Stream Encryption, Random-Access Seeking & Corrupted Ciphertext Detection
    func testUntrustedStreamLengthDoesNotOverflow() throws {
        var header = Data("SBX1".utf8)
        header.appendLittleEndian(UInt16(1))
        header.appendLittleEndian(UInt16(0))
        header.appendLittleEndian(UInt32(4096))
        header.appendLittleEndian(UInt64.max)
        header.appendLittleEndian(UInt64(0))
        header.append(Data(repeating: 0, count: 20))
        XCTAssertThrowsError(try SBXStreamHeader.parse(from: header)) { error in
            XCTAssertEqual(error as? CryptoEngineError, .unexpectedChunkCount)
        }
    }

    @MainActor
    func testUntrustedBackupManifestLengthIsRejected() async throws {
        let store = VaultFileStore(baseDirectoryURL: tempRootURL.appendingPathComponent("MalformedBackup"))
        let service = EncryptedBackupService(fileStore: store)
        let ring = VaultKeyRing(masterKey: try CryptoEngine.generateMasterKey(), partitionID: "malformed")
        var archive = Data("SBXBK2".utf8)
        archive.appendLittleEndian(UInt16(1))
        archive.appendLittleEndian(UInt16(1))
        archive.appendLittleEndian(UInt32(310_000))
        archive.append(Data(repeating: 0, count: 32))
        archive.appendLittleEndian(UInt64.max)
        archive.append(Data(repeating: 0, count: 128))
        let url = tempRootURL.appendingPathComponent("malformed.sbxbackup")
        try archive.write(to: url)
        do {
            _ = try await service.restoreEncryptedBackup(from: url, password: "test-password", keyRing: ring, modelContext: modelContainer.mainContext)
            XCTFail("Untrusted oversized manifest must be rejected")
        } catch {
            XCTAssertEqual(error as? BackupError, .corruptedArchive)
        }
    }

    func testLargeMultiChunkVideoStreamAndCorruptionDetection() throws {
        let master = try CryptoEngine.generateMasterKey()
        let ring = VaultKeyRing(masterKey: master, partitionID: "part_video_test")
        let sourceURL = tempRootURL.appendingPathComponent("sample_video.mp4")
        let encryptedURL = tempRootURL.appendingPathComponent("sample_video.sbx")
        let decryptedURL = tempRootURL.appendingPathComponent("decrypted_video.mp4")

        // Generate 9.5 MB pseudo-random payload spanning 3 chunks (at 4 MB default chunk size)
        let totalBytes = 9 * 1024 * 1024 + 512 * 1024
        let originalData = try CryptoEngine.randomBytes(count: totalBytes)
        try originalData.write(to: sourceURL)

        let fileID = UUID()
        let (sha256, cipherSize) = try CryptoEngine.encryptFileStream(
            sourceURL: sourceURL,
            destinationURL: encryptedURL,
            fileID: fileID,
            partitionID: ring.partitionID,
            key: ring.fileKey
        )
        XCTAssertGreaterThan(cipherSize, Int64(totalBytes))

        // Verify cross-chunk random-access byte range decryption (e.g. crossing the 4 MB boundary)
        let crossBoundaryRange: Range<UInt64> = UInt64(4 * 1024 * 1024 - 1024)..<UInt64(4 * 1024 * 1024 + 2048)
        let slice = try CryptoEngine.decryptPlaintextRange(
            encryptedURL: encryptedURL,
            partitionID: ring.partitionID,
            key: ring.fileKey,
            range: crossBoundaryRange
        )
        XCTAssertEqual(slice.totalPlaintextLength, UInt64(totalBytes))
        XCTAssertEqual(slice.data, originalData.subdata(in: Int(crossBoundaryRange.lowerBound)..<Int(crossBoundaryRange.upperBound)))

        // Full stream decryption roundtrip
        try CryptoEngine.decryptFileStream(
            encryptedURL: encryptedURL,
            destinationURL: decryptedURL,
            expectedPartitionID: ring.partitionID,
            expectedSHA256: sha256,
            key: ring.fileKey
        )
        let restoredData = try Data(contentsOf: decryptedURL)
        XCTAssertEqual(restoredData, originalData)

        // Flip 1 byte in encrypted file -> must fail integrity check & GCM tag check
        var tampered = try Data(contentsOf: encryptedURL)
        tampered[120] ^= 0xFF
        try tampered.write(to: encryptedURL)

        XCTAssertThrowsError(
            try CryptoEngine.decryptFileStream(
                encryptedURL: encryptedURL,
                destinationURL: decryptedURL,
                expectedPartitionID: ring.partitionID,
                expectedSHA256: sha256,
                key: ring.fileKey
            )
        )
    }

    // 6, 8 & 9. Atomic Import, Zero Plaintext Metadata in SwiftData, Insufficient Disk Space & Crash Staging Cleanup
    @MainActor
    func testAtomicImportZeroPlaintextSwiftDataDiskFullAndCrashCleanup() async throws {
        let fileStore = VaultFileStore(baseDirectoryURL: tempRootURL.appendingPathComponent("VaultStore"))
        let master = try CryptoEngine.generateMasterKey()
        let ring = VaultKeyRing(masterKey: master, partitionID: "part_atomic")
        let context = modelContainer.mainContext

        let secretDocURL = tempRootURL.appendingPathComponent("TopSecretContract2026.pdf")
        try Data("CONFIDENTIAL_PDF_BODY_8821".utf8).write(to: secretDocURL)

        let imported = try await fileStore.importFileFromURL(
            sourceURL: secretDocURL,
            keyRing: ring,
            modelContext: context
        )
        XCTAssertEqual(imported.metadata.originalFilename, "TopSecretContract2026.pdf")

        // Verify raw SwiftData record contains ZERO plaintext filename bytes
        let rawRecords = try context.fetch(FetchDescriptor<VaultItemRecord>())
        XCTAssertEqual(rawRecords.count, 1)
        let rawMetaString = String(decoding: rawRecords[0].encryptedMetadataBlob, as: UTF8.self)
        XCTAssertFalse(rawMetaString.contains("TopSecretContract2026"))

        // Verify SecureNoteRecord stores zero plaintext title/body in SwiftData
        _ = try fileStore.saveSecureNote(
            payload: EncryptedNotePayload(title: "PrivateBankSeed", bodyText: "alpha-bravo-secret-seed"),
            isPinned: true,
            isFavorite: false,
            colorTag: .electricViolet,
            keyRing: ring,
            modelContext: context
        )
        let rawNotes = try context.fetch(FetchDescriptor<SecureNoteRecord>())
        let rawNoteBlobText = String(decoding: rawNotes[0].encryptedPayloadBlob, as: UTF8.self)
        XCTAssertFalse(rawNoteBlobText.contains("PrivateBankSeed"))
        XCTAssertFalse(rawNoteBlobText.contains("alpha-bravo-secret-seed"))

        // Simulate insufficient disk space
        fileStore.simulatedAvailableDiskBytesForTesting = 1024
        do {
            _ = try await fileStore.importFileFromURL(sourceURL: secretDocURL, keyRing: ring, modelContext: context)
            XCTFail("Expected insufficientDiskSpace")
        } catch let error as StorageError {
            guard case .insufficientDiskSpace = error else {
                return XCTFail("Unexpected StorageError: \(error)")
            }
        }
        fileStore.simulatedAvailableDiskBytesForTesting = nil

        // Simulate abrupt app termination leaving an incomplete staging artifact
        let stagingGhost = fileStore.partitionRootURL(for: ring.partitionID)
            .appendingPathComponent("staging/interrupted.tmp")
        try Data("partial_cipher".utf8).write(to: stagingGhost)
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagingGhost.path))

        fileStore.cleanInterruptedStaging(partitionID: ring.partitionID)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagingGhost.path))
        // Committed item must still decrypt cleanly
        let decryptedBytes = try fileStore.decryptItemToMemory(imported, keyRing: ring)
        XCTAssertEqual(String(decoding: decryptedBytes, as: UTF8.self), "CONFIDENTIAL_PDF_BODY_8821")
    }

    // 10. Background Auto-Lock Controller
    @MainActor
    func testBackgroundAutoLockPolicyImmediateAndTimed() {
        let controller = AutoLockController()
        controller.autoLockSeconds = 0
        let t0 = Date()
        XCTAssertTrue(controller.shouldLockForSceneTransition(to: .background, now: t0))

        controller.autoLockSeconds = 60
        XCTAssertFalse(controller.shouldLockForSceneTransition(to: .background, now: t0))
        XCTAssertFalse(controller.shouldLockForSceneTransition(to: .active, now: t0.addingTimeInterval(20)))

        XCTAssertFalse(controller.shouldLockForSceneTransition(to: .background, now: t0))
        XCTAssertTrue(controller.shouldLockForSceneTransition(to: .active, now: t0.addingTimeInterval(65)))
    }

    // 11. Alternative (Decoy) Vault Isolation
    @MainActor
    func testDecoyVaultCryptographicAndPartitionIsolation() async throws {
        let keychain = InMemoryKeychainService()
        let auth = AuthenticationManager(
            keychain: keychain,
            biometrics: MockBiometricAuthenticator(),
            pbkdf2Iterations: 2_000
        )
        let fileStore = VaultFileStore(baseDirectoryURL: tempRootURL.appendingPathComponent("IsoStore"))
        let vm = VaultSessionViewModel(fileStore: fileStore)
        let context = modelContainer.mainContext

        try await auth.configurePrimaryVault(pin: "111222", confirmPIN: "111222", enableFaceID: false)
        _ = try auth.configureDecoyVault(primaryPIN: "111222", decoyPIN: "888999", confirmDecoyPIN: "888999")

        let primarySession = try auth.unlockWithPIN("111222")
        _ = try vm.upsertNote(
            existingID: nil,
            payload: EncryptedNotePayload(title: "PrimaryOnlySecret", bodyText: "Hidden from decoy"),
            isPinned: false,
            isFavorite: false,
            colorTag: .obsidian,
            session: primarySession,
            isPremium: true,
            modelContext: context,
            localizedQuotaError: "Quota"
        )
        XCTAssertEqual(vm.notes.count, 1)

        // Switch to Decoy Vault
        vm.clearUnlockedStateOnLock()
        auth.lockVault()
        let decoySession = try auth.unlockWithPIN("888999")
        XCTAssertEqual(decoySession.scope, .decoy)
        XCTAssertNotEqual(primarySession.keyRing.partitionID, decoySession.keyRing.partitionID)

        vm.loadUnlockedPartition(session: decoySession, modelContext: context)
        XCTAssertEqual(vm.notes.count, 0, "Primary vault notes must be strictly invisible in Decoy Vault")
    }

    // 12 & 13. Encrypted Backup & Restore Roundtrip + Wrong Password & Tampered Archive Protection
    @MainActor
    func testEncryptedBackupRestoreWrongPasswordAndTamperResistance() async throws {
        let fileStore = VaultFileStore(baseDirectoryURL: tempRootURL.appendingPathComponent("BackupVault"))
        let backupService = EncryptedBackupService(fileStore: fileStore, pbkdf2Iterations: 2_000)
        let context = modelContainer.mainContext

        let sourceMaster = try CryptoEngine.generateMasterKey()
        let sourceRing = VaultKeyRing(masterKey: sourceMaster, partitionID: "source_part")

        let photoURL = tempRootURL.appendingPathComponent("family.jpg")
        try Data("JPEG_ENCRYPTED_SAMPLE_BYTES".utf8).write(to: photoURL)
        _ = try await fileStore.importFileFromURL(sourceURL: photoURL, categoryOverride: .photo, keyRing: sourceRing, modelContext: context)
        _ = try fileStore.createFolder(title: "Travel", kind: .photoAlbum, keyRing: sourceRing, modelContext: context)
        _ = try fileStore.saveSecureNote(
            payload: EncryptedNotePayload(title: "VaultPassport", bodyText: "TR-998877"),
            isPinned: true,
            isFavorite: true,
            colorTag: .emerald,
            keyRing: sourceRing,
            modelContext: context
        )

        let archiveURL = try await backupService.exportEncryptedBackup(
            password: "StrongBackupPass!2026",
            confirmPassword: "StrongBackupPass!2026",
            keyRing: sourceRing,
            modelContext: context
        )

        // Restore into a completely fresh target partition with its own independent Vault Master Key
        let destMaster = try CryptoEngine.generateMasterKey()
        let destRing = VaultKeyRing(masterKey: destMaster, partitionID: "dest_part")

        // Wrong backup password must fail without touching target partition
        do {
            _ = try await backupService.restoreEncryptedBackup(
                from: archiveURL,
                password: "WrongPassword123",
                keyRing: destRing,
                modelContext: context
            )
            XCTFail("Expected wrong password rejection")
        } catch let err as BackupError {
            XCTAssertEqual(err, .incorrectPassword)
        }

        // Valid password restores cleanly
        let summary = try await backupService.restoreEncryptedBackup(
            from: archiveURL,
            password: "StrongBackupPass!2026",
            keyRing: destRing,
            modelContext: context
        )
        XCTAssertEqual(summary.restoredItemsCount, 1)
        XCTAssertEqual(summary.restoredFoldersCount, 1)
        XCTAssertEqual(summary.restoredNotesCount, 1)

        // Corrupting trailer HMAC byte must fail integrity check
        var archiveBytes = try Data(contentsOf: archiveURL)
        archiveBytes[archiveBytes.count - 4] ^= 0xAA
        let corruptedArchiveURL = tempRootURL.appendingPathComponent("corrupted.sbxbackup")
        try archiveBytes.write(to: corruptedArchiveURL)

        do {
            _ = try await backupService.restoreEncryptedBackup(
                from: corruptedArchiveURL,
                password: "StrongBackupPass!2026",
                keyRing: destRing,
                modelContext: context
            )
            XCTFail("Expected integrity check failure")
        } catch let err as BackupError {
            XCTAssertEqual(err, .integrityCheckFailed)
        }
    }

    // 14. StoreKit 2 Purchase, Restore, Offline Usage, Refund Revocation & Free Tier Quotas
    @MainActor
    func testStoreKitPurchaseRestoreOfflineAndFreeLimits() async {
        XCTAssertTrue(VaultQuotaPolicy.canAddPhoto(currentCount: 49, isPremium: false))
        XCTAssertFalse(VaultQuotaPolicy.canAddPhoto(currentCount: 50, isPremium: false))
        XCTAssertTrue(VaultQuotaPolicy.canAddPhoto(currentCount: 500, isPremium: true))
        XCTAssertFalse(VaultQuotaPolicy.canAddVideo(currentCount: 5, isPremium: false))
        XCTAssertFalse(VaultQuotaPolicy.canAddCustomFolder(currentCount: 2, isPremium: false))

        let keychain = InMemoryKeychainService()
        let backend = MockStoreKitBackend()
        let store = StoreKitManager(backend: backend, keychain: keychain, enableLiveTransactionListener: false)

        await store.refreshStoreState()
        XCTAssertFalse(store.isPremiumUnlocked)
        XCTAssertEqual(store.localizedDisplayPrice, "₺299,99")

        // Purchase Lifetime Premium
        let outcome = await store.purchaseLifetimePremium()
        XCTAssertEqual(outcome, .unlocked)
        XCTAssertTrue(store.isPremiumUnlocked)

        // Simulate offline cold launch -> entitlement persists from verified cache
        backend.simulatedOfflineError = true
        let offlineStore = StoreKitManager(backend: backend, keychain: keychain, enableLiveTransactionListener: false)
        XCTAssertTrue(offlineStore.isPremiumUnlocked)

        // Simulate App Store refund revocation
        backend.simulatedOfflineError = false
        backend.entitledInStoreKitCache = false
        await offlineStore.refreshStoreState()
        XCTAssertFalse(offlineStore.isPremiumUnlocked)
    }

    // 15 & 16. Localization (TR/EN), Calculator Engine & Zero Sensitive Data in Logs
    @MainActor
    func testLocalizationCalculatorAndZeroSensitiveLogs() async throws {
        let l10n = LocalizationManager()
        l10n.selectedOption = .turkish
        XCTAssertEqual(l10n.text(.onboardTitle1), "Özel anların sadece sana ait.")
        l10n.selectedOption = .english
        XCTAssertEqual(l10n.text(.onboardTitle1), "Your private moments belong only to you.")

        var calc = CalculatorEngine()
        calc.inputDigit("1")
        calc.inputDigit("2")
        calc.inputDecimal()
        calc.inputDigit("5")
        calc.selectOperator(.multiply)
        calc.inputDigit("4")
        calc.evaluateEquals()
        XCTAssertEqual(calc.displayText, "50")
        XCTAssertEqual(calc.history.count, 1)

        // Gateway trigger test
        calc.clearAll()
        for ch in "0000" { calc.inputDigit(String(ch)) }
        XCTAssertTrue(calc.applyPercentageOrCheckTrigger(gatewayCode: "0000"))

        // Audit log canary verification
        let canaryPIN = "739184"
        let canaryFilename = "UltraSecretPassportScan.pdf"
        let keychain = InMemoryKeychainService()
        let auth = AuthenticationManager(keychain: keychain, biometrics: MockBiometricAuthenticator(), pbkdf2Iterations: 1_500)
        try await auth.configurePrimaryVault(pin: canaryPIN, confirmPIN: canaryPIN, enableFaceID: false)

        let fileStore = VaultFileStore(baseDirectoryURL: tempRootURL.appendingPathComponent("LogAudit"))
        let docURL = tempRootURL.appendingPathComponent(canaryFilename)
        try Data("SECRET_BYTES".utf8).write(to: docURL)
        if let session = auth.activeSession {
            _ = try await fileStore.importFileFromURL(sourceURL: docURL, keyRing: session.keyRing, modelContext: modelContainer.mainContext)
        }

        for entry in SafeLogger.recentAuditEntries() {
            XCTAssertFalse(entry.eventCode.contains(canaryPIN))
            XCTAssertFalse(entry.eventCode.contains(canaryFilename))
        }
    }
}
