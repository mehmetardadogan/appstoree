import Foundation
import AVFoundation
import UniformTypeIdentifiers
import CryptoKit

/// Streams SBX1 encrypted video files directly into `AVPlayer` via `AVAssetResourceLoaderDelegate`
/// by decrypting only the requested 4 MB chunk range in RAM — leaving ZERO decrypted temporary video files on disk.
public final class SecureVideoStreamAssetLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    private static let customScheme = "sbxstream"

    private let encryptedFileURL: URL
    private let partitionID: String
    private let fileKey: SymmetricKey
    private let contentTypeIdentifier: String
    private let loaderQueue = DispatchQueue(label: "com.ardacode.secretbox.videostream", qos: .userInitiated)
    private var cachedPlaintextLength: UInt64?

    public init(
        encryptedFileURL: URL,
        partitionID: String,
        fileKey: SymmetricKey,
        utTypeIdentifier: String,
        fileExtension: String
    ) {
        self.encryptedFileURL = encryptedFileURL
        self.partitionID = partitionID
        self.fileKey = fileKey

        if let utType = UTType(utTypeIdentifier), utType != .data {
            self.contentTypeIdentifier = utType.identifier
        } else if let extType = UTType(filenameExtension: fileExtension) {
            self.contentTypeIdentifier = extType.identifier
        } else {
            self.contentTypeIdentifier = UTType.mpeg4Movie.identifier
        }
        super.init()
    }

    /// Creates an `AVPlayerItem` bound to this in-memory chunked decryption loader.
    public func makePlayerItem(fileExtension: String) -> AVPlayerItem {
        let extSuffix = fileExtension.isEmpty ? "mp4" : fileExtension
        let url = URL(string: "\(Self.customScheme)://vault.local/\(UUID().uuidString).\(extSuffix)")!
        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(self, queue: loaderQueue)
        return AVPlayerItem(asset: asset)
    }

    public func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        do {
            let totalLength: UInt64
            if let cached = cachedPlaintextLength {
                totalLength = cached
            } else {
                let header = try CryptoEngine.inspectStreamHeader(at: encryptedFileURL)
                cachedPlaintextLength = header.totalPlaintextBytes
                totalLength = header.totalPlaintextBytes
            }

            if let infoRequest = loadingRequest.contentInformationRequest {
                infoRequest.contentType = contentTypeIdentifier
                infoRequest.contentLength = Int64(totalLength)
                infoRequest.isByteRangeAccessSupported = true
            }

            if let dataRequest = loadingRequest.dataRequest {
                let startOffset: UInt64
                if dataRequest.currentOffset > 0 {
                    startOffset = UInt64(dataRequest.currentOffset)
                } else {
                    startOffset = UInt64(max(0, dataRequest.requestedOffset))
                }

                let requestedLength: UInt64
                let maxBurst: UInt64 = 4 * 1024 * 1024
                if dataRequest.requestsAllDataToEndOfResource {
                    requestedLength = totalLength > startOffset ? (totalLength - startOffset) : 0
                } else {
                    // Cap single read burst to 8 MB so AVPlayer loops cleanly without spiking RAM
                    requestedLength = min(UInt64(max(0, dataRequest.requestedLength)), maxBurst)
                }

                let remainingLength = totalLength > startOffset ? totalLength - startOffset : 0
                let requestEnd = startOffset + min(remainingLength, requestedLength)
                let endOffset = startOffset + min(remainingLength, min(requestedLength, maxBurst))
                if startOffset < endOffset {
                    let decrypted = try CryptoEngine.decryptPlaintextRange(
                        encryptedURL: encryptedFileURL,
                        partitionID: partitionID,
                        key: fileKey,
                        range: startOffset..<endOffset
                    )
                    dataRequest.respond(with: decrypted.data)

                    if endOffset < requestEnd {
                        // Continue streaming remaining chunks in bounded bursts
                        var cursor = endOffset
                        let stepSize: UInt64 = 4 * 1024 * 1024
                        while cursor < requestEnd && !loadingRequest.isCancelled {
                            let nextEnd = cursor + min(requestEnd - cursor, stepSize)
                            let slice = try CryptoEngine.decryptPlaintextRange(
                                encryptedURL: encryptedFileURL,
                                partitionID: partitionID,
                                key: fileKey,
                                range: cursor..<nextEnd
                            )
                            dataRequest.respond(with: slice.data)
                            cursor = nextEnd
                        }
                    }
                }
            }

            loadingRequest.finishLoading()
            return true
        } catch {
            SafeLogger.record(.crypto, eventCode: "video_stream_chunk_error", isError: true)
            loadingRequest.finishLoading(with: error)
            return true
        }
    }
}
