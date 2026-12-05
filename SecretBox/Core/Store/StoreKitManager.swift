import Foundation
import StoreKit
import Observation

/// Free vs Premium quota rules. Core encryption, PIN, Face ID, and encrypted backup are ALWAYS free.
public struct VaultQuotaPolicy: Sendable {
    public static let freePhotoLimit = 50
    public static let freeVideoLimit = 5
    public static let freeCustomFolderLimit = 2
    public static let freeDocumentLimit = 10
    public static let freeSecureNoteLimit = 25

    public static func canAddPhoto(currentCount: Int, isPremium: Bool) -> Bool {
        isPremium || currentCount < freePhotoLimit
    }

    public static func canAddVideo(currentCount: Int, isPremium: Bool) -> Bool {
        isPremium || currentCount < freeVideoLimit
    }

    public static func canAddCustomFolder(currentCount: Int, isPremium: Bool) -> Bool {
        isPremium || currentCount < freeCustomFolderLimit
    }

    public static func canAddDocument(currentCount: Int, isPremium: Bool) -> Bool {
        isPremium || currentCount < freeDocumentLimit
    }

    public static func canAddSecureNote(currentCount: Int, isPremium: Bool) -> Bool {
        isPremium || currentCount < freeSecureNoteLimit
    }
}

public enum PurchaseOutcome: Sendable, Equatable {
    case unlocked
    case pendingApproval
    case cancelled
}

public enum StoreError: LocalizedError, Equatable {
    case productNotAvailable
    case failedVerification
    case storeCommunicationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .productNotAvailable:
            return String(localized: "store.error.unavailable", defaultValue: "Product information could not be loaded from the App Store. Please check your connection and try again.")
        case .failedVerification:
            return String(localized: "store.error.verification", defaultValue: "App Store cryptographic signature verification failed.")
        case .storeCommunicationFailed(let msg):
            return msg
        }
    }
}

/// Abstraction over StoreKit 2 so unit tests can deterministically verify purchase, restore, offline cache, and refund revocation.
public protocol StoreKitBackendProtocol: Sendable {
    func fetchLifetimeProductInfo() async throws -> (id: String, displayName: String, displayPrice: String)?
    func purchaseLifetime() async throws -> PurchaseOutcome
    func syncAndCheckActiveEntitlement() async throws -> Bool
    func checkCurrentCachedEntitlement() async -> Bool
}

public struct LiveStoreKitBackend: StoreKitBackendProtocol {
    public static let lifetimeProductID = "com.ardacode.secretbox.lifetime"

    public init() {}

    public func fetchLifetimeProductInfo() async throws -> (id: String, displayName: String, displayPrice: String)? {
        let products = try await Product.products(for: [Self.lifetimeProductID])
        guard let product = products.first else { return nil }
        return (product.id, product.displayName, product.displayPrice)
    }

    public func purchaseLifetime() async throws -> PurchaseOutcome {
        let products = try await Product.products(for: [Self.lifetimeProductID])
        guard let product = products.first else {
            throw StoreError.productNotAvailable
        }
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            let transaction = try Self.verify(verification)
            guard transaction.revocationDate == nil else {
                await transaction.finish()
                throw StoreError.failedVerification
            }
            await transaction.finish()
            return .unlocked
        case .pending:
            return .pendingApproval
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    public func syncAndCheckActiveEntitlement() async throws -> Bool {
        try await AppStore.sync()
        return await checkCurrentCachedEntitlement()
    }

    public func checkCurrentCachedEntitlement() async -> Bool {
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.lifetimeProductID,
               transaction.revocationDate == nil {
                return true
            }
        }
        return false
    }

    private static func verify<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            SafeLogger.record(.store, eventCode: "jws_verification_failed", isError: true)
            throw StoreError.failedVerification
        case .verified(let safe):
            return safe
        }
    }
}

@Observable
@MainActor
public final class StoreKitManager {
    public static let lifetimeProductID = LiveStoreKitBackend.lifetimeProductID
    private static let cachedEntitlementAccount = "sbx.store.lifetime.entitlement.v1"

    public private(set) var isPremiumUnlocked: Bool = false
    public private(set) var localizedDisplayPrice: String?
    public private(set) var localizedProductTitle: String?
    public private(set) var isLoadingProducts: Bool = false
    public private(set) var isProcessingTransaction: Bool = false
    public private(set) var hasPendingPurchase: Bool = false
    public var lastErrorMessage: String?

    private let backend: StoreKitBackendProtocol
    private let keychain: KeychainStoreProtocol
    private var updatesListenerTask: Task<Void, Never>?

    public init(
        backend: StoreKitBackendProtocol = LiveStoreKitBackend(),
        keychain: KeychainStoreProtocol = SystemKeychainService.shared,
        enableLiveTransactionListener: Bool = true
    ) {
        self.backend = backend
        self.keychain = keychain
        // Restore verified offline entitlement snapshot from Keychain immediately on cold launch
        if let data = try? keychain.load(account: Self.cachedEntitlementAccount, authenticationContext: nil),
           data.first == 1 {
            self.isPremiumUnlocked = true
        }
        if enableLiveTransactionListener {
            startTransactionUpdatesListener()
        }
    }

    public func stopListening() {
        updatesListenerTask?.cancel()
        updatesListenerTask = nil
    }

    /// Loads App Store localized product metadata (never hardcoding price in code) and refreshes verified entitlements.
    public func refreshStoreState() async {
        isLoadingProducts = true
        defer { isLoadingProducts = false }

        // 1. Check StoreKit 2's signed local entitlement cache (works offline too; handles refunds/revocations)
        let entitled = await backend.checkCurrentCachedEntitlement()
        applyEntitlementState(entitled)

        // 2. Fetch live localized price from App Store if online
        do {
            if let info = try await backend.fetchLifetimeProductInfo() {
                localizedProductTitle = info.displayName
                localizedDisplayPrice = info.displayPrice
                lastErrorMessage = nil
            }
        } catch {
            // Keep silent during offline startup; user can still use full offline vault & cached entitlement
            SafeLogger.record(.store, eventCode: "product_fetch_offline_or_failed")
        }
    }

    public func purchaseLifetimePremium() async -> PurchaseOutcome {
        isProcessingTransaction = true
        lastErrorMessage = nil
        defer { isProcessingTransaction = false }

        do {
            let outcome = try await backend.purchaseLifetime()
            switch outcome {
            case .unlocked:
                hasPendingPurchase = false
                applyEntitlementState(true)
                SafeLogger.record(.store, eventCode: "lifetime_purchase_verified")
            case .pendingApproval:
                hasPendingPurchase = true
                SafeLogger.record(.store, eventCode: "lifetime_purchase_pending")
            case .cancelled:
                SafeLogger.record(.store, eventCode: "lifetime_purchase_cancelled")
            }
            return outcome
        } catch {
            lastErrorMessage = error.localizedDescription
            SafeLogger.record(.store, eventCode: "lifetime_purchase_error", isError: true)
            return .cancelled
        }
    }

    @discardableResult
    public func restorePurchases() async -> Bool {
        isProcessingTransaction = true
        lastErrorMessage = nil
        defer { isProcessingTransaction = false }

        do {
            let hasActive = try await backend.syncAndCheckActiveEntitlement()
            applyEntitlementState(hasActive)
            SafeLogger.record(.store, eventCode: hasActive ? "restore_succeeded_entitled" : "restore_succeeded_empty")
            return hasActive
        } catch {
            lastErrorMessage = error.localizedDescription
            SafeLogger.record(.store, eventCode: "restore_failed", isError: true)
            return false
        }
    }

    private func applyEntitlementState(_ entitled: Bool) {
        isPremiumUnlocked = entitled
        let byte: UInt8 = entitled ? 1 : 0
        try? keychain.save(Data([byte]), account: Self.cachedEntitlementAccount, requireBiometrics: false)
    }

    private func startTransactionUpdatesListener() {
        updatesListenerTask = Task(priority: .background) { [weak self] in
            for await verificationResult in Transaction.updates {
                guard !Task.isCancelled else { return }
                switch verificationResult {
                case .verified(let transaction) where transaction.productID == Self.lifetimeProductID:
                    let isRevoked = (transaction.revocationDate != nil)
                    await transaction.finish()
                    await MainActor.run { [weak self] in
                        guard let self else { return }
                        self.hasPendingPurchase = false
                        self.applyEntitlementState(!isRevoked)
                        SafeLogger.record(
                            .store,
                            eventCode: isRevoked ? "entitlement_revoked_refund" : "entitlement_updated_active"
                        )
                    }
                case .verified(let transaction):
                    await transaction.finish()
                case .unverified:
                    SafeLogger.record(.store, eventCode: "unverified_update_ignored", isError: true)
                }
            }
        }
    }
}
