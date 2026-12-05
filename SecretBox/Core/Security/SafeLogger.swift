import Foundation
import OSLog

/// Redacted diagnostic logger that enforces zero leakage of filenames, PINs, keys, note contents, or file paths.
public enum SafeLogger {
    public enum Category: String, Sendable {
        case security = "Security"
        case crypto = "Crypto"
        case storage = "Storage"
        case backup = "Backup"
        case store = "StoreKit"
        case lifecycle = "Lifecycle"
    }

    public struct SanitizedEntry: Sendable, Equatable {
        public let timestamp: Date
        public let category: Category
        public let eventCode: String
        public let isError: Bool
    }

    private static let subsystem = "com.ardacode.secretbox"
    private static let lock = NSLock()
    private nonisolated(unsafe) static var auditRingBuffer: [SanitizedEntry] = []
    private static let maxRingEntries = 100

    /// Logs only static, pre-approved event codes without user strings, paths, or cryptographic material.
    public static func record(_ category: Category, eventCode: StaticString, isError: Bool = false) {
        let codeString = String(describing: eventCode)
        let logger = Logger(subsystem: subsystem, category: category.rawValue)
        if isError {
            logger.error("event=\(codeString, privacy: .public)")
        } else {
            logger.info("event=\(codeString, privacy: .public)")
        }

        lock.lock()
        defer { lock.unlock() }
        auditRingBuffer.append(
            SanitizedEntry(
                timestamp: Date(),
                category: category,
                eventCode: codeString,
                isError: isError
            )
        )
        if auditRingBuffer.count > maxRingEntries {
            auditRingBuffer.removeFirst(auditRingBuffer.count - maxRingEntries)
        }
    }

    /// Used by automated security tests to verify that no sensitive user material enters diagnostic buffers.
    public static func recentAuditEntries() -> [SanitizedEntry] {
        lock.lock()
        defer { lock.unlock() }
        return auditRingBuffer
    }

    public static func clearAuditEntriesForTesting() {
        lock.lock()
        defer { lock.unlock() }
        auditRingBuffer.removeAll()
    }
}
