import SwiftUI

public struct PremiumPaywallView: View {
    public let storeManager: StoreKitManager
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter

    @Environment(\.dismiss) private var dismiss

    public var body: some View {
        NavigationStack {
            ZStack {
                AnimatedAuroraBackground(themeManager: themeManager)

                ScrollView {
                    VStack(spacing: 22) {
                        heroSection
                        comparisonTable
                        coreSecurityFreeNote
                        purchaseControlBox
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.text(.close)) { dismiss() }
                }
            }
            .task {
                await storeManager.refreshStoreState()
            }
        }
    }

    private var heroSection: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [themeManager.activeTheme.primaryAccent.opacity(0.42), .clear],
                            center: .center,
                            startRadius: 8,
                            endRadius: 68
                        )
                    )
                    .frame(width: 128, height: 128)

                Image(systemName: "crown.fill")
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.yellow, Color.orange],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }

            Text(l10n.text(.paywallLifetimeBadge))
                .font(.caption2.weight(.heavy))
                .tracking(2.0)
                .foregroundStyle(Color.yellow)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.yellow.opacity(0.15), in: Capsule())

            Text(l10n.text(.paywallHeadline))
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)

            Text(l10n.text(.paywallSubheadline))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var comparisonTable: some View {
        VStack(spacing: 0) {
            HStack {
                Text("")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(l10n.text(.paywallFreeColumn))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 72)
                Text(l10n.text(.paywallProColumn))
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(themeManager.activeTheme.primaryAccent)
                    .frame(width: 82)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.25)

            comparisonRow(
                title: l10n.text(.paywallFeaturePhotos),
                freeValue: "50",
                proValue: l10n.isTurkish ? "Sınırsız" : "Unlimited"
            )
            comparisonRow(
                title: l10n.text(.paywallFeatureVideos),
                freeValue: "5",
                proValue: l10n.isTurkish ? "Sınırsız" : "Unlimited"
            )
            comparisonRow(
                title: l10n.text(.paywallFeatureDocsFoldersNotes),
                freeValue: l10n.isTurkish ? "Temel" : "Basic",
                proValue: l10n.isTurkish ? "Sınırsız" : "Unlimited"
            )
            comparisonRow(
                title: l10n.text(.paywallFeatureDecoy),
                freeValue: "—",
                proValue: "✓"
            )
            comparisonRow(
                title: l10n.text(.paywallFeatureCalculator),
                freeValue: "—",
                proValue: "✓"
            )
            comparisonRow(
                title: l10n.text(.paywallFeatureThemes),
                freeValue: "—",
                proValue: "✓"
            )
        }
        .secretBoxGlassCard(cornerRadius: 22, accent: themeManager.activeTheme.primaryAccent, prominence: 1.2)
    }

    private func comparisonRow(title: String, freeValue: String, proValue: String) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(title)
                    .font(.caption.weight(.medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(freeValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(width: 72)
                Text(proValue)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.green)
                    .frame(width: 82)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)

            Divider().opacity(0.15)
        }
    }

    private var coreSecurityFreeNote: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(Color.green)
            Text(l10n.text(.paywallFeatureEncryptionFree))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .secretBoxGlassCard(cornerRadius: 16, accent: .green, prominence: 0.7)
    }

    private var purchaseControlBox: some View {
        VStack(spacing: 14) {
            // Never hardcode price: always render StoreKit 2 localizedDisplayPrice
            if let livePrice = storeManager.localizedDisplayPrice {
                VStack(spacing: 4) {
                    Text(livePrice)
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                    Text(l10n.text(.paywallOneTimePurchase))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if storeManager.isLoadingProducts {
                ProgressView()
            } else {
                Text(l10n.text(.paywallPriceUnavailableOffline))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if storeManager.hasPendingPurchase {
                Text(l10n.text(.paywallPendingNotice))
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
            }

            if storeManager.isPremiumUnlocked {
                Label(l10n.text(.dashPremiumActive), systemImage: "checkmark.seal.fill")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.green)
                    .padding(.vertical, 10)
            } else {
                Button {
                    Task {
                        let outcome = await storeManager.purchaseLifetimePremium()
                        switch outcome {
                        case .unlocked:
                            toastCenter.show(l10n.text(.dashPremiumActive), kind: .success, hapticsEnabled: themeManager.hapticsEnabled)
                            dismiss()
                        case .pendingApproval:
                            toastCenter.show(l10n.text(.paywallPendingNotice), kind: .warning, hapticsEnabled: themeManager.hapticsEnabled)
                        case .cancelled:
                            if let err = storeManager.lastErrorMessage {
                                toastCenter.show(err, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if storeManager.isProcessingTransaction {
                            ProgressView().tint(.white)
                        }
                        Text(l10n.text(.paywallBuyCTA))
                            .font(.headline.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        LinearGradient(
                            colors: [
                                themeManager.activeTheme.primaryAccent,
                                themeManager.activeTheme.secondaryGlow
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .shadow(color: themeManager.activeTheme.primaryAccent.opacity(0.45), radius: 14, x: 0, y: 6)
                }
                .disabled(storeManager.isProcessingTransaction || storeManager.localizedDisplayPrice == nil)
                .buttonStyle(.plain)
            }

            Button {
                Task {
                    let restored = await storeManager.restorePurchases()
                    if restored {
                        toastCenter.show(l10n.text(.dashPremiumActive), kind: .success, hapticsEnabled: themeManager.hapticsEnabled)
                        dismiss()
                    } else {
                        toastCenter.show(
                            storeManager.lastErrorMessage ?? (l10n.isTurkish ? "Aktif satın alım bulunamadı." : "No previous purchase found."),
                            kind: .warning,
                            hapticsEnabled: themeManager.hapticsEnabled
                        )
                    }
                }
            } label: {
                Text(l10n.text(.paywallRestoreCTA))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(themeManager.activeTheme.primaryAccent)
            }
            .disabled(storeManager.isProcessingTransaction)
            .buttonStyle(.plain)
        }
        .padding(18)
        .secretBoxGlassCard(cornerRadius: 22, accent: themeManager.activeTheme.primaryAccent)
    }
}
