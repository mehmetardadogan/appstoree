import SwiftUI

/// Five-step animated Onboarding & Vault Creation flow matching exact SecretBox product specifications.
public struct OnboardingFlowView: View {
    public let authManager: AuthenticationManager
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter
    public let onCompleted: () -> Void

    @State private var currentPage: Int = 0
    @State private var pin: String = ""
    @State private var confirmPIN: String = ""
    @State private var enableFaceID: Bool = true
    @State private var acknowledgedDataPolicy: Bool = false
    @State private var isSubmitting: Bool = false
    @FocusState private var focusedField: PINFieldFocus?

    private enum PINFieldFocus {
        case create
        case confirm
    }

    public init(
        authManager: AuthenticationManager,
        themeManager: ThemeManager,
        l10n: LocalizationManager,
        toastCenter: ToastBannerCenter,
        onCompleted: @escaping () -> Void
    ) {
        self.authManager = authManager
        self.themeManager = themeManager
        self.l10n = l10n
        self.toastCenter = toastCenter
        self.onCompleted = onCompleted
    }

    public var body: some View {
        ZStack {
            AnimatedAuroraBackground(themeManager: themeManager)

            VStack(spacing: 0) {
                // Top Progress & Language Quick Switcher
                HStack {
                    HStack(spacing: 6) {
                        ForEach(0..<5, id: \.self) { idx in
                            Capsule()
                                .fill(
                                    idx <= currentPage
                                        ? themeManager.activeTheme.primaryAccent
                                        : Color.secondary.opacity(0.28)
                                )
                                .frame(width: idx == currentPage ? 28 : 10, height: 6)
                                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: currentPage)
                        }
                    }

                    Spacer()

                    Menu {
                        ForEach(AppLanguageOption.allCases) { option in
                            Button {
                                l10n.selectedOption = option
                            } label: {
                                Label(
                                    option.displayName,
                                    systemImage: l10n.selectedOption == option ? "checkmark" : "globe"
                                )
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "globe")
                            Text(l10n.effectiveLanguageCode.uppercased())
                                .font(.caption.weight(.bold))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .secretBoxGlassCard(cornerRadius: 16, accent: themeManager.activeTheme.primaryAccent)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)

                TabView(selection: $currentPage) {
                    storySlide(
                        index: 0,
                        symbol: "lock.shield.fill",
                        secondarySymbol: "sparkles",
                        title: l10n.text(.onboardTitle1),
                        subtitle: l10n.text(.onboardSub1)
                    )
                    .tag(0)

                    storySlide(
                        index: 1,
                        symbol: "photo.stack.fill",
                        secondarySymbol: "doc.richtext.fill",
                        title: l10n.text(.onboardTitle2),
                        subtitle: l10n.text(.onboardSub2)
                    )
                    .tag(1)

                    storySlide(
                        index: 2,
                        symbol: "faceid",
                        secondarySymbol: "key.radiowaves.forward.fill",
                        title: l10n.text(.onboardTitle3),
                        subtitle: l10n.text(.onboardSub3)
                    )
                    .tag(2)

                    storySlide(
                        index: 3,
                        symbol: "iphone.gen3",
                        secondarySymbol: "icloud.slash.fill",
                        title: l10n.text(.onboardTitle4),
                        subtitle: l10n.text(.onboardSub4)
                    )
                    .tag(3)

                    vaultSetupSlide
                        .tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                if currentPage < 4 {
                    HStack(spacing: 14) {
                        if currentPage > 0 {
                            Button {
                                HapticsManager.lightTap(enabled: themeManager.hapticsEnabled)
                                withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                                    currentPage -= 1
                                }
                            } label: {
                                Text(l10n.text(.onboardBack))
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 16)
                                    .secretBoxGlassCard(cornerRadius: 18, accent: themeManager.activeTheme.primaryAccent)
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            HapticsManager.mediumImpact(enabled: themeManager.hapticsEnabled)
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                                currentPage += 1
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Text(l10n.text(.onboardNext))
                                    .font(.headline.weight(.semibold))
                                Image(systemName: "arrow.right")
                                    .font(.subheadline.weight(.bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                themeManager.activeTheme.primaryAccent,
                                                themeManager.activeTheme.secondaryGlow
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                            )
                            .shadow(color: themeManager.activeTheme.primaryAccent.opacity(0.45), radius: 14, x: 0, y: 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("onboarding_next_button")
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 28)
                }
            }
        }
    }

    private func storySlide(
        index: Int,
        symbol: String,
        secondarySymbol: String,
        title: String,
        subtitle: String
    ) -> some View {
        VStack(spacing: 30) {
            Spacer()

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                themeManager.activeTheme.primaryAccent.opacity(0.32),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 12,
                            endRadius: 125
                        )
                    )
                    .frame(width: 240, height: 240)

                ZStack {
                    Image(systemName: symbol)
                        .font(.system(size: 68, weight: .semibold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [
                                    .white,
                                    themeManager.activeTheme.metallicSilver,
                                    themeManager.activeTheme.primaryAccent
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .symbolEffect(.pulse, options: .repeating)
                }
                .frame(width: 152, height: 152)
                .secretBoxGlassCard(cornerRadius: 42, accent: themeManager.activeTheme.primaryAccent, prominence: 1.3)
            }

            VStack(spacing: 14) {
                Text(title)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)

                Text(subtitle)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, 28)
            }

            Spacer()
        }
    }

    private var vaultSetupSlide: some View {
        ScrollView {
            VStack(spacing: 20) {
                VStack(spacing: 8) {
                    Image(systemName: "key.viewfinder")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(themeManager.activeTheme.primaryAccent)
                        .padding(.top, 8)

                    Text(l10n.text(.onboardTitle5))
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)

                    Text(l10n.text(.onboardSub5))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20)

                // PIN Setup Card
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.text(.onboardEnterPIN))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)

                        SecureField("••••••", text: $pin)
                            .keyboardType(.numberPad)
                            .textContentType(.newPassword)
                            .focused($focusedField, equals: .create)
                            .onChange(of: pin) { _, newValue in
                                pin = String(newValue.filter(\.isNumber).prefix(8))
                            }
                            .font(.title3.monospacedDigit().weight(.semibold))
                            .padding(13)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityIdentifier("onboarding_pin_field")
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.text(.onboardConfirmPIN))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)

                        SecureField("••••••", text: $confirmPIN)
                            .keyboardType(.numberPad)
                            .textContentType(.newPassword)
                            .focused($focusedField, equals: .confirm)
                            .onChange(of: confirmPIN) { _, newValue in
                                confirmPIN = String(newValue.filter(\.isNumber).prefix(8))
                            }
                            .font(.title3.monospacedDigit().weight(.semibold))
                            .padding(13)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityIdentifier("onboarding_confirm_pin_field")
                    }

                    if authManager.supportedBiometricType() != .none {
                        Toggle(isOn: $enableFaceID) {
                            Label(l10n.text(.onboardEnableFaceID), systemImage: "faceid")
                                .font(.subheadline.weight(.medium))
                        }
                        .tint(themeManager.activeTheme.primaryAccent)
                        .padding(.top, 4)
                    }
                }
                .padding(18)
                .secretBoxGlassCard(cornerRadius: 22, accent: themeManager.activeTheme.primaryAccent)
                .padding(.horizontal, 22)

                // Explicit Data Loss & Backup Disclosure Card
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.shield.fill")
                            .foregroundStyle(Color.orange)
                        Text(l10n.text(.onboardBackupAckTitle))
                            .font(.subheadline.weight(.bold))
                    }

                    Text(l10n.text(.onboardBackupAckBody))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Toggle(isOn: $acknowledgedDataPolicy) {
                        Text(l10n.text(.onboardAckToggle))
                            .font(.caption.weight(.semibold))
                    }
                    .tint(themeManager.activeTheme.primaryAccent)
                    .accessibilityIdentifier("onboarding_ack_toggle")
                }
                .padding(16)
                .secretBoxGlassCard(cornerRadius: 20, accent: .orange, prominence: 0.8)
                .padding(.horizontal, 22)

                Button {
                    focusedField = nil
                    Task { await submitVaultCreation() }
                } label: {
                    HStack(spacing: 10) {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "lock.shield.fill")
                        }
                        Text(l10n.text(.onboardCreateVaultCTA))
                            .font(.headline.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(
                                canSubmit
                                    ? LinearGradient(
                                        colors: [
                                            themeManager.activeTheme.primaryAccent,
                                            themeManager.activeTheme.secondaryGlow
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                    : LinearGradient(
                                        colors: [Color.gray.opacity(0.45), Color.gray.opacity(0.35)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                            )
                    )
                }
                .disabled(!canSubmit || isSubmitting)
                .buttonStyle(.plain)
                .padding(.horizontal, 22)
                .padding(.bottom, 30)
                .accessibilityIdentifier("onboarding_create_vault_cta")
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var canSubmit: Bool {
        AuthenticationManager.isValidPIN(pin) && pin == confirmPIN && acknowledgedDataPolicy
    }

    @MainActor
    private func submitVaultCreation() async {
        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await authManager.configurePrimaryVault(
                pin: pin,
                confirmPIN: confirmPIN,
                enableFaceID: enableFaceID
            )
            pin = ""
            confirmPIN = ""
            HapticsManager.notify(.success, enabled: themeManager.hapticsEnabled)
            onCompleted()
        } catch {
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
        }
    }
}
