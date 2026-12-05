import SwiftUI

/// High-security metallic PIN & Face ID authentication screen with live progressive cooldown enforcement.
public struct VaultLockView: View {
    public let authManager: AuthenticationManager
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter
    public let showCalculatorReturnButton: Bool
    public let onReturnToCalculator: () -> Void
    public let onUnlocked: (UnlockedVaultSession) -> Void

    @State private var enteredPIN: String = ""
    @State private var shakeTrigger: CGFloat = 0
    @State private var remainingCooldownSeconds: Int = 0
    @State private var hasAutoPromptedBiometrics: Bool = false

    private let keypadRows: [[String]] = [
        ["1", "2", "3"],
        ["4", "5", "6"],
        ["7", "8", "9"]
    ]

    public init(
        authManager: AuthenticationManager,
        themeManager: ThemeManager,
        l10n: LocalizationManager,
        toastCenter: ToastBannerCenter,
        showCalculatorReturnButton: Bool = false,
        onReturnToCalculator: @escaping () -> Void = {},
        onUnlocked: @escaping (UnlockedVaultSession) -> Void
    ) {
        self.authManager = authManager
        self.themeManager = themeManager
        self.l10n = l10n
        self.toastCenter = toastCenter
        self.showCalculatorReturnButton = showCalculatorReturnButton
        self.onReturnToCalculator = onReturnToCalculator
        self.onUnlocked = onUnlocked
    }

    public var body: some View {
        ZStack {
            AnimatedAuroraBackground(themeManager: themeManager)

            VStack(spacing: 22) {
                HStack {
                    if showCalculatorReturnButton {
                        Button {
                            enteredPIN = ""
                            onReturnToCalculator()
                        } label: {
                            Label(l10n.text(.calcTitle), systemImage: "plus.forwardslash.minus")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .secretBoxGlassCard(cornerRadius: 16, accent: themeManager.activeTheme.primaryAccent)
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)

                Spacer(minLength: 4)

                // Metallic Vault Lock Header
                VStack(spacing: 12) {
                    ZStack {
                        VaultDoorCanvasView(
                            accent: themeManager.activeTheme.primaryAccent,
                            dialDegrees: Double(enteredPIN.count * 25),
                            boltRetraction: 0.0
                        )
                        .frame(width: 96, height: 96)

                        Image(systemName: remainingCooldownSeconds > 0 ? "timer" : "lock.fill")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.white)
                    }

                    Text(l10n.text(.lockVaultSecured))
                        .font(.caption.weight(.heavy))
                        .tracking(2.4)
                        .foregroundStyle(themeManager.activeTheme.primaryAccent)

                    if remainingCooldownSeconds > 0 {
                        VStack(spacing: 4) {
                            Text(l10n.text(.lockCooldownTitle))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.orange)
                            Text(formattedCooldown(remainingCooldownSeconds))
                                .font(.title3.monospacedDigit().weight(.bold))
                                .foregroundStyle(.primary)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .secretBoxGlassCard(cornerRadius: 16, accent: .orange)
                    } else {
                        Text(l10n.text(.lockEnterPINPrompt))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                // PIN Indicator Dots + Submit Pill (supports variable 6..8 digit PINs cleanly)
                HStack(spacing: 12) {
                    ForEach(0..<max(6, enteredPIN.count), id: \.self) { idx in
                        let filled = idx < enteredPIN.count
                        Circle()
                            .fill(
                                filled
                                    ? themeManager.activeTheme.primaryAccent
                                    : Color.primary.opacity(0.16)
                            )
                            .frame(width: 14, height: 14)
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(filled ? 0.6 : 0.2), lineWidth: 1)
                            )
                            .scaleEffect(filled ? 1.12 : 1.0)
                            .animation(.spring(response: 0.24, dampingFraction: 0.7), value: enteredPIN.count)
                    }
                }
                .modifier(ShakeGeometryEffect(animatableData: shakeTrigger))
                .padding(.vertical, 8)

                // Metallic Tactile Keypad
                VStack(spacing: 14) {
                    ForEach(keypadRows, id: \.self) { row in
                        HStack(spacing: 20) {
                            ForEach(row, id: \.self) { digit in
                                keypadDigitButton(digit)
                            }
                        }
                    }

                    HStack(spacing: 20) {
                        // Left Action: Face ID or Clear
                        if authManager.isFaceIDEnabled && authManager.supportedBiometricType() != .none {
                            Button {
                                Task { await triggerBiometricUnlock() }
                            } label: {
                                Image(systemName: "faceid")
                                    .font(.title2.weight(.semibold))
                                    .foregroundStyle(themeManager.activeTheme.primaryAccent)
                                    .frame(width: 76, height: 76)
                                    .secretBoxGlassCard(cornerRadius: 38, accent: themeManager.activeTheme.primaryAccent)
                            }
                            .buttonStyle(.plain)
                            .disabled(remainingCooldownSeconds > 0)
                            .accessibilityLabel(l10n.text(.lockUnlockWithFaceID))
                        } else {
                            Color.clear
                                .frame(width: 76, height: 76)
                        }

                        keypadDigitButton("0")

                        // Right Action: Unlock Confirm (when >= 6 digits) or Backspace
                        Button {
                            if enteredPIN.count >= 6 {
                                attemptPINUnlock()
                            } else if !enteredPIN.isEmpty {
                                HapticsManager.lightTap(enabled: themeManager.hapticsEnabled)
                                enteredPIN.removeLast()
                            }
                        } label: {
                            Image(systemName: enteredPIN.count >= 6 ? "arrow.right.circle.fill" : "delete.left.fill")
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(
                                    enteredPIN.count >= 6
                                        ? themeManager.activeTheme.primaryAccent
                                        : .secondary
                                )
                                .frame(width: 76, height: 76)
                                .secretBoxGlassCard(
                                    cornerRadius: 38,
                                    accent: themeManager.activeTheme.primaryAccent,
                                    prominence: enteredPIN.count >= 6 ? 1.4 : 0.7
                                )
                        }
                        .buttonStyle(.plain)
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                                enteredPIN = ""
                            }
                        )
                        .accessibilityIdentifier("lock_submit_or_backspace")
                    }
                }
                .padding(.horizontal, 28)

                if !enteredPIN.isEmpty && enteredPIN.count >= 6 {
                    Button {
                        enteredPIN.removeLast()
                    } label: {
                        Label(l10n.isTurkish ? "Son Haneyi Sil" : "Backspace", systemImage: "delete.backward")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Spacer()
            }
        }
        .onAppear {
            syncCooldown()
            if !hasAutoPromptedBiometrics,
               remainingCooldownSeconds == 0,
               authManager.isFaceIDEnabled,
               authManager.supportedBiometricType() != .none {
                hasAutoPromptedBiometrics = true
                Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    await triggerBiometricUnlock()
                }
            }
        }
        .task {
            while !Task.isCancelled {
                syncCooldown()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func keypadDigitButton(_ digit: String) -> some View {
        Button {
            guard remainingCooldownSeconds == 0, enteredPIN.count < 8 else { return }
            HapticsManager.lightTap(enabled: themeManager.hapticsEnabled)
            enteredPIN.append(digit)
        } label: {
            Text(digit)
                .font(.system(size: 28, weight: .semibold, design: .rounded))
                .foregroundStyle(.primary)
                .frame(width: 76, height: 76)
                .secretBoxGlassCard(cornerRadius: 38, accent: themeManager.activeTheme.primaryAccent, prominence: 0.85)
        }
        .buttonStyle(.plain)
        .disabled(remainingCooldownSeconds > 0)
        .accessibilityIdentifier("keypad_digit_\(digit)")
    }

    private func attemptPINUnlock() {
        let candidate = enteredPIN
        enteredPIN = ""
        do {
            let session = try authManager.unlockWithPIN(candidate)
            HapticsManager.notify(.success, enabled: themeManager.hapticsEnabled)
            onUnlocked(session)
        } catch {
            syncCooldown()
            HapticsManager.notify(.error, enabled: themeManager.hapticsEnabled)
            withAnimation(.default) {
                shakeTrigger += 1
            }
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: false)
        }
    }

    private func triggerBiometricUnlock() async {
        do {
            let reason = l10n.isTurkish
                ? "SecretBox şifreli kasanızın kilidini açmak için doğrulayın."
                : "Authenticate to unlock your encrypted SecretBox vault."
            let session = try await authManager.unlockWithBiometrics(localizedReason: reason)
            HapticsManager.notify(.success, enabled: themeManager.hapticsEnabled)
            onUnlocked(session)
        } catch {
            // Do not spam error banner if user simply dismissed Face ID sheet to type PIN
        }
    }

    private func syncCooldown() {
        let rem = authManager.backoffState.remainingLockoutSeconds()
        remainingCooldownSeconds = Int(ceil(rem))
    }

    private func formattedCooldown(_ seconds: Int) -> String {
        let mins = seconds / 60
        let secs = seconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

private struct ShakeGeometryEffect: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = 10 * sin(animatableData * .pi * 4)
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}
