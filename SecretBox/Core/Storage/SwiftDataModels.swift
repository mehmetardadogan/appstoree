import Foundation
import SwiftData

public enum VaultItemCategory: String, Codable, CaseIterable, Sendable {
    case photo
    case video
    case document
    case audio
}

public enum VaultFolderKind: String, Codable, CaseIterable, Sendable {
    case photoAlbum
    case videoFolder
    case documentFolder
    case mixed
}

public enum NoteColorTag: String, Codable, CaseIterable, Sendable {
    case obsidian
    case electricViolet
    case sapphire
    case emerald
    case amber
    case crimson
}

/// Sensitive item metadata serialized as JSON and encrypted via AES-256-GCM BEFORE persisting to SwiftData.
public struct EncryptedItemMetadataPayload: Codable, Sendable, Equatable {
    public var originalFilename: String
    public var fileExtension: String
    public var utTypeIdentifier: String
    public var mimeType: String
    public var originalByteSize: Int64
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var durationSeconds: Double?
    public var originalCaptureDate: Date?

    public init(
        originalFilename: String,
        fileExtension: String,
        utTypeIdentifier: String,
        mimeType: String,
        originalByteSize: Int64,
        pixelWidth: Int? = nil,
        pixelHeight: Int? = nil,
        durationSeconds: Double? = nil,
        originalCaptureDate: Date? = nil
    ) {
        self.originalFilename = originalFilename
        self.fileExtension = fileExtension
        self.utTypeIdentifier = utTypeIdentifier
        self.mimeType = mimeType
        self.originalByteSize = originalByteSize
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.durationSeconds = durationSeconds
        self.originalCaptureDate = originalCaptureDate
    }
}

/// Sensitive folder metadata encrypted via AES-256-GCM before persisting to SwiftData.
public struct EncryptedFolderMetadataPayload: Codable, Sendable, Equatable {
    public var title: String
    public var symbolName: String
    public var accentHex: String

    public init(title: String, symbolName: String = "folder.fill", accentHex: String = "#8B5CF6") {
        self.title = title
        self.symbolName = symbolName
        self.accentHex = accentHex
    }
}

public struct NoteChecklistItem: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var text: String
    public var isCompleted: Bool

    public init(id: UUID = UUID(), text: String, isCompleted: Bool = false) {
        self.id = id
        self.text = text
        self.isCompleted = isCompleted
    }
}

/// Sensitive note payload encrypted via AES-256-GCM; never stored as plaintext in SwiftData, UserDefaults, or logs.
public struct EncryptedNotePayload: Codable, Sendable, Equatable {
    public var title: String
    public var bodyText: String
    public var categoryName: String
    public var checklist: [NoteChecklistItem]

    public init(
        title: String,
        bodyText: String,
        categoryName: String = "",
        checklist: [NoteChecklistItem] = []
    ) {
        self.title = title
        self.bodyText = bodyText
        self.categoryName = categoryName
        self.checklist = checklist
    }
}

// MARK: - SwiftData Persistent Models (Zero Plaintext User Content)

@Model
public final class VaultItemRecord {
    @Attribute(.unique) public var id: UUID
    public var vaultPartition: String
    public var categoryRaw: String
    public var encryptedMetadataBlob: Data
    public var relativeCiphertextPath: String
    public var relativeThumbnailPath: String?
    public var encryptedSizeBytes: Int64
    public var ciphertextSHA256: Data
    public var isFavorite: Bool
    public var folderID: UUID?
    public var createdAt: Date
    public var updatedAt: Date
    public var chunkSize: Int

    public init(
        id: UUID = UUID(),
        vaultPartition: String,
        category: VaultItemCategory,
        encryptedMetadataBlob: Data,
        relativeCiphertextPath: String,
        relativeThumbnailPath: String?,
        encryptedSizeBytes: Int64,
        ciphertextSHA256: Data,
        isFavorite: Bool = false,
        folderID: UUID? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        chunkSize: Int = SBXStreamHeader.defaultChunkSize
    ) {
        self.id = id
        self.vaultPartition = vaultPartition
        self.categoryRaw = category.rawValue
        self.encryptedMetadataBlob = encryptedMetadataBlob
        self.relativeCiphertextPath = relativeCiphertextPath
        self.relativeThumbnailPath = relativeThumbnailPath
        self.encryptedSizeBytes = encryptedSizeBytes
        self.ciphertextSHA256 = ciphertextSHA256
        self.isFavorite = isFavorite
        self.folderID = folderID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.chunkSize = chunkSize
    }

    public var category: VaultItemCategory {
        VaultItemCategory(rawValue: categoryRaw) ?? .document
    }

    public static func metadataAAD(itemID: UUID, partitionID: String) -> Data {
        Data("sbx.item.meta.\(partitionID).\(itemID.uuidString)".utf8)
    }
}

@Model
public final class VaultFolderRecord {
    @Attribute(.unique) public var id: UUID
    public var vaultPartition: String
    public var folderKindRaw: String
    public var encryptedMetadataBlob: Data
    public var coverItemID: UUID?
    public var sortOrder: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        vaultPartition: String,
        folderKind: VaultFolderKind,
        encryptedMetadataBlob: Data,
        coverItemID: UUID? = nil,
        sortOrder: Int = 0,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.vaultPartition = vaultPartition
        self.folderKindRaw = folderKind.rawValue
        self.encryptedMetadataBlob = encryptedMetadataBlob
        self.coverItemID = coverItemID
        self.sortOrder = sortOrder
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var folderKind: VaultFolderKind {
        VaultFolderKind(rawValue: folderKindRaw) ?? .mixed
    }

    public static func metadataAAD(folderID: UUID, partitionID: String) -> Data {
        Data("sbx.folder.meta.\(partitionID).\(folderID.uuidString)".utf8)
    }
}

@Model
public final class SecureNoteRecord {
    @Attribute(.unique) public var id: UUID
    public var vaultPartition: String
    public var encryptedPayloadBlob: Data
    public var isPinned: Bool
    public var isFavorite: Bool
    public var colorTagRaw: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        vaultPartition: String,
        encryptedPayloadBlob: Data,
        isPinned: Bool = false,
        isFavorite: Bool = false,
        colorTag: NoteColorTag = .obsidian,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.vaultPartition = vaultPartition
        self.encryptedPayloadBlob = encryptedPayloadBlob
        self.isPinned = isPinned
        self.isFavorite = isFavorite
        self.colorTagRaw = colorTag.rawValue
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var colorTag: NoteColorTag {
        NoteColorTag(rawValue: colorTagRaw) ?? .obsidian
    }

    public static func payloadAAD(noteID: UUID, partitionID: String) -> Data {
        Data("sbx.note.payload.\(partitionID).\(noteID.uuidString)".utf8)
    }
}

// MARK: - In-Memory Decrypted Domain Projections (Only While Vault Is Unlocked)

public struct DecryptedVaultItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let partitionID: String
    public let category: VaultItemCategory
    public var metadata: EncryptedItemMetadataPayload
    public let relativeCiphertextPath: String
    public let relativeThumbnailPath: String?
    public let encryptedSizeBytes: Int64
    public let ciphertextSHA256: Data
    public var isFavorite: Bool
    public var folderID: UUID?
    public let createdAt: Date
    public var updatedAt: Date
}

public struct DecryptedVaultFolder: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let partitionID: String
    public let folderKind: VaultFolderKind
    public var metadata: EncryptedFolderMetadataPayload
    public var coverItemID: UUID?
    public var sortOrder: Int
    public let createdAt: Date
    public var updatedAt: Date
}

public struct DecryptedSecureNote: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let partitionID: String
    public var payload: EncryptedNotePayload
    public var isPinned: Bool
    public var isFavorite: Bool
    public var colorTag: NoteColorTag
    public let createdAt: Date
    public var updatedAt: Date
}
