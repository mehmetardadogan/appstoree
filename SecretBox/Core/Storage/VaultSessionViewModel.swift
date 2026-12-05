import Foundation
import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import UIKit
import Observation

/// Central reactive ViewModel for the currently unlocked vault partition.
/// Automatically purges all decrypted items, notes, folders, and cached thumbnails the instant the vault locks.
@Observable
@MainActor
public final class VaultSessionViewModel {
    public private(set) var items: [DecryptedVaultItem] = []
    public private(set) var folders: [DecryptedVaultFolder] = []
    public private(set) var notes: [DecryptedSecureNote] = []
    public private(set) var usedStorageBytes: Int64 = 0
    public private(set) var availableStorageBytes: Int64 = 0
    public private(set) var isBusyImporting: Bool = false
    public private(set) var importProgress: Double = 0
    public private(set) var lastEncryptedBackupDate: Date?

    public let fileStore: VaultFileStore
    private let thumbnailCache = NSCache<NSString, UIImage>()

    public init(fileStore: VaultFileStore = VaultFileStore()) {
        self.fileStore = fileStore
        self.thumbnailCache.countLimit = 250
        self.thumbnailCache.totalCostLimit = 48 * 1024 * 1024 // 48 MB bounded thumbnail cache
        if let ts = UserDefaults.standard.object(forKey: "sbx.meta.last_backup_ts") as? Double {
            self.lastEncryptedBackupDate = Date(timeIntervalSince1970: ts)
        }
    }

    // MARK: - Derived Filtered Collections

    public var photos: [DecryptedVaultItem] {
        items.filter { $0.category == .photo }
    }

    public var videos: [DecryptedVaultItem] {
        items.filter { $0.category == .video }
    }

    public var documents: [DecryptedVaultItem] {
        items.filter { $0.category == .document || $0.category == .audio }
    }

    public var recentItems: [DecryptedVaultItem] {
        Array(items.sorted { $0.createdAt > $1.createdAt }.prefix(8))
    }

    // MARK: - Session Lifecycle

    public func loadUnlockedPartition(session: UnlockedVaultSession, modelContext: ModelContext) {
        let partition = session.keyRing.partitionID
        fileStore.cleanInterruptedStaging(partitionID: partition)

        do {
            let itemDesc = FetchDescriptor<VaultItemRecord>(
                predicate: #Predicate { $0.vaultPartition == partition },
                sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
            )
            let rawItems = try modelContext.fetch(itemDesc)
            items = rawItems.compactMap { try? fileStore.decryptRecord($0, keyRing: session.keyRing) }

            let folderDesc = FetchDescriptor<VaultFolderRecord>(
                predicate: #Predicate { $0.vaultPartition == partition },
                sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.createdAt)]
            )
            let rawFolders = try modelContext.fetch(folderDesc)
            folders = rawFolders.compactMap { try? fileStore.decryptFolder($0, keyRing: session.keyRing) }

            let noteDesc = FetchDescriptor<SecureNoteRecord>(
                predicate: #Predicate { $0.vaultPartition == partition },
                sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
            )
            let rawNotes = try modelContext.fetch(noteDesc)
            notes = rawNotes.compactMap { try? fileStore.decryptNote($0, keyRing: session.keyRing) }

            refreshStorageMetrics(partitionID: partition)
        } catch {
            SafeLogger.record(.storage, eventCode: "partition_load_failed", isError: true)
        }
    }

    /// Immediately clears all decrypted metadata, notes, thumbnails, and ephemeral preview files on lock.
    public func clearUnlockedStateOnLock() {
        items.removeAll()
        folders.removeAll()
        notes.removeAll()
        usedStorageBytes = 0
        thumbnailCache.removeAllObjects()
        SecureTempWorkspace.shared.purgeAll()
    }

    public func refreshStorageMetrics(partitionID: String) {
        usedStorageBytes = fileStore.calculatePartitionUsedBytes(partitionID: partitionID)
        availableStorageBytes = fileStore.availableDeviceBytes()
    }

    public func recordSuccessfulBackup() {
        let now = Date()
        lastEncryptedBackupDate = now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: "sbx.meta.last_backup_ts")
    }

    // MARK: - Thumbnail Access

    public func thumbnailImage(for item: DecryptedVaultItem, keyRing: VaultKeyRing) -> UIImage? {
        let cacheKey = item.id.uuidString as NSString
        if let cached = thumbnailCache.object(forKey: cacheKey) {
            return cached
        }
        guard let data = try? fileStore.decryptThumbnailData(for: item, keyRing: keyRing),
              let image = UIImage(data: data) else {
            return nil
        }
        thumbnailCache.setObject(image, forKey: cacheKey, cost: data.count)
        return image
    }

    // MARK: - CRUD Operations

    public func importFile(
        from url: URL,
        preferredFilename: String? = nil,
        categoryOverride: VaultItemCategory? = nil,
        folderID: UUID? = nil,
        session: UnlockedVaultSession,
        isPremium: Bool,
        modelContext: ModelContext,
        localizedQuotaError: String
    ) async throws -> DecryptedVaultItem {
        let ext = ((preferredFilename ?? url.lastPathComponent) as NSString).pathExtension.lowercased()
        let inferred = categoryOverride ?? VaultFileStore.inferCategory(for: .init(filenameExtension: ext) ?? .data)
        try enforceItemQuota(for: inferred, isPremium: isPremium, localizedMessage: localizedQuotaError)

        isBusyImporting = true
        importProgress = 0.05
        defer {
            isBusyImporting = false
            importProgress = 0
        }

        let created = try await fileStore.importFileFromURL(
            sourceURL: url,
            preferredFilename: preferredFilename,
            categoryOverride: inferred,
            folderID: folderID,
            keyRing: session.keyRing,
            modelContext: modelContext
        ) { [weak self] prog in
            Task { @MainActor [weak self] in
                self?.importProgress = prog
            }
        }

        items.insert(created, at: 0)
        refreshStorageMetrics(partitionID: session.keyRing.partitionID)
        return created
    }

    public func importData(
        _ data: Data,
        preferredFilename: String,
        category: VaultItemCategory,
        folderID: UUID? = nil,
        session: UnlockedVaultSession,
        isPremium: Bool,
        modelContext: ModelContext,
        localizedQuotaError: String
    ) async throws -> DecryptedVaultItem {
        try enforceItemQuota(for: category, isPremium: isPremium, localizedMessage: localizedQuotaError)
        isBusyImporting = true
        defer { isBusyImporting = false }

        let created = try await fileStore.importInMemoryData(
            data,
            preferredFilename: preferredFilename,
            category: category,
            folderID: folderID,
            keyRing: session.keyRing,
            modelContext: modelContext
        )
        items.insert(created, at: 0)
        refreshStorageMetrics(partitionID: session.keyRing.partitionID)
        return created
    }

    public func toggleFavorite(itemID: UUID, session: UnlockedVaultSession, modelContext: ModelContext) throws {
        let descriptor = FetchDescriptor<VaultItemRecord>(predicate: #Predicate { $0.id == itemID })
        guard let record = try modelContext.fetch(descriptor).first,
              record.vaultPartition == session.keyRing.partitionID else {
            return
        }
        record.isFavorite.toggle()
        record.updatedAt = Date()
        try modelContext.save()
        if let idx = items.firstIndex(where: { $0.id == itemID }) {
            items[idx].isFavorite = record.isFavorite
            items[idx].updatedAt = record.updatedAt
        }
    }

    public func moveItems(
        ids: Set<UUID>,
        toFolderID folderID: UUID?,
        session: UnlockedVaultSession,
        modelContext: ModelContext
    ) throws {
        let partition = session.keyRing.partitionID
        let descriptor = FetchDescriptor<VaultItemRecord>(predicate: #Predicate { $0.vaultPartition == partition })
        let matching = try modelContext.fetch(descriptor).filter { ids.contains($0.id) }
        let now = Date()
        for record in matching {
            record.folderID = folderID
            record.updatedAt = now
        }
        try modelContext.save()
        for idx in items.indices where ids.contains(items[idx].id) {
            items[idx].folderID = folderID
            items[idx].updatedAt = now
        }
    }

    public func renameItem(
        id: UUID,
        newName: String,
        session: UnlockedVaultSession,
        modelContext: ModelContext
    ) throws {
        try fileStore.renameItem(id: id, newName: newName, keyRing: session.keyRing, modelContext: modelContext)
        loadUnlockedPartition(session: session, modelContext: modelContext)
    }

    public func deleteItems(
        ids: Set<UUID>,
        session: UnlockedVaultSession,
        modelContext: ModelContext
    ) throws {
        for id in ids {
            thumbnailCache.removeObject(forKey: id.uuidString as NSString)
        }
        try fileStore.deleteItems(ids: ids, keyRing: session.keyRing, modelContext: modelContext)
        items.removeAll { ids.contains($0.id) }
        refreshStorageMetrics(partitionID: session.keyRing.partitionID)
    }

    public func createFolder(
        title: String,
        kind: VaultFolderKind,
        symbolName: String = "folder.fill",
        accentHex: String = "#8B5CF6",
        session: UnlockedVaultSession,
        isPremium: Bool,
        modelContext: ModelContext,
        localizedQuotaError: String
    ) throws -> DecryptedVaultFolder {
        guard VaultQuotaPolicy.canAddCustomFolder(currentCount: folders.count, isPremium: isPremium) else {
            throw StorageError.quotaExceeded(limitDescription: localizedQuotaError)
        }
        let created = try fileStore.createFolder(
            title: title,
            kind: kind,
            symbolName: symbolName,
            accentHex: accentHex,
            keyRing: session.keyRing,
            modelContext: modelContext
        )
        folders.append(created)
        return created
    }

    public func setFolderCoverItem(
        folderID: UUID,
        coverItemID: UUID?,
        session: UnlockedVaultSession,
        modelContext: ModelContext
    ) throws {
        let descriptor = FetchDescriptor<VaultFolderRecord>(predicate: #Predicate { $0.id == folderID })
        guard let record = try modelContext.fetch(descriptor).first,
              record.vaultPartition == session.keyRing.partitionID else {
            return
        }
        record.coverItemID = coverItemID
        record.updatedAt = Date()
        try modelContext.save()
        if let idx = folders.firstIndex(where: { $0.id == folderID }) {
            folders[idx].coverItemID = coverItemID
        }
    }

    public func deleteFolder(
        folderID: UUID,
        session: UnlockedVaultSession,
        modelContext: ModelContext
    ) throws {
        let partition = session.keyRing.partitionID
        let itemsInFolder = try modelContext.fetch(
            FetchDescriptor<VaultItemRecord>(predicate: #Predicate { $0.vaultPartition == partition })
        ).filter { $0.folderID == folderID }
        for item in itemsInFolder {
            item.folderID = nil
        }
        let folderDesc = FetchDescriptor<VaultFolderRecord>(predicate: #Predicate { $0.id == folderID })
        if let folder = try modelContext.fetch(folderDesc).first, folder.vaultPartition == partition {
            modelContext.delete(folder)
        }
        try modelContext.save()
        folders.removeAll { $0.id == folderID }
        for idx in items.indices where items[idx].folderID == folderID {
            items[idx].folderID = nil
        }
    }

    @discardableResult
    public func upsertNote(
        existingID: UUID?,
        payload: EncryptedNotePayload,
        isPinned: Bool,
        isFavorite: Bool,
        colorTag: NoteColorTag,
        session: UnlockedVaultSession,
        isPremium: Bool,
        modelContext: ModelContext,
        localizedQuotaError: String
    ) throws -> DecryptedSecureNote {
        if existingID == nil {
            guard VaultQuotaPolicy.canAddSecureNote(currentCount: notes.count, isPremium: isPremium) else {
                throw StorageError.quotaExceeded(limitDescription: localizedQuotaError)
            }
        }
        let saved = try fileStore.saveSecureNote(
            existingID: existingID,
            payload: payload,
            isPinned: isPinned,
            isFavorite: isFavorite,
            colorTag: colorTag,
            keyRing: session.keyRing,
            modelContext: modelContext
        )
        if let idx = notes.firstIndex(where: { $0.id == saved.id }) {
            notes[idx] = saved
        } else {
            notes.insert(saved, at: 0)
        }
        notes.sort { lhs, rhs in
            if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
            return lhs.updatedAt > rhs.updatedAt
        }
        return saved
    }

    public func deleteNote(noteID: UUID, session: UnlockedVaultSession, modelContext: ModelContext) throws {
        let descriptor = FetchDescriptor<SecureNoteRecord>(predicate: #Predicate { $0.id == noteID })
        if let record = try modelContext.fetch(descriptor).first,
           record.vaultPartition == session.keyRing.partitionID {
            modelContext.delete(record)
            try modelContext.save()
        }
        notes.removeAll { $0.id == noteID }
    }

    private func enforceItemQuota(for category: VaultItemCategory, isPremium: Bool, localizedMessage: String) throws {
        switch category {
        case .photo:
            guard VaultQuotaPolicy.canAddPhoto(currentCount: photos.count, isPremium: isPremium) else {
                throw StorageError.quotaExceeded(limitDescription: localizedMessage)
            }
        case .video:
            guard VaultQuotaPolicy.canAddVideo(currentCount: videos.count, isPremium: isPremium) else {
                throw StorageError.quotaExceeded(limitDescription: localizedMessage)
            }
        case .document, .audio:
            guard VaultQuotaPolicy.canAddDocument(currentCount: documents.count, isPremium: isPremium) else {
                throw StorageError.quotaExceeded(limitDescription: localizedMessage)
            }
        }
    }
}
