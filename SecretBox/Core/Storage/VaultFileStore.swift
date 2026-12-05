import Foundation
import SwiftData
import CryptoKit
import UniformTypeIdentifiers
import UIKit
import ImageIO
import AVFoundation

public enum StorageError: LocalizedError, Equatable {
    case vaultLocked
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case sourceFileUnreadable
    case itemNotFound
    case integrityCorrupted
    case quotaExceeded(limitDescription: String)

    public var errorDescription: String? {
        switch self {
        case .vaultLocked:
            return String(localized: "storage.error.locked", defaultValue: "Vault is currently locked.")
        case .insufficientDiskSpace:
            return String(localized: "storage.error.disk_full", defaultValue: "Insufficient free storage space on device to safely import this file.")
        case .sourceFileUnreadable:
            return String(localized: "storage.error.unreadable", defaultValue: "Selected file could not be read.")
        case .itemNotFound:
            return String(localized: "storage.error.not_found", defaultValue: "Encrypted file could not be located in the vault.")
        case .integrityCorrupted:
            return String(localized: "storage.error.integrity", defaultValue: "Encrypted file failed integrity verification.")
        case .quotaExceeded(let desc):
            return desc
        }
    }
}

/// Manages strictly-scoped ephemeral decrypted files (only for QuickLook or user-confirmed export) and securely shreds them.
public final class SecureTempWorkspace: @unchecked Sendable {
    public static let shared = SecureTempWorkspace()
    private let lock = NSLock()
    private let rootURL: URL

    public init(customRoot: URL? = nil) {
        if let customRoot {
            self.rootURL = customRoot
        } else {
            self.rootURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("sbx_ephemeral", isDirectory: true)
        }
        prepareDirectory()
    }

    public func makeEphemeralURL(preferredFilename: String) throws -> URL {
        lock.lock()
        defer { lock.unlock() }
        prepareDirectory()

        let sanitizedName = URL(fileURLWithPath: preferredFilename).lastPathComponent
        let safeLeaf = sanitizedName.isEmpty ? "item.bin" : sanitizedName
        let subDir = rootURL.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: subDir,
            withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableSubDir = subDir
        try? mutableSubDir.setResourceValues(values)
        return subDir.appendingPathComponent(safeLeaf, isDirectory: false)
    }

    /// Overwrites an ephemeral file with zeros before unlinking and removing its enclosing UUID directory.
    public func shredFile(at url: URL) {
        lock.lock()
        defer { lock.unlock() }
        zeroOutAndRemove(url)
        let parent = url.deletingLastPathComponent()
        if parent.path != rootURL.path && parent.path.hasPrefix(rootURL.path) {
            try? FileManager.default.removeItem(at: parent)
        }
    }

    /// Wipes every ephemeral preview/export file on launch, lock, or scene backgrounding.
    public func purgeAll() {
        lock.lock()
        defer { lock.unlock() }
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey]
        ) else {
            return
        }
        var regularFiles: [URL] = []
        for case let fileURL as URL in enumerator {
            if (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                regularFiles.append(fileURL)
            }
        }
        for file in regularFiles {
            zeroOutAndRemove(file)
        }
        try? FileManager.default.removeItem(at: rootURL)
        prepareDirectory()
        SafeLogger.record(.storage, eventCode: "ephemeral_workspace_purged")
    }

    private func prepareDirectory() {
        if !FileManager.default.fileExists(atPath: rootURL.path) {
            try? FileManager.default.createDirectory(
                at: rootURL,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete]
            )
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutable = rootURL
            try? mutable.setResourceValues(values)
        }
    }

    private func zeroOutAndRemove(_ fileURL: URL) {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
           let size = (attrs[.size] as? NSNumber)?.intValue,
           size > 0,
           let handle = try? FileHandle(forWritingTo: fileURL) {
            let zeroBlock = Data(repeating: 0, count: min(size, 64 * 1024))
            var remaining = size
            while remaining > 0 {
                let writeLen = min(remaining, zeroBlock.count)
                try? handle.write(contentsOf: zeroBlock.prefix(writeLen))
                remaining -= writeLen
            }
            try? handle.synchronize()
            try? handle.close()
        }
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// Atomic encrypted vault repository managing SwiftData records, SBX1 encrypted file blobs, and encrypted thumbnails.
public final class VaultFileStore: @unchecked Sendable {
    public let baseDirectoryURL: URL
    public var simulatedAvailableDiskBytesForTesting: Int64?

    private static let safetyHeadroomBytes: Int64 = 16 * 1024 * 1024 // 16 MB safety reserve

    public init(baseDirectoryURL: URL? = nil) {
        if let baseDirectoryURL {
            self.baseDirectoryURL = baseDirectoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            self.baseDirectoryURL = appSupport.appendingPathComponent("SecretBoxVault", isDirectory: true)
        }
        ensureProtectedDirectory(at: self.baseDirectoryURL)
    }

    // MARK: - Partition Directory Layout

    public func partitionRootURL(for partitionID: String) -> URL {
        let url = baseDirectoryURL
            .appendingPathComponent("Partitions", isDirectory: true)
            .appendingPathComponent(partitionID, isDirectory: true)
        ensureProtectedDirectory(at: url)
        return url
    }

    public func resolveBlobURL(partitionID: String, relativePath: String) -> URL {
        partitionRootURL(for: partitionID).appendingPathComponent(relativePath, isDirectory: false)
    }

    private func ensurePartitionSubdirectories(partitionID: String) -> (blobs: URL, thumbs: URL, staging: URL) {
        let root = partitionRootURL(for: partitionID)
        let blobs = root.appendingPathComponent("blobs", isDirectory: true)
        let thumbs = root.appendingPathComponent("thumbs", isDirectory: true)
        let staging = root.appendingPathComponent("staging", isDirectory: true)
        ensureProtectedDirectory(at: blobs)
        ensureProtectedDirectory(at: thumbs)
        ensureProtectedDirectory(at: staging)
        return (blobs, thumbs, staging)
    }

    private func ensureProtectedDirectory(at url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(
                at: url,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutableURL = url
        try? mutableURL.setResourceValues(values)
    }

    /// Cleans leftover interrupted staging artifacts on startup without touching committed encrypted blobs.
    public func cleanInterruptedStaging(partitionID: String) {
        let staging = partitionRootURL(for: partitionID).appendingPathComponent("staging", isDirectory: true)
        try? FileManager.default.removeItem(at: staging)
        ensureProtectedDirectory(at: staging)
    }

    // MARK: - Disk Capacity Metrics

    public func availableDeviceBytes() -> Int64 {
        if let simulated = simulatedAvailableDiskBytesForTesting {
            return simulated
        }
        let values = try? baseDirectoryURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values?.volumeAvailableCapacityForImportantUsage {
            return Int64(available)
        }
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: baseDirectoryURL.path),
           let free = (attrs[.systemFreeSize] as? NSNumber)?.int64Value {
            return free
        }
        return 10 * 1024 * 1024 * 1024
    }

    public func verifySufficientSpace(forPlaintextBytes bytes: Int64) throws {
        // Account for GCM framing + thumbnail + safety reserve
        let estimatedRequired = bytes + max(bytes / 50, 256 * 1024) + Self.safetyHeadroomBytes
        let available = availableDeviceBytes()
        guard available >= estimatedRequired else {
            SafeLogger.record(.storage, eventCode: "insufficient_disk_space", isError: true)
            throw StorageError.insufficientDiskSpace(requiredBytes: estimatedRequired, availableBytes: available)
        }
    }

    public func calculatePartitionUsedBytes(partitionID: String) -> Int64 {
        let root = partitionRootURL(for: partitionID)
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               values.isRegularFile == true,
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    // MARK: - Atomic Staged File Import

    @MainActor
    public func importFileFromURL(
        sourceURL: URL,
        preferredFilename: String? = nil,
        categoryOverride: VaultItemCategory? = nil,
        folderID: UUID? = nil,
        keyRing: VaultKeyRing,
        modelContext: ModelContext,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> DecryptedVaultItem {
        guard FileManager.default.fileExists(atPath: sourceURL.path) else {
            throw StorageError.sourceFileUnreadable
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: sourceURL.path)
        let originalSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let creationDate = attrs[.creationDate] as? Date
        try verifySufficientSpace(forPlaintextBytes: originalSize)

        let rawFilename = preferredFilename ?? sourceURL.lastPathComponent
        let cleanFilename = rawFilename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Untitled"
            : rawFilename
        let ext = (cleanFilename as NSString).pathExtension.lowercased()
        let utType = UTType(filenameExtension: ext) ?? .data
        let mimeType = utType.preferredMIMEType ?? "application/octet-stream"
        let resolvedCategory = categoryOverride ?? Self.inferCategory(for: utType)

        let itemID = UUID()
        let dirs = ensurePartitionSubdirectories(partitionID: keyRing.partitionID)
        let stagedBlobURL = dirs.staging.appendingPathComponent("\(itemID.uuidString).sbx.tmp")
        let stagedThumbURL = dirs.staging.appendingPathComponent("\(itemID.uuidString).thumb.tmp")

        let finalRelativeBlob = "blobs/\(itemID.uuidString).sbx"
        let finalBlobURL = partitionRootURL(for: keyRing.partitionID).appendingPathComponent(finalRelativeBlob)
        var finalRelativeThumb: String?
        var finalThumbURL: URL?

        // Media inspection (dimensions / duration / thumbnail) without loading whole media into RAM
        let mediaDetails = await inspectMediaAndCreateThumbnail(
            at: sourceURL,
            category: resolvedCategory,
            thumbnailDestinationURL: stagedThumbURL,
            thumbnailKey: keyRing.thumbnailKey,
            itemID: itemID,
            partitionID: keyRing.partitionID
        )

        do {
            // Stream-encrypt file on background thread in 4 MB authenticated chunks
            let encryptionResult = try await Task.detached(priority: .userInitiated) {
                try CryptoEngine.encryptFileStream(
                    sourceURL: sourceURL,
                    destinationURL: stagedBlobURL,
                    fileID: itemID,
                    partitionID: keyRing.partitionID,
                    key: keyRing.fileKey,
                    chunkSize: SBXStreamHeader.defaultChunkSize,
                    progress: progress
                )
            }.value

            // Move staged ciphertext atomically to committed blobs directory
            if FileManager.default.fileExists(atPath: finalBlobURL.path) {
                try FileManager.default.removeItem(at: finalBlobURL)
            }
            try FileManager.default.moveItem(at: stagedBlobURL, to: finalBlobURL)
            try applyCompleteUnlessOpenProtection(to: finalBlobURL)

            if mediaDetails.hasThumbnail && FileManager.default.fileExists(atPath: stagedThumbURL.path) {
                let relThumb = "thumbs/\(itemID.uuidString).sbxt"
                let destThumb = partitionRootURL(for: keyRing.partitionID).appendingPathComponent(relThumb)
                if FileManager.default.fileExists(atPath: destThumb.path) {
                    try FileManager.default.removeItem(at: destThumb)
                }
                try FileManager.default.moveItem(at: stagedThumbURL, to: destThumb)
                try applyCompleteUnlessOpenProtection(to: destThumb)
                finalRelativeThumb = relThumb
                finalThumbURL = destThumb
            }

            let metadata = EncryptedItemMetadataPayload(
                originalFilename: cleanFilename,
                fileExtension: ext,
                utTypeIdentifier: utType.identifier,
                mimeType: mimeType,
                originalByteSize: originalSize,
                pixelWidth: mediaDetails.width,
                pixelHeight: mediaDetails.height,
                durationSeconds: mediaDetails.durationSeconds,
                originalCaptureDate: creationDate
            )

            let aad = VaultItemRecord.metadataAAD(itemID: itemID, partitionID: keyRing.partitionID)
            let encryptedMeta = try CryptoEngine.sealCodable(metadata, using: keyRing.metadataKey, aad: aad)

            let now = Date()
            let record = VaultItemRecord(
                id: itemID,
                vaultPartition: keyRing.partitionID,
                category: resolvedCategory,
                encryptedMetadataBlob: encryptedMeta,
                relativeCiphertextPath: finalRelativeBlob,
                relativeThumbnailPath: finalRelativeThumb,
                encryptedSizeBytes: encryptionResult.ciphertextSize,
                ciphertextSHA256: encryptionResult.ciphertextSHA256,
                isFavorite: false,
                folderID: folderID,
                createdAt: now,
                updatedAt: now
            )

            modelContext.insert(record)
            try modelContext.save()
            SafeLogger.record(.storage, eventCode: "file_imported_atomically")

            return DecryptedVaultItem(
                id: itemID,
                partitionID: keyRing.partitionID,
                category: resolvedCategory,
                metadata: metadata,
                relativeCiphertextPath: finalRelativeBlob,
                relativeThumbnailPath: finalRelativeThumb,
                encryptedSizeBytes: encryptionResult.ciphertextSize,
                ciphertextSHA256: encryptionResult.ciphertextSHA256,
                isFavorite: false,
                folderID: folderID,
                createdAt: now,
                updatedAt: now
            )
        } catch {
            // Clean rollback so partial/failed imports leave zero orphaned ciphertext or DB rows
            try? FileManager.default.removeItem(at: stagedBlobURL)
            try? FileManager.default.removeItem(at: stagedThumbURL)
            try? FileManager.default.removeItem(at: finalBlobURL)
            if let finalThumbURL {
                try? FileManager.default.removeItem(at: finalThumbURL)
            }
            SafeLogger.record(.storage, eventCode: "file_import_rolled_back", isError: true)
            throw error
        }
    }

    /// Imports in-memory Data (such as a freshly captured camera photo) via a protected ephemeral staging file.
    @MainActor
    public func importInMemoryData(
        _ data: Data,
        preferredFilename: String,
        category: VaultItemCategory,
        folderID: UUID? = nil,
        keyRing: VaultKeyRing,
        modelContext: ModelContext
    ) async throws -> DecryptedVaultItem {
        try verifySufficientSpace(forPlaintextBytes: Int64(data.count))
        let ephemeralSource = try SecureTempWorkspace.shared.makeEphemeralURL(preferredFilename: preferredFilename)
        defer {
            SecureTempWorkspace.shared.shredFile(at: ephemeralSource)
        }
        try data.write(to: ephemeralSource, options: [.atomic, .completeFileProtection])
        return try await importFileFromURL(
            sourceURL: ephemeralSource,
            preferredFilename: preferredFilename,
            categoryOverride: category,
            folderID: folderID,
            keyRing: keyRing,
            modelContext: modelContext
        )
    }

    // MARK: - Reading, Decrypting & Thumbnail Loading

    public func decryptRecord(_ record: VaultItemRecord, keyRing: VaultKeyRing) throws -> DecryptedVaultItem {
        let aad = VaultItemRecord.metadataAAD(itemID: record.id, partitionID: keyRing.partitionID)
        let metadata = try CryptoEngine.openCodable(
            EncryptedItemMetadataPayload.self,
            from: record.encryptedMetadataBlob,
            using: keyRing.metadataKey,
            aad: aad
        )
        return DecryptedVaultItem(
            id: record.id,
            partitionID: record.vaultPartition,
            category: record.category,
            metadata: metadata,
            relativeCiphertextPath: record.relativeCiphertextPath,
            relativeThumbnailPath: record.relativeThumbnailPath,
            encryptedSizeBytes: record.encryptedSizeBytes,
            ciphertextSHA256: record.ciphertextSHA256,
            isFavorite: record.isFavorite,
            folderID: record.folderID,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt
        )
    }

    public func decryptThumbnailData(for item: DecryptedVaultItem, keyRing: VaultKeyRing) throws -> Data? {
        guard let relThumb = item.relativeThumbnailPath else { return nil }
        let thumbURL = resolveBlobURL(partitionID: item.partitionID, relativePath: relThumb)
        guard FileManager.default.fileExists(atPath: thumbURL.path) else { return nil }
        let encrypted = try Data(contentsOf: thumbURL)
        let aad = Self.thumbnailAAD(itemID: item.id, partitionID: item.partitionID)
        return try CryptoEngine.open(combinedCiphertext: encrypted, using: keyRing.thumbnailKey, aad: aad)
    }

    /// Decrypts a small-to-medium vault item (e.g. photo) directly into RAM after verifying SHA-256 integrity.
    public func decryptItemToMemory(_ item: DecryptedVaultItem, keyRing: VaultKeyRing) throws -> Data {
        let encryptedURL = resolveBlobURL(partitionID: item.partitionID, relativePath: item.relativeCiphertextPath)
        guard FileManager.default.fileExists(atPath: encryptedURL.path) else {
            throw StorageError.itemNotFound
        }
        let actualSHA = try CryptoEngine.computeFileSHA256(at: encryptedURL)
        guard CryptoEngine.constantTimeEqual(actualSHA, item.ciphertextSHA256) else {
            throw StorageError.integrityCorrupted
        }
        let header = try CryptoEngine.inspectStreamHeader(at: encryptedURL)
        if header.totalPlaintextBytes == 0 {
            return Data()
        }
        let result = try CryptoEngine.decryptPlaintextRange(
            encryptedURL: encryptedURL,
            partitionID: item.partitionID,
            key: keyRing.fileKey,
            range: 0..<header.totalPlaintextBytes
        )
        return result.data
    }

    /// Decrypts a vault item to a strictly-protected ephemeral file URL (for QuickLook preview or user-approved export).
    public func decryptItemToEphemeralURL(_ item: DecryptedVaultItem, keyRing: VaultKeyRing) throws -> URL {
        let encryptedURL = resolveBlobURL(partitionID: item.partitionID, relativePath: item.relativeCiphertextPath)
        guard FileManager.default.fileExists(atPath: encryptedURL.path) else {
            throw StorageError.itemNotFound
        }
        let destinationURL = try SecureTempWorkspace.shared.makeEphemeralURL(
            preferredFilename: item.metadata.originalFilename
        )
        do {
            try CryptoEngine.decryptFileStream(
                encryptedURL: encryptedURL,
                destinationURL: destinationURL,
                expectedPartitionID: item.partitionID,
                expectedSHA256: item.ciphertextSHA256,
                key: keyRing.fileKey
            )
            return destinationURL
        } catch {
            SecureTempWorkspace.shared.shredFile(at: destinationURL)
            throw error
        }
    }

    // MARK: - Item Mutations & Deletion

    @MainActor
    public func renameItem(
        id: UUID,
        newName: String,
        keyRing: VaultKeyRing,
        modelContext: ModelContext
    ) throws {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let descriptor = FetchDescriptor<VaultItemRecord>(predicate: #Predicate { $0.id == id })
        guard let record = try modelContext.fetch(descriptor).first,
              record.vaultPartition == keyRing.partitionID else {
            throw StorageError.itemNotFound
        }
        let aad = VaultItemRecord.metadataAAD(itemID: record.id, partitionID: keyRing.partitionID)
        var meta = try CryptoEngine.openCodable(
            EncryptedItemMetadataPayload.self,
            from: record.encryptedMetadataBlob,
            using: keyRing.metadataKey,
            aad: aad
        )
        if !meta.fileExtension.isEmpty && !trimmed.lowercased().hasSuffix("." + meta.fileExtension.lowercased()) {
            meta.originalFilename = "\(trimmed).\(meta.fileExtension)"
        } else {
            meta.originalFilename = trimmed
        }
        record.encryptedMetadataBlob = try CryptoEngine.sealCodable(meta, using: keyRing.metadataKey, aad: aad)
        record.updatedAt = Date()
        try modelContext.save()
    }

    @MainActor
    public func deleteItems(
        ids: Set<UUID>,
        keyRing: VaultKeyRing,
        modelContext: ModelContext
    ) throws {
        let targetPartition = keyRing.partitionID
        let descriptor = FetchDescriptor<VaultItemRecord>(
            predicate: #Predicate { $0.vaultPartition == targetPartition }
        )
        let records = try modelContext.fetch(descriptor).filter { ids.contains($0.id) }
        for record in records {
            let blobURL = resolveBlobURL(partitionID: targetPartition, relativePath: record.relativeCiphertextPath)
            try? FileManager.default.removeItem(at: blobURL)
            if let relThumb = record.relativeThumbnailPath {
                let thumbURL = resolveBlobURL(partitionID: targetPartition, relativePath: relThumb)
                try? FileManager.default.removeItem(at: thumbURL)
            }
            modelContext.delete(record)
        }
        try modelContext.save()
        SafeLogger.record(.storage, eventCode: "items_deleted")
    }

    @MainActor
    public func wipePartitionCompletely(partitionID: String, modelContext: ModelContext) throws {
        let itemsDesc = FetchDescriptor<VaultItemRecord>(predicate: #Predicate { $0.vaultPartition == partitionID })
        for item in try modelContext.fetch(itemsDesc) {
            modelContext.delete(item)
        }
        let foldersDesc = FetchDescriptor<VaultFolderRecord>(predicate: #Predicate { $0.vaultPartition == partitionID })
        for folder in try modelContext.fetch(foldersDesc) {
            modelContext.delete(folder)
        }
        let notesDesc = FetchDescriptor<SecureNoteRecord>(predicate: #Predicate { $0.vaultPartition == partitionID })
        for note in try modelContext.fetch(notesDesc) {
            modelContext.delete(note)
        }
        try modelContext.save()

        let dir = partitionRootURL(for: partitionID)
        try? FileManager.default.removeItem(at: dir)
        SafeLogger.record(.storage, eventCode: "partition_wiped_completely")
    }

    // MARK: - Folder & Note Helpers

    @MainActor
    public func createFolder(
        title: String,
        kind: VaultFolderKind,
        symbolName: String = "folder.fill",
        accentHex: String = "#8B5CF6",
        keyRing: VaultKeyRing,
        modelContext: ModelContext
    ) throws -> DecryptedVaultFolder {
        let id = UUID()
        let meta = EncryptedFolderMetadataPayload(title: title, symbolName: symbolName, accentHex: accentHex)
        let aad = VaultFolderRecord.metadataAAD(folderID: id, partitionID: keyRing.partitionID)
        let encrypted = try CryptoEngine.sealCodable(meta, using: keyRing.metadataKey, aad: aad)
        let now = Date()
        let record = VaultFolderRecord(
            id: id,
            vaultPartition: keyRing.partitionID,
            folderKind: kind,
            encryptedMetadataBlob: encrypted,
            createdAt: now,
            updatedAt: now
        )
        modelContext.insert(record)
        try modelContext.save()
        return DecryptedVaultFolder(
            id: id,
            partitionID: keyRing.partitionID,
            folderKind: kind,
            metadata: meta,
            coverItemID: nil,
            sortOrder: 0,
            createdAt: now,
            updatedAt: now
        )
    }

    public func decryptFolder(_ record: VaultFolderRecord, keyRing: VaultKeyRing) throws -> DecryptedVaultFolder {
        let aad = VaultFolderRecord.metadataAAD(folderID: record.id, partitionID: keyRing.partitionID)
        let meta = try CryptoEngine.openCodable(
            EncryptedFolderMetadataPayload.self,
            from: record.encryptedMetadataBlob,
            using: keyRing.metadataKey,
            aad: aad
        )
        return DecryptedVaultFolder(
            id: record.id,
            partitionID: record.vaultPartition,
            folderKind: record.folderKind,
            metadata: meta,
            coverItemID: record.coverItemID,
            sortOrder: record.sortOrder,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt
        )
    }

    @MainActor
    public func saveSecureNote(
        existingID: UUID? = nil,
        payload: EncryptedNotePayload,
        isPinned: Bool,
        isFavorite: Bool,
        colorTag: NoteColorTag,
        keyRing: VaultKeyRing,
        modelContext: ModelContext
    ) throws -> DecryptedSecureNote {
        let now = Date()
        if let existingID {
            let descriptor = FetchDescriptor<SecureNoteRecord>(predicate: #Predicate { $0.id == existingID })
            if let existing = try modelContext.fetch(descriptor).first,
               existing.vaultPartition == keyRing.partitionID {
                let aad = SecureNoteRecord.payloadAAD(noteID: existing.id, partitionID: keyRing.partitionID)
                existing.encryptedPayloadBlob = try CryptoEngine.sealCodable(payload, using: keyRing.noteKey, aad: aad)
                existing.isPinned = isPinned
                existing.isFavorite = isFavorite
                existing.colorTagRaw = colorTag.rawValue
                existing.updatedAt = now
                try modelContext.save()
                return DecryptedSecureNote(
                    id: existing.id,
                    partitionID: existing.vaultPartition,
                    payload: payload,
                    isPinned: isPinned,
                    isFavorite: isFavorite,
                    colorTag: colorTag,
                    createdAt: existing.createdAt,
                    updatedAt: now
                )
            }
        }

        let newID = UUID()
        let aad = SecureNoteRecord.payloadAAD(noteID: newID, partitionID: keyRing.partitionID)
        let encrypted = try CryptoEngine.sealCodable(payload, using: keyRing.noteKey, aad: aad)
        let record = SecureNoteRecord(
            id: newID,
            vaultPartition: keyRing.partitionID,
            encryptedPayloadBlob: encrypted,
            isPinned: isPinned,
            isFavorite: isFavorite,
            colorTag: colorTag,
            createdAt: now,
            updatedAt: now
        )
        modelContext.insert(record)
        try modelContext.save()
        return DecryptedSecureNote(
            id: newID,
            partitionID: keyRing.partitionID,
            payload: payload,
            isPinned: isPinned,
            isFavorite: isFavorite,
            colorTag: colorTag,
            createdAt: now,
            updatedAt: now
        )
    }

    public func decryptNote(_ record: SecureNoteRecord, keyRing: VaultKeyRing) throws -> DecryptedSecureNote {
        let aad = SecureNoteRecord.payloadAAD(noteID: record.id, partitionID: keyRing.partitionID)
        let payload = try CryptoEngine.openCodable(
            EncryptedNotePayload.self,
            from: record.encryptedPayloadBlob,
            using: keyRing.noteKey,
            aad: aad
        )
        return DecryptedSecureNote(
            id: record.id,
            partitionID: record.vaultPartition,
            payload: payload,
            isPinned: record.isPinned,
            isFavorite: record.isFavorite,
            colorTag: record.colorTag,
            createdAt: record.createdAt,
            updatedAt: record.updatedAt
        )
    }

    // MARK: - Private Media & Thumbnail Pipeline

    private struct MediaInspectionResult: Sendable {
        var width: Int?
        var height: Int?
        var durationSeconds: Double?
        var hasThumbnail: Bool = false
    }

    private func inspectMediaAndCreateThumbnail(
        at sourceURL: URL,
        category: VaultItemCategory,
        thumbnailDestinationURL: URL,
        thumbnailKey: SymmetricKey,
        itemID: UUID,
        partitionID: String
    ) async -> MediaInspectionResult {
        var result = MediaInspectionResult()

        switch category {
        case .photo:
            guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
                return result
            }
            if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {
                result.width = properties[kCGImagePropertyPixelWidth] as? Int
                result.height = properties[kCGImagePropertyPixelHeight] as? Int
            }
            let downsampleOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 420
            ]
            if let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary),
               let jpegData = UIImage(cgImage: cgThumb).jpegData(compressionQuality: 0.76) {
                let aad = Self.thumbnailAAD(itemID: itemID, partitionID: partitionID)
                if let sealed = try? CryptoEngine.seal(plaintext: jpegData, using: thumbnailKey, aad: aad) {
                    try? sealed.write(to: thumbnailDestinationURL, options: [.atomic])
                    result.hasThumbnail = true
                }
            }

        case .video:
            let asset = AVURLAsset(url: sourceURL)
            if let duration = try? await asset.load(.duration) {
                let seconds = CMTimeGetSeconds(duration)
                if seconds.isFinite && seconds >= 0 {
                    result.durationSeconds = seconds
                }
            }
            if let tracks = try? await asset.loadTracks(withMediaType: .video),
               let firstTrack = tracks.first,
               let size = try? await firstTrack.load(.naturalSize) {
                result.width = Int(abs(size.width))
                result.height = Int(abs(size.height))
            }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            let captureTime = CMTime(seconds: min(0.5, (result.durationSeconds ?? 0) * 0.1), preferredTimescale: 600)
            if let (cgImage, _) = try? await generator.image(at: captureTime),
               let jpegData = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.76) {
                let aad = Self.thumbnailAAD(itemID: itemID, partitionID: partitionID)
                if let sealed = try? CryptoEngine.seal(plaintext: jpegData, using: thumbnailKey, aad: aad) {
                    try? sealed.write(to: thumbnailDestinationURL, options: [.atomic])
                    result.hasThumbnail = true
                }
            }

        case .audio:
            let asset = AVURLAsset(url: sourceURL)
            if let duration = try? await asset.load(.duration) {
                let seconds = CMTimeGetSeconds(duration)
                if seconds.isFinite && seconds >= 0 {
                    result.durationSeconds = seconds
                }
            }

        case .document:
            break
        }

        return result
    }

    private func applyCompleteUnlessOpenProtection(to url: URL) throws {
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUnlessOpen],
            ofItemAtPath: url.path
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }

    public static func inferCategory(for type: UTType) -> VaultItemCategory {
        if type.conforms(to: .movie) || type.conforms(to: .video) || type.conforms(to: .mpeg4Movie) || type.conforms(to: .quickTimeMovie) {
            return .video
        }
        if type.conforms(to: .image) {
            return .photo
        }
        if type.conforms(to: .audio) {
            return .audio
        }
        return .document
    }

    public static func thumbnailAAD(itemID: UUID, partitionID: String) -> Data {
        Data("sbx.item.thumb.\(partitionID).\(itemID.uuidString)".utf8)
    }
}
