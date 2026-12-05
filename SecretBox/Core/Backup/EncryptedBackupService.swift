import Foundation
import CryptoKit
import SwiftData

public enum BackupError: LocalizedError, Equatable {
    case weakPassword
    case passwordMismatch
    case corruptedArchive
    case incompatibleVersion(found: UInt16)
    case incorrectPassword
    case integrityCheckFailed
    case insufficientDiskSpace
    case emptyVault

    public var errorDescription: String? {
        switch self {
        case .weakPassword:
            return String(localized: "backup.error.weak_password", defaultValue: "Backup password must be at least 8 characters long.")
        case .passwordMismatch:
            return String(localized: "backup.error.password_mismatch", defaultValue: "Backup passwords do not match.")
        case .corruptedArchive:
            return String(localized: "backup.error.corrupted", defaultValue: "The selected backup file is damaged or not a valid SecretBox archive.")
        case .incompatibleVersion(let ver):
            return String(localized: "backup.error.version", defaultValue: "Backup archive version (\(ver)) requires a newer version of SecretBox.")
        case .incorrectPassword:
            return String(localized: "backup.error.wrong_password", defaultValue: "Incorrect backup password. Without the correct password, backup contents cannot be decrypted.")
        case .integrityCheckFailed:
            return String(localized: "backup.error.integrity", defaultValue: "Backup integrity verification failed. Existing vault data was preserved safely.")
        case .insufficientDiskSpace:
            return String(localized: "backup.error.disk_full", defaultValue: "Not enough free storage space to complete backup/restore safely.")
        case .emptyVault:
            return String(localized: "backup.error.empty", defaultValue: "Your vault currently has no items, folders, or notes to back up.")
        }
    }
}

public struct BackupRestoreSummary: Sendable, Equatable {
    public let restoredItemsCount: Int
    public let restoredFoldersCount: Int
    public let restoredNotesCount: Int
    public let archiveCreatedAt: Date
}

/// Portable encrypted `.sbxbackup` ("SBXBK2") binary format:
/// [0..<6]   Magic "SBXBK2" (6 bytes)
/// [6..<8]   Format version UInt16 LE (1)
/// [8..<10]  Minimum reader version UInt16 LE (1)
/// [10..<14] PBKDF2 iteration count UInt32 LE
/// [14..<46] 32-byte random PBKDF2 salt
/// [46..<54] Encrypted manifest byte length UInt64 LE
/// [54 ..< 54 + manifestLen] AES-256-GCM sealed BackupManifest JSON
/// [Payload Region] Sequential encrypted chunks referenced by BackupManifest offsets
/// [Last 32 bytes] HMAC-SHA256 over all preceding bytes [0 ..< fileSize - 32]
public final class EncryptedBackupService: @unchecked Sendable {
    public static let magic = Data("SBXBK2".utf8)
    public static let currentFormatVersion: UInt16 = 1
    public static let minimumReaderVersion: UInt16 = 1
    private static let fixedPrefixBytes = 54
    private static let hmacTrailerBytes = 32
    private static let streamChunkSize = 4 * 1024 * 1024

    private struct DerivedBackupKeys {
        let authProbeKey: SymmetricKey
        let manifestKey: SymmetricKey
        let payloadKey: SymmetricKey
        let archiveHMACKey: SymmetricKey

        init(password: String, salt: Data, iterations: Int) throws {
            let root = try CryptoEngine.deriveKeyPBKDF2(
                secret: password,
                salt: salt,
                iterations: iterations
            )
            self.authProbeKey = HKDF<SHA256>.deriveKey(
                inputKeyMaterial: root,
                salt: salt,
                info: Data("sbxbk2.auth-probe".utf8),
                outputByteCount: 32
            )
            self.manifestKey = HKDF<SHA256>.deriveKey(
                inputKeyMaterial: root,
                salt: salt,
                info: Data("sbxbk2.manifest".utf8),
                outputByteCount: 32
            )
            self.payloadKey = HKDF<SHA256>.deriveKey(
                inputKeyMaterial: root,
                salt: salt,
                info: Data("sbxbk2.payload".utf8),
                outputByteCount: 32
            )
            self.archiveHMACKey = HKDF<SHA256>.deriveKey(
                inputKeyMaterial: root,
                salt: salt,
                info: Data("sbxbk2.hmac".utf8),
                outputByteCount: 32
            )
        }
    }

    private struct ManifestItemEntry: Codable, Sendable {
        let id: UUID
        let category: VaultItemCategory
        let metadata: EncryptedItemMetadataPayload
        let isFavorite: Bool
        let folderID: UUID?
        let createdAt: Date
        let updatedAt: Date
        let plainByteSize: UInt64
        let chunkCount: UInt64
        let payloadByteOffset: UInt64
        let payloadByteLength: UInt64
        let thumbnailSealedData: Data?
    }

    private struct ManifestFolderEntry: Codable, Sendable {
        let id: UUID
        let folderKind: VaultFolderKind
        let metadata: EncryptedFolderMetadataPayload
        let coverItemID: UUID?
        let sortOrder: Int
        let createdAt: Date
        let updatedAt: Date
    }

    private struct ManifestNoteEntry: Codable, Sendable {
        let id: UUID
        let payload: EncryptedNotePayload
        let isPinned: Bool
        let isFavorite: Bool
        let colorTag: NoteColorTag
        let createdAt: Date
        let updatedAt: Date
    }

    private struct BackupManifest: Codable, Sendable {
        let archiveID: UUID
        let createdAt: Date
        let appBuildVersion: String
        let folders: [ManifestFolderEntry]
        let notes: [ManifestNoteEntry]
        let items: [ManifestItemEntry]
    }

    private let fileStore: VaultFileStore
    private let pbkdf2Iterations: Int

    public init(
        fileStore: VaultFileStore,
        pbkdf2Iterations: Int = CryptoEngine.defaultPBKDF2Iterations
    ) {
        self.fileStore = fileStore
        self.pbkdf2Iterations = pbkdf2Iterations
    }

    public static func isAcceptableBackupPassword(_ password: String) -> Bool {
        password.count >= 8
    }

    /// Creates a self-contained, password-encrypted `.sbxbackup` file ready to save via iOS Files / ShareSheet.
    @MainActor
    public func exportEncryptedBackup(
        password: String,
        confirmPassword: String,
        keyRing: VaultKeyRing,
        modelContext: ModelContext,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        guard Self.isAcceptableBackupPassword(password) else {
            throw BackupError.weakPassword
        }
        guard password == confirmPassword else {
            throw BackupError.passwordMismatch
        }

        let partition = keyRing.partitionID
        let itemRecords = try modelContext.fetch(
            FetchDescriptor<VaultItemRecord>(predicate: #Predicate { $0.vaultPartition == partition })
        )
        let folderRecords = try modelContext.fetch(
            FetchDescriptor<VaultFolderRecord>(predicate: #Predicate { $0.vaultPartition == partition })
        )
        let noteRecords = try modelContext.fetch(
            FetchDescriptor<SecureNoteRecord>(predicate: #Predicate { $0.vaultPartition == partition })
        )

        guard !itemRecords.isEmpty || !folderRecords.isEmpty || !noteRecords.isEmpty else {
            throw BackupError.emptyVault
        }

        let totalVaultBytes = fileStore.calculatePartitionUsedBytes(partitionID: partition)
        do {
            try fileStore.verifySufficientSpace(forPlaintextBytes: totalVaultBytes + 2 * 1024 * 1024)
        } catch {
            throw BackupError.insufficientDiskSpace
        }

        var folders: [ManifestFolderEntry] = []
        for f in folderRecords {
            let dec = try fileStore.decryptFolder(f, keyRing: keyRing)
            folders.append(
                ManifestFolderEntry(
                    id: dec.id,
                    folderKind: dec.folderKind,
                    metadata: dec.metadata,
                    coverItemID: dec.coverItemID,
                    sortOrder: dec.sortOrder,
                    createdAt: dec.createdAt,
                    updatedAt: dec.updatedAt
                )
            )
        }

        var notes: [ManifestNoteEntry] = []
        for n in noteRecords {
            let dec = try fileStore.decryptNote(n, keyRing: keyRing)
            notes.append(
                ManifestNoteEntry(
                    id: dec.id,
                    payload: dec.payload,
                    isPinned: dec.isPinned,
                    isFavorite: dec.isFavorite,
                    colorTag: dec.colorTag,
                    createdAt: dec.createdAt,
                    updatedAt: dec.updatedAt
                )
            )
        }

        var decryptedItems: [DecryptedVaultItem] = []
        for item in itemRecords {
            decryptedItems.append(try fileStore.decryptRecord(item, keyRing: keyRing))
        }

        let salt = try CryptoEngine.randomBytes(count: 32)
        let backupKeys = try DerivedBackupKeys(password: password, salt: salt, iterations: pbkdf2Iterations)
        let archiveID = UUID()

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "SecretBox-\(formatter.string(from: Date())).sbxbackup"
        let outputURL = try SecureTempWorkspace.shared.makeEphemeralURL(preferredFilename: filename)
        let payloadTempURL = try SecureTempWorkspace.shared.makeEphemeralURL(preferredFilename: "payload.tmp")
        defer {
            SecureTempWorkspace.shared.shredFile(at: payloadTempURL)
        }

        FileManager.default.createFile(
            atPath: payloadTempURL.path,
            contents: nil,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        let payloadWriteHandle = try FileHandle(forWritingTo: payloadTempURL)
        defer { try? payloadWriteHandle.close() }

        var manifestItems: [ManifestItemEntry] = []
        var currentPayloadOffset: UInt64 = 0
        let totalSteps = Double(max(1, decryptedItems.count + 2))
        progress?(0.05)

        for (idx, decItem) in decryptedItems.enumerated() {
            let sourceEncryptedURL = fileStore.resolveBlobURL(
                partitionID: decItem.partitionID,
                relativePath: decItem.relativeCiphertextPath
            )
            let actualSHA = try CryptoEngine.computeFileSHA256(at: sourceEncryptedURL)
            guard CryptoEngine.constantTimeEqual(actualSHA, decItem.ciphertextSHA256) else {
                throw BackupError.integrityCheckFailed
            }

            let header = try CryptoEngine.inspectStreamHeader(at: sourceEncryptedURL)
            let itemStartOffset = currentPayloadOffset
            let chunkCount: UInt64 = header.totalPlaintextBytes == 0
                ? 1
                : (header.totalPlaintextBytes + UInt64(Self.streamChunkSize) - 1) / UInt64(Self.streamChunkSize)

            for chunkIndex in 0..<chunkCount {
                let isFinal = (chunkIndex == chunkCount - 1)
                let plainChunk: Data
                if header.totalPlaintextBytes == 0 {
                    plainChunk = Data()
                } else {
                    let start = chunkIndex * UInt64(Self.streamChunkSize)
                    let end = min(header.totalPlaintextBytes, start + UInt64(Self.streamChunkSize))
                    plainChunk = try CryptoEngine.decryptPlaintextRange(
                        encryptedURL: sourceEncryptedURL,
                        partitionID: decItem.partitionID,
                        key: keyRing.fileKey,
                        range: start..<end
                    ).data
                }

                let aad = Self.backupChunkAAD(archiveID: archiveID, itemID: decItem.id, chunkIndex: chunkIndex, isFinal: isFinal)
                let sealedChunk = try CryptoEngine.seal(plaintext: plainChunk, using: backupKeys.payloadKey, aad: aad)
                var lengthPrefix = Data()
                lengthPrefix.appendLittleEndian(UInt32(sealedChunk.count))
                try payloadWriteHandle.write(contentsOf: lengthPrefix)
                try payloadWriteHandle.write(contentsOf: sealedChunk)
                currentPayloadOffset += UInt64(4 + sealedChunk.count)
            }

            var reencryptedThumb: Data?
            if let plainThumb = try fileStore.decryptThumbnailData(for: decItem, keyRing: keyRing) {
                let thumbAAD = Data("sbxbk2.thumb.\(archiveID.uuidString).\(decItem.id.uuidString)".utf8)
                reencryptedThumb = try CryptoEngine.seal(
                    plaintext: plainThumb,
                    using: backupKeys.payloadKey,
                    aad: thumbAAD
                )
            }

            manifestItems.append(
                ManifestItemEntry(
                    id: decItem.id,
                    category: decItem.category,
                    metadata: decItem.metadata,
                    isFavorite: decItem.isFavorite,
                    folderID: decItem.folderID,
                    createdAt: decItem.createdAt,
                    updatedAt: decItem.updatedAt,
                    plainByteSize: header.totalPlaintextBytes,
                    chunkCount: chunkCount,
                    payloadByteOffset: itemStartOffset,
                    payloadByteLength: currentPayloadOffset - itemStartOffset,
                    thumbnailSealedData: reencryptedThumb
                )
            )

            progress?(Double(idx + 1) / totalSteps)
        }

        try payloadWriteHandle.synchronize()
        try payloadWriteHandle.close()

        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let manifest = BackupManifest(
            archiveID: archiveID,
            createdAt: Date(),
            appBuildVersion: appVersion,
            folders: folders,
            notes: notes,
            items: manifestItems
        )
        let manifestAAD = Data("sbxbk2.manifest.v1".utf8)
        let sealedManifest = try CryptoEngine.sealCodable(manifest, using: backupKeys.manifestKey, aad: manifestAAD)

        // Assemble final archive: Header || SealedManifest || PayloadStream || HMAC-SHA256
        FileManager.default.createFile(
            atPath: outputURL.path,
            contents: nil,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        let outHandle = try FileHandle(forWritingTo: outputURL)
        defer { try? outHandle.close() }

        var hmac = HMAC<SHA256>(key: backupKeys.archiveHMACKey)

        var prefix = Data(capacity: Self.fixedPrefixBytes)
        prefix.append(Self.magic)
        prefix.appendLittleEndian(Self.currentFormatVersion)
        prefix.appendLittleEndian(Self.minimumReaderVersion)
        prefix.appendLittleEndian(UInt32(pbkdf2Iterations))
        prefix.append(salt)
        prefix.appendLittleEndian(UInt64(sealedManifest.count))

        try outHandle.write(contentsOf: prefix)
        hmac.update(data: prefix)

        try outHandle.write(contentsOf: sealedManifest)
        hmac.update(data: sealedManifest)

        let payloadReadHandle = try FileHandle(forReadingFrom: payloadTempURL)
        defer { try? payloadReadHandle.close() }
        while let block = try payloadReadHandle.read(upToCount: 1024 * 1024), !block.isEmpty {
            try outHandle.write(contentsOf: block)
            hmac.update(data: block)
        }

        let trailerMAC = Data(hmac.finalize())
        try outHandle.write(contentsOf: trailerMAC)
        try outHandle.synchronize()

        progress?(1.0)
        SafeLogger.record(.backup, eventCode: "encrypted_backup_exported")
        return outputURL
    }

    /// Non-destructively restores an encrypted `.sbxbackup` file into the active vault after full cryptographic verification.
    @MainActor
    public func restoreEncryptedBackup(
        from archiveURL: URL,
        password: String,
        keyRing: VaultKeyRing,
        modelContext: ModelContext,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> BackupRestoreSummary {
        guard FileManager.default.fileExists(atPath: archiveURL.path) else {
            throw BackupError.corruptedArchive
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: archiveURL.path)
        let archiveSize = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        guard archiveSize > UInt64(Self.fixedPrefixBytes + Self.hmacTrailerBytes + 28) else {
            throw BackupError.corruptedArchive
        }

        let readHandle = try FileHandle(forReadingFrom: archiveURL)
        defer { try? readHandle.close() }

        guard let prefix = try readHandle.read(upToCount: Self.fixedPrefixBytes),
              prefix.count == Self.fixedPrefixBytes else {
            throw BackupError.corruptedArchive
        }
        guard prefix.prefix(6) == Self.magic else {
            throw BackupError.corruptedArchive
        }

        let formatVer: UInt16 = prefix.readLittleEndian(at: 6)
        let minReaderVer: UInt16 = prefix.readLittleEndian(at: 8)
        guard minReaderVer <= Self.currentFormatVersion else {
            throw BackupError.incompatibleVersion(found: formatVer)
        }

        let iterations = Int(prefix.readLittleEndian(at: 10) as UInt32)
        guard iterations >= 1_000 && iterations <= 5_000_000 else {
            throw BackupError.corruptedArchive
        }
        let salt = prefix.subdata(in: 14..<46)
        let manifestLength: UInt64 = prefix.readLittleEndian(at: 46)
        let hmacOffset = archiveSize - UInt64(Self.hmacTrailerBytes)
        // Validate untrusted lengths before arithmetic, allocation, or Int conversion.
        guard manifestLength >= 28,
              manifestLength <= hmacOffset - UInt64(Self.fixedPrefixBytes),
              manifestLength <= UInt64(Int.max) else {
            throw BackupError.corruptedArchive
        }
        let payloadStartOffset = UInt64(Self.fixedPrefixBytes) + manifestLength

        let backupKeys = try DerivedBackupKeys(password: password, salt: salt, iterations: iterations)

        // 1. Read sealed manifest first to distinguish wrong password vs tampered archive
        try readHandle.seek(toOffset: UInt64(Self.fixedPrefixBytes))
        guard let sealedManifest = try readHandle.read(upToCount: Int(manifestLength)),
              sealedManifest.count == Int(manifestLength) else {
            throw BackupError.corruptedArchive
        }

        let manifest: BackupManifest
        do {
            manifest = try CryptoEngine.openCodable(
                BackupManifest.self,
                from: sealedManifest,
                using: backupKeys.manifestKey,
                aad: Data("sbxbk2.manifest.v1".utf8)
            )
        } catch {
            SafeLogger.record(.backup, eventCode: "backup_wrong_password_or_corrupt", isError: true)
            throw BackupError.incorrectPassword
        }

        // 2. Verify whole-archive HMAC-SHA256 before touching any vault files
        try readHandle.seek(toOffset: 0)
        var hmac = HMAC<SHA256>(key: backupKeys.archiveHMACKey)
        var bytesRemainingToMAC = hmacOffset
        while bytesRemainingToMAC > 0 {
            let toRead = Int(min(bytesRemainingToMAC, 1024 * 1024))
            guard let block = try readHandle.read(upToCount: toRead), !block.isEmpty else {
                throw BackupError.corruptedArchive
            }
            hmac.update(data: block)
            bytesRemainingToMAC -= UInt64(block.count)
        }
        guard let storedMAC = try readHandle.read(upToCount: Self.hmacTrailerBytes),
              storedMAC.count == Self.hmacTrailerBytes else {
            throw BackupError.corruptedArchive
        }
        let computedMAC = Data(hmac.finalize())
        guard CryptoEngine.constantTimeEqual(computedMAC, storedMAC) else {
            SafeLogger.record(.backup, eventCode: "backup_hmac_mismatch", isError: true)
            throw BackupError.integrityCheckFailed
        }

        // 3. Check available disk space for all restored items
        guard Set(manifest.items.map(\.id)).count == manifest.items.count,
              Set(manifest.folders.map(\.id)).count == manifest.folders.count,
              Set(manifest.notes.map(\.id)).count == manifest.notes.count else {
            throw BackupError.corruptedArchive
        }
        var totalPlainBytes: Int64 = 0
        let payloadLength = hmacOffset - payloadStartOffset
        for item in manifest.items {
            guard item.plainByteSize <= UInt64(Int64.max) - UInt64(totalPlainBytes),
                  item.payloadByteOffset <= payloadLength,
                  item.payloadByteLength <= payloadLength - item.payloadByteOffset else {
                throw BackupError.corruptedArchive
            }
            totalPlainBytes += Int64(item.plainByteSize)
        }
        do {
            try fileStore.verifySufficientSpace(forPlaintextBytes: totalPlainBytes)
        } catch {
            throw BackupError.insufficientDiskSpace
        }

        progress?(0.15)

        // 4. Stage all decrypted->vault-reencrypted blobs before mutating SwiftData (atomic guarantee)
        struct StagedRestoredItem {
            let entry: ManifestItemEntry
            let newID: UUID
            let stagedBlobURL: URL
            let stagedThumbURL: URL?
            let sha256: Data
            let ciphertextSize: Int64
        }

        let partitionRoot = fileStore.partitionRootURL(for: keyRing.partitionID)
        let stagingDir = partitionRoot
            .appendingPathComponent("staging", isDirectory: true)
            .appendingPathComponent("restore_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: stagingDir,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
        )
        defer {
            try? FileManager.default.removeItem(at: stagingDir)
        }

        // Use an isolated, non-autosaving context so failure cannot persist a partial restore.
        let restoreContext = ModelContext(modelContext.container)
        restoreContext.autosaveEnabled = false
        var movedFiles: [URL] = []
        var didCommit = false
        defer {
            if !didCommit {
                restoreContext.rollback()
                for url in movedFiles { try? FileManager.default.removeItem(at: url) }
            }
        }

        // Map old folder IDs to new IDs if collision exists, or preserve UUID if unoccupied
        let targetPartition = keyRing.partitionID
        let existingFolderIDs = Set(
            try modelContext.fetch(
                FetchDescriptor<VaultFolderRecord>()
            ).map(\.id)
        )
        let existingItemIDs = Set(
            try modelContext.fetch(
                FetchDescriptor<VaultItemRecord>()
            ).map(\.id)
        )
        let existingNoteIDs = Set(
            try modelContext.fetch(
                FetchDescriptor<SecureNoteRecord>()
            ).map(\.id)
        )

        var folderIDMap: [UUID: UUID] = [:]
        for folder in manifest.folders {
            folderIDMap[folder.id] = existingFolderIDs.contains(folder.id) ? UUID() : folder.id
        }

        var stagedItems: [StagedRestoredItem] = []
        let totalItemSteps = Double(max(1, manifest.items.count))

        for (idx, itemEntry) in manifest.items.enumerated() {
            let assignedItemID = existingItemIDs.contains(itemEntry.id) ? UUID() : itemEntry.id
            let tempPlainURL = try SecureTempWorkspace.shared.makeEphemeralURL(preferredFilename: "restore_plain.bin")
            defer { SecureTempWorkspace.shared.shredFile(at: tempPlainURL) }

            FileManager.default.createFile(
                atPath: tempPlainURL.path,
                contents: nil,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            let plainWriteHandle = try FileHandle(forWritingTo: tempPlainURL)

            try readHandle.seek(toOffset: payloadStartOffset + itemEntry.payloadByteOffset)
            for chunkIndex in 0..<itemEntry.chunkCount {
                let isFinal = (chunkIndex == itemEntry.chunkCount - 1)
                guard let lenData = try readHandle.read(upToCount: 4), lenData.count == 4 else {
                    try? plainWriteHandle.close()
                    throw BackupError.corruptedArchive
                }
                let chunkLen = Int(lenData.readLittleEndian(at: 0) as UInt32)
                guard chunkLen >= 28 && chunkLen <= (Self.streamChunkSize + 1024),
                      let sealedChunk = try readHandle.read(upToCount: chunkLen),
                      sealedChunk.count == chunkLen else {
                    try? plainWriteHandle.close()
                    throw BackupError.corruptedArchive
                }

                let aad = Self.backupChunkAAD(
                    archiveID: manifest.archiveID,
                    itemID: itemEntry.id,
                    chunkIndex: chunkIndex,
                    isFinal: isFinal
                )
                let plainChunk = try CryptoEngine.open(
                    combinedCiphertext: sealedChunk,
                    using: backupKeys.payloadKey,
                    aad: aad
                )
                if !plainChunk.isEmpty {
                    try plainWriteHandle.write(contentsOf: plainChunk)
                }
            }
            try plainWriteHandle.synchronize()
            try plainWriteHandle.close()

            let stagedBlobURL = stagingDir.appendingPathComponent("\(assignedItemID.uuidString).sbx")
            let (sha256, cipherSize) = try CryptoEngine.encryptFileStream(
                sourceURL: tempPlainURL,
                destinationURL: stagedBlobURL,
                fileID: assignedItemID,
                partitionID: keyRing.partitionID,
                key: keyRing.fileKey
            )

            var stagedThumbURL: URL?
            if let sealedThumb = itemEntry.thumbnailSealedData {
                let thumbAAD = Data("sbxbk2.thumb.\(manifest.archiveID.uuidString).\(itemEntry.id.uuidString)".utf8)
                let plainThumb = try CryptoEngine.open(
                    combinedCiphertext: sealedThumb,
                    using: backupKeys.payloadKey,
                    aad: thumbAAD
                )
                let vaultThumbAAD = VaultFileStore.thumbnailAAD(itemID: assignedItemID, partitionID: keyRing.partitionID)
                let rewrappedThumb = try CryptoEngine.seal(
                    plaintext: plainThumb,
                    using: keyRing.thumbnailKey,
                    aad: vaultThumbAAD
                )
                let thumbDest = stagingDir.appendingPathComponent("\(assignedItemID.uuidString).sbxt")
                try rewrappedThumb.write(to: thumbDest, options: [.atomic])
                stagedThumbURL = thumbDest
            }

            stagedItems.append(
                StagedRestoredItem(
                    entry: itemEntry,
                    newID: assignedItemID,
                    stagedBlobURL: stagedBlobURL,
                    stagedThumbURL: stagedThumbURL,
                    sha256: sha256,
                    ciphertextSize: cipherSize
                )
            )
            progress?(0.15 + 0.75 * (Double(idx + 1) / totalItemSteps))
        }

        // 5. Commit staged files and insert SwiftData records atomically
        let blobsDir = partitionRoot.appendingPathComponent("blobs", isDirectory: true)
        let thumbsDir = partitionRoot.appendingPathComponent("thumbs", isDirectory: true)
        try FileManager.default.createDirectory(at: blobsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: thumbsDir, withIntermediateDirectories: true)

        for folder in manifest.folders {
            let assignedID = folderIDMap[folder.id] ?? UUID()
            let aad = VaultFolderRecord.metadataAAD(folderID: assignedID, partitionID: keyRing.partitionID)
            let sealedMeta = try CryptoEngine.sealCodable(folder.metadata, using: keyRing.metadataKey, aad: aad)
            let record = VaultFolderRecord(
                id: assignedID,
                vaultPartition: keyRing.partitionID,
                folderKind: folder.folderKind,
                encryptedMetadataBlob: sealedMeta,
                coverItemID: folder.coverItemID,
                sortOrder: folder.sortOrder,
                createdAt: folder.createdAt,
                updatedAt: folder.updatedAt
            )
            restoreContext.insert(record)
        }

        for note in manifest.notes {
            let assignedID = existingNoteIDs.contains(note.id) ? UUID() : note.id
            let aad = SecureNoteRecord.payloadAAD(noteID: assignedID, partitionID: keyRing.partitionID)
            let sealedPayload = try CryptoEngine.sealCodable(note.payload, using: keyRing.noteKey, aad: aad)
            let record = SecureNoteRecord(
                id: assignedID,
                vaultPartition: keyRing.partitionID,
                encryptedPayloadBlob: sealedPayload,
                isPinned: note.isPinned,
                isFavorite: note.isFavorite,
                colorTag: note.colorTag,
                createdAt: note.createdAt,
                updatedAt: note.updatedAt
            )
            restoreContext.insert(record)
        }

        for staged in stagedItems {
            let relBlob = "blobs/\(staged.newID.uuidString).sbx"
            let destBlob = partitionRoot.appendingPathComponent(relBlob)
            guard !FileManager.default.fileExists(atPath: destBlob.path) else { throw BackupError.integrityCheckFailed }
            try FileManager.default.moveItem(at: staged.stagedBlobURL, to: destBlob)
            movedFiles.append(destBlob)

            var relThumb: String?
            if let stagedThumb = staged.stagedThumbURL {
                let candidateRel = "thumbs/\(staged.newID.uuidString).sbxt"
                let destThumb = partitionRoot.appendingPathComponent(candidateRel)
                guard !FileManager.default.fileExists(atPath: destThumb.path) else { throw BackupError.integrityCheckFailed }
                try FileManager.default.moveItem(at: stagedThumb, to: destThumb)
                movedFiles.append(destThumb)
                relThumb = candidateRel
            }

            let mappedFolder = staged.entry.folderID.flatMap { folderIDMap[$0] ?? $0 }
            let aad = VaultItemRecord.metadataAAD(itemID: staged.newID, partitionID: keyRing.partitionID)
            let sealedMeta = try CryptoEngine.sealCodable(
                staged.entry.metadata,
                using: keyRing.metadataKey,
                aad: aad
            )

            let record = VaultItemRecord(
                id: staged.newID,
                vaultPartition: keyRing.partitionID,
                category: staged.entry.category,
                encryptedMetadataBlob: sealedMeta,
                relativeCiphertextPath: relBlob,
                relativeThumbnailPath: relThumb,
                encryptedSizeBytes: staged.ciphertextSize,
                ciphertextSHA256: staged.sha256,
                isFavorite: staged.entry.isFavorite,
                folderID: mappedFolder,
                createdAt: staged.entry.createdAt,
                updatedAt: staged.entry.updatedAt
            )
            restoreContext.insert(record)
        }

        try restoreContext.save()
        didCommit = true
        progress?(1.0)
        SafeLogger.record(.backup, eventCode: "encrypted_backup_restored")

        return BackupRestoreSummary(
            restoredItemsCount: stagedItems.count,
            restoredFoldersCount: manifest.folders.count,
            restoredNotesCount: manifest.notes.count,
            archiveCreatedAt: manifest.createdAt
        )
    }

    private static func backupChunkAAD(
        archiveID: UUID,
        itemID: UUID,
        chunkIndex: UInt64,
        isFinal: Bool
    ) -> Data {
        var data = Data("SBXBK2-CHUNK".utf8)
        withUnsafeBytes(of: archiveID.uuid) { data.append(contentsOf: $0) }
        withUnsafeBytes(of: itemID.uuid) { data.append(contentsOf: $0) }
        data.appendLittleEndian(chunkIndex)
        data.append(isFinal ? 0x01 : 0x00)
        return data
    }
}

