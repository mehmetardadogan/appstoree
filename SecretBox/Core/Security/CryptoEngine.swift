import Foundation
import CryptoKit
import CommonCrypto
import Security

/// Domain-separated cryptographic key hierarchy derived from a 256-bit Vault Master Key (VMK).
public struct VaultKeyRing: Sendable {
    public let partitionID: String
    public let fileKey: SymmetricKey
    public let metadataKey: SymmetricKey
    public let thumbnailKey: SymmetricKey
    public let noteKey: SymmetricKey

    public init(masterKey: SymmetricKey, partitionID: String) {
        self.partitionID = partitionID
        let partitionSalt = Data(("com.ardacode.secretbox.partition." + partitionID).utf8)
        self.fileKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            salt: partitionSalt,
            info: Data("sbx.v1.file-encryption".utf8),
            outputByteCount: 32
        )
        self.metadataKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            salt: partitionSalt,
            info: Data("sbx.v1.metadata-encryption".utf8),
            outputByteCount: 32
        )
        self.thumbnailKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            salt: partitionSalt,
            info: Data("sbx.v1.thumbnail-encryption".utf8),
            outputByteCount: 32
        )
        self.noteKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: masterKey,
            salt: partitionSalt,
            info: Data("sbx.v1.secure-note-encryption".utf8),
            outputByteCount: 32
        )
    }
}

public enum CryptoEngineError: LocalizedError, Equatable {
    case randomGenerationFailed(OSStatus)
    case keyDerivationFailed(Int32)
    case invalidEnvelopeFormat
    case unsupportedStreamVersion
    case authenticationFailed
    case corruptedStreamHeader
    case unexpectedChunkCount
    case integrityCheckMismatch
    case invalidChunkBounds
    case fileIOError

    public var errorDescription: String? {
        switch self {
        case .randomGenerationFailed:
            return String(localized: "crypto.error.rng", defaultValue: "Cryptographic random generator failed.")
        case .keyDerivationFailed:
            return String(localized: "crypto.error.kdf", defaultValue: "Key derivation failed.")
        case .invalidEnvelopeFormat, .corruptedStreamHeader, .unexpectedChunkCount, .invalidChunkBounds:
            return String(localized: "crypto.error.corrupted", defaultValue: "Encrypted file structure is invalid or corrupted.")
        case .unsupportedStreamVersion:
            return String(localized: "crypto.error.version", defaultValue: "Encrypted file version is not supported.")
        case .authenticationFailed, .integrityCheckMismatch:
            return String(localized: "crypto.error.auth", defaultValue: "Decryption failed: invalid key or tampered data.")
        case .fileIOError:
            return String(localized: "crypto.error.io", defaultValue: "Encrypted file I/O operation failed.")
        }
    }
}

/// Binary header layout of SBX1 chunked authenticated encrypted files (48 bytes fixed).
/// Offset 0..4   : Magic "SBX1" (4 bytes)
/// Offset 4..6   : Version UInt16 little-endian (1)
/// Offset 6..8   : Flags UInt16 little-endian (0)
/// Offset 8..12  : Plaintext chunk size UInt32 little-endian (default 4_194_304 = 4 MB)
/// Offset 12..20 : Total plaintext byte length UInt64 little-endian
/// Offset 20..28 : Total chunk count UInt64 little-endian
/// Offset 28..44 : File UUID bytes (16 bytes)
/// Offset 44..48 : Header CRC/Reserved UInt32 little-endian (0)
public struct SBXStreamHeader: Sendable, Equatable {
    public static let magic = Data([0x53, 0x42, 0x58, 0x31]) // "SBX1"
    public static let headerByteCount = 48
    public static let currentVersion: UInt16 = 1
    public static let defaultChunkSize: Int = 4 * 1024 * 1024 // 4 MB
    public static let nonceByteCount = 12
    public static let tagByteCount = 16

    public let version: UInt16
    public let chunkPlainSize: Int
    public let totalPlaintextBytes: UInt64
    public let totalChunks: UInt64
    public let fileID: UUID

    public func serialized() -> Data {
        var data = Data(capacity: Self.headerByteCount)
        data.append(Self.magic)
        data.appendLittleEndian(version)
        data.appendLittleEndian(UInt16(0))
        data.appendLittleEndian(UInt32(chunkPlainSize))
        data.appendLittleEndian(totalPlaintextBytes)
        data.appendLittleEndian(totalChunks)
        withUnsafeBytes(of: fileID.uuid) { data.append(contentsOf: $0) }
        data.appendLittleEndian(UInt32(0))
        return data
    }

    public static func parse(from data: Data) throws -> SBXStreamHeader {
        guard data.count >= headerByteCount else {
            throw CryptoEngineError.corruptedStreamHeader
        }
        guard data.prefix(4) == magic else {
            throw CryptoEngineError.invalidEnvelopeFormat
        }
        let version: UInt16 = data.readLittleEndian(at: 4)
        guard version == currentVersion else {
            throw CryptoEngineError.unsupportedStreamVersion
        }
        let chunkSize = Int(data.readLittleEndian(at: 8) as UInt32)
        guard chunkSize >= 4096 && chunkSize <= 32 * 1024 * 1024 else {
            throw CryptoEngineError.corruptedStreamHeader
        }
        let totalPlain: UInt64 = data.readLittleEndian(at: 12)
        let totalChunks: UInt64 = data.readLittleEndian(at: 20)

        let expectedChunks: UInt64 = totalPlain == 0
            ? 1
            : 1 + (totalPlain - 1) / UInt64(chunkSize)
        guard totalChunks == expectedChunks else {
            throw CryptoEngineError.unexpectedChunkCount
        }

        var uuidBytes: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        _ = withUnsafeMutableBytes(of: &uuidBytes) { dest in
            data.subdata(in: 28..<44).copyBytes(to: dest)
        }
        return SBXStreamHeader(
            version: version,
            chunkPlainSize: chunkSize,
            totalPlaintextBytes: totalPlain,
            totalChunks: totalChunks,
            fileID: UUID(uuid: uuidBytes)
        )
    }
}

/// Core Apple CryptoKit AES-256-GCM encryption engine supporting both atomic envelopes and memory-safe 4 MB chunked streams.
public enum CryptoEngine {
    public static let defaultPBKDF2Iterations: Int = 310_000

    /// Generates cryptographically secure random bytes using SecRandomCopyBytes.
    public static func randomBytes(count: Int) throws -> Data {
        var buffer = Data(count: count)
        let status = buffer.withUnsafeMutableBytes { rawBuffer -> OSStatus in
            guard let baseAddress = rawBuffer.baseAddress else { return errSecParam }
            return SecRandomCopyBytes(kSecRandomDefault, count, baseAddress)
        }
        guard status == errSecSuccess else {
            SafeLogger.record(.crypto, eventCode: "rng_failure", isError: true)
            throw CryptoEngineError.randomGenerationFailed(status)
        }
        return buffer
    }

    /// Generates a fresh 256-bit SymmetricKey using OS CSPRNG.
    public static func generateMasterKey() throws -> SymmetricKey {
        let keyData = try randomBytes(count: 32)
        return SymmetricKey(data: keyData)
    }

    /// Derives a 256-bit key from a user secret (PIN or backup password) using PBKDF2-HMAC-SHA256.
    public static func deriveKeyPBKDF2(
        secret: String,
        salt: Data,
        iterations: Int = defaultPBKDF2Iterations,
        keyByteCount: Int = 32
    ) throws -> SymmetricKey {
        let secretData = Data(secret.utf8)
        var derivedData = Data(repeating: 0, count: keyByteCount)

        let derivationStatus: Int32 = derivedData.withUnsafeMutableBytes { derivedBytes in
            salt.withUnsafeBytes { saltBytes in
                secretData.withUnsafeBytes { passwordBytes in
                    guard let derivedBase = derivedBytes.bindMemory(to: UInt8.self).baseAddress,
                          let saltBase = saltBytes.bindMemory(to: UInt8.self).baseAddress else {
                        return Int32(kCCParamError)
                    }
                    let passwordPtr = passwordBytes.bindMemory(to: Int8.self).baseAddress
                    return CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordPtr,
                        secretData.count,
                        saltBase,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        derivedBase,
                        keyByteCount
                    )
                }
            }
        }

        guard derivationStatus == kCCSuccess else {
            SafeLogger.record(.crypto, eventCode: "pbkdf2_failure", isError: true)
            throw CryptoEngineError.keyDerivationFailed(derivationStatus)
        }

        defer {
            derivedData.resetBytes(in: 0..<derivedData.count)
        }
        return SymmetricKey(data: derivedData)
    }

    /// Constant-time byte comparison to prevent timing side-channel leaks.
    public static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for idx in 0..<lhs.count {
            diff |= lhs[idx] ^ rhs[idx]
        }
        return diff == 0
    }

    /// Encrypts in-memory data using AES-256-GCM with a unique 96-bit random nonce and optional AAD context binding.
    public static func seal(
        plaintext: Data,
        using key: SymmetricKey,
        aad: Data = Data()
    ) throws -> Data {
        let nonce = AES.GCM.Nonce()
        let sealedBox = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad)
        guard let combined = sealedBox.combined else {
            throw CryptoEngineError.invalidEnvelopeFormat
        }
        return combined
    }

    /// Decrypts and authenticates AES-256-GCM combined representation (nonce || ciphertext || tag).
    public static func open(
        combinedCiphertext: Data,
        using key: SymmetricKey,
        aad: Data = Data()
    ) throws -> Data {
        guard combinedCiphertext.count >= 28 else {
            throw CryptoEngineError.invalidEnvelopeFormat
        }
        do {
            let box = try AES.GCM.SealedBox(combined: combinedCiphertext)
            return try AES.GCM.open(box, using: key, authenticating: aad)
        } catch {
            SafeLogger.record(.crypto, eventCode: "gcm_auth_failed", isError: true)
            throw CryptoEngineError.authenticationFailed
        }
    }

    /// Encrypts any Codable metadata struct into an authenticated AES-256-GCM blob.
    public static func sealCodable<T: Encodable>(
        _ value: T,
        using key: SymmetricKey,
        aad: Data
    ) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(value)
        return try seal(plaintext: encoded, using: key, aad: aad)
    }

    /// Decrypts and decodes an authenticated AES-256-GCM blob into a Codable struct.
    public static func openCodable<T: Decodable>(
        _ type: T.Type,
        from ciphertext: Data,
        using key: SymmetricKey,
        aad: Data
    ) throws -> T {
        let decrypted = try open(combinedCiphertext: ciphertext, using: key, aad: aad)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(T.self, from: decrypted)
    }

    /// Encrypts an arbitrarily large file on disk into an SBX1 chunked authenticated stream without loading the whole file into RAM.
    /// Returns the SHA-256 digest of the complete written ciphertext file and total ciphertext byte size.
    public static func encryptFileStream(
        sourceURL: URL,
        destinationURL: URL,
        fileID: UUID,
        partitionID: String,
        key: SymmetricKey,
        chunkSize: Int = SBXStreamHeader.defaultChunkSize,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws -> (ciphertextSHA256: Data, ciphertextSize: Int64) {
        let attributes = try FileManager.default.attributesOfItem(atPath: sourceURL.path)
        let plainSize = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        let totalChunks: UInt64 = plainSize == 0
            ? 1
            : (plainSize + UInt64(chunkSize) - 1) / UInt64(chunkSize)

        let header = SBXStreamHeader(
            version: SBXStreamHeader.currentVersion,
            chunkPlainSize: chunkSize,
            totalPlaintextBytes: plainSize,
            totalChunks: totalChunks,
            fileID: fileID
        )

        FileManager.default.createFile(
            atPath: destinationURL.path,
            contents: nil,
            attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
        )

        let readHandle = try FileHandle(forReadingFrom: sourceURL)
        defer { try? readHandle.close() }
        let writeHandle = try FileHandle(forWritingTo: destinationURL)
        defer { try? writeHandle.close() }

        var sha256 = SHA256()
        let headerBytes = header.serialized()
        try writeHandle.write(contentsOf: headerBytes)
        sha256.update(data: headerBytes)

        var totalWritten = Int64(headerBytes.count)

        for chunkIndex in 0..<totalChunks {
            try autoreleasepool {
                let isFinal = (chunkIndex == totalChunks - 1)
                let plainChunk: Data
                if plainSize == 0 {
                    plainChunk = Data()
                } else {
                    plainChunk = try readHandle.read(upToCount: chunkSize) ?? Data()
                }

                let aad = chunkAAD(
                    fileID: fileID,
                    partitionID: partitionID,
                    chunkIndex: chunkIndex,
                    isFinal: isFinal
                )
                let sealed = try seal(plaintext: plainChunk, using: key, aad: aad)
                try writeHandle.write(contentsOf: sealed)
                sha256.update(data: sealed)
                totalWritten += Int64(sealed.count)

                if let progress {
                    progress(Double(chunkIndex + 1) / Double(totalChunks))
                }
            }
        }

        try writeHandle.synchronize()
        let digest = Data(sha256.finalize())
        return (digest, totalWritten)
    }

    /// Decrypts an SBX1 stream file to a destination URL after optional whole-file SHA-256 verification.
    public static func decryptFileStream(
        encryptedURL: URL,
        destinationURL: URL,
        expectedPartitionID: String,
        expectedSHA256: Data? = nil,
        key: SymmetricKey,
        progress: (@Sendable (Double) -> Void)? = nil
    ) throws {
        if let expectedSHA256 {
            let actualDigest = try computeFileSHA256(at: encryptedURL)
            guard constantTimeEqual(actualDigest, expectedSHA256) else {
                SafeLogger.record(.crypto, eventCode: "stream_sha256_mismatch", isError: true)
                throw CryptoEngineError.integrityCheckMismatch
            }
        }

        let readHandle = try FileHandle(forReadingFrom: encryptedURL)
        defer { try? readHandle.close() }

        guard let headerData = try readHandle.read(upToCount: SBXStreamHeader.headerByteCount) else {
            throw CryptoEngineError.corruptedStreamHeader
        }
        let header = try SBXStreamHeader.parse(from: headerData)

        FileManager.default.createFile(
            atPath: destinationURL.path,
            contents: nil,
            attributes: [.protectionKey: FileProtectionType.complete]
        )
        let writeHandle = try FileHandle(forWritingTo: destinationURL)
        defer { try? writeHandle.close() }

        var remainingPlainBytes = header.totalPlaintextBytes

        for chunkIndex in 0..<header.totalChunks {
            try autoreleasepool {
                let isFinal = (chunkIndex == header.totalChunks - 1)
                let expectedPlainLen: Int
                if header.totalPlaintextBytes == 0 {
                    expectedPlainLen = 0
                } else if isFinal {
                    expectedPlainLen = Int(remainingPlainBytes)
                } else {
                    expectedPlainLen = header.chunkPlainSize
                }

                let expectedEncryptedLen = SBXStreamHeader.nonceByteCount + expectedPlainLen + SBXStreamHeader.tagByteCount
                guard let encryptedChunk = try readHandle.read(upToCount: expectedEncryptedLen),
                      encryptedChunk.count == expectedEncryptedLen else {
                    throw CryptoEngineError.unexpectedChunkCount
                }

                let aad = chunkAAD(
                    fileID: header.fileID,
                    partitionID: expectedPartitionID,
                    chunkIndex: chunkIndex,
                    isFinal: isFinal
                )
                let plainChunk = try open(combinedCiphertext: encryptedChunk, using: key, aad: aad)
                if !plainChunk.isEmpty {
                    try writeHandle.write(contentsOf: plainChunk)
                }
                remainingPlainBytes -= UInt64(plainChunk.count)

                if let progress {
                    progress(Double(chunkIndex + 1) / Double(header.totalChunks))
                }
            }
        }

        // Verify there is no trailing unauthenticated garbage appended to the stream
        if let trailing = try readHandle.read(upToCount: 1), !trailing.isEmpty {
            throw CryptoEngineError.unexpectedChunkCount
        }

        try writeHandle.synchronize()
    }

    /// Reads and decrypts an arbitrary plaintext byte range from an SBX1 encrypted file in O(1) memory.
    /// Powers zero-temp-file encrypted video streaming via AVAssetResourceLoaderDelegate.
    public static func decryptPlaintextRange(
        encryptedURL: URL,
        partitionID: String,
        key: SymmetricKey,
        range: Range<UInt64>
    ) throws -> (data: Data, totalPlaintextLength: UInt64) {
        let handle = try FileHandle(forReadingFrom: encryptedURL)
        defer { try? handle.close() }

        guard let headerData = try handle.read(upToCount: SBXStreamHeader.headerByteCount) else {
            throw CryptoEngineError.corruptedStreamHeader
        }
        let header = try SBXStreamHeader.parse(from: headerData)

        if range.isEmpty || header.totalPlaintextBytes == 0 {
            return (Data(), header.totalPlaintextBytes)
        }
        let clampedUpper = min(range.upperBound, header.totalPlaintextBytes)
        guard range.lowerBound < clampedUpper else {
            return (Data(), header.totalPlaintextBytes)
        }

        let chunkPlain = UInt64(header.chunkPlainSize)
        let chunkOverhead = UInt64(SBXStreamHeader.nonceByteCount + SBXStreamHeader.tagByteCount)
        let encryptedFullChunkStride = chunkPlain + chunkOverhead

        let startChunk = range.lowerBound / chunkPlain
        let endChunk = (clampedUpper - 1) / chunkPlain

        var output = Data(capacity: Int(clampedUpper - range.lowerBound))

        for chunkIndex in startChunk...endChunk {
            let isFinal = (chunkIndex == header.totalChunks - 1)
            let chunkPlainLength: Int
            if isFinal {
                let consumedBeforeFinal = chunkIndex * chunkPlain
                chunkPlainLength = Int(header.totalPlaintextBytes - consumedBeforeFinal)
            } else {
                chunkPlainLength = header.chunkPlainSize
            }
            let encryptedChunkLength = SBXStreamHeader.nonceByteCount + chunkPlainLength + SBXStreamHeader.tagByteCount
            let fileOffset = UInt64(SBXStreamHeader.headerByteCount) + chunkIndex * encryptedFullChunkStride

            try handle.seek(toOffset: fileOffset)
            guard let encryptedChunk = try handle.read(upToCount: encryptedChunkLength),
                  encryptedChunk.count == encryptedChunkLength else {
                throw CryptoEngineError.invalidChunkBounds
            }

            let aad = chunkAAD(
                fileID: header.fileID,
                partitionID: partitionID,
                chunkIndex: chunkIndex,
                isFinal: isFinal
            )
            let decryptedChunk = try open(combinedCiphertext: encryptedChunk, using: key, aad: aad)

            let chunkGlobalStart = chunkIndex * chunkPlain
            let sliceStart = Int(max(range.lowerBound, chunkGlobalStart) - chunkGlobalStart)
            let sliceEnd = Int(min(clampedUpper, chunkGlobalStart + UInt64(decryptedChunk.count)) - chunkGlobalStart)
            if sliceStart < sliceEnd {
                output.append(decryptedChunk[sliceStart..<sliceEnd])
            }
        }

        return (output, header.totalPlaintextBytes)
    }

    /// Reads only the SBX1 header of an encrypted stream without decrypting chunks.
    public static func inspectStreamHeader(at encryptedURL: URL) throws -> SBXStreamHeader {
        let handle = try FileHandle(forReadingFrom: encryptedURL)
        defer { try? handle.close() }
        guard let headerData = try handle.read(upToCount: SBXStreamHeader.headerByteCount) else {
            throw CryptoEngineError.corruptedStreamHeader
        }
        return try SBXStreamHeader.parse(from: headerData)
    }

    /// Computes streaming SHA-256 digest of a file on disk in 1 MB buffers.
    public static func computeFileSHA256(at url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return Data(hasher.finalize())
    }

    private static func chunkAAD(
        fileID: UUID,
        partitionID: String,
        chunkIndex: UInt64,
        isFinal: Bool
    ) -> Data {
        var aad = Data("SBX1-CHUNK".utf8)
        withUnsafeBytes(of: fileID.uuid) { aad.append(contentsOf: $0) }
        aad.append(Data(partitionID.utf8))
        aad.appendLittleEndian(chunkIndex)
        aad.append(isFinal ? 0x01 : 0x00)
        return aad
    }
}

extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }

    func readLittleEndian<T: FixedWidthInteger>(at offset: Int) -> T {
        var value: T = 0
        _ = Swift.withUnsafeMutableBytes(of: &value) { dest in
            subdata(in: offset..<(offset + MemoryLayout<T>.size)).copyBytes(to: dest)
        }
        return T(littleEndian: value)
    }
}
