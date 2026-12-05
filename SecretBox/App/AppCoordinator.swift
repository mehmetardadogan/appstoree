import SwiftUI
import SwiftData
import Observation

/// Tracks background timestamps and enforces configurable automatic vault locking cleanly.
@Observable
@MainActor
public final class AutoLockController {
    private static let timeoutKey = "sbx.pref.autolock_seconds"
    private static let calcEnabledKey = "sbx.pref.calculator_mode_enabled"
    private static let calcCodeKey = "sbx.pref.calculator_gateway_code"

    public var autoLockSeconds: Int {
        didSet {
            UserDefaults.standard.set(autoLockSeconds, forKey: Self.timeoutKey)
        }
    }

    public var calculatorModeEnabled: Bool {
        didSet {
            UserDefaults.standard.set(calculatorModeEnabled, forKey: Self.calcEnabledKey)
        }
    }

    public var calculatorGatewayCode: String {
        didSet {
            UserDefaults.standard.set(calculatorGatewayCode, forKey: Self.calcCodeKey)
        }
    }

    private var backgroundEnteredAt: Date?

    public init() {
        if UserDefaults.standard.object(forKey: Self.timeoutKey) == nil {
            self.autoLockSeconds = 30
        } else {
            self.autoLockSeconds = UserDefaults.standard.integer(forKey: Self.timeoutKey)
        }
        self.calculatorModeEnabled = UserDefaults.standard.bool(forKey: Self.calcEnabledKey)
        self.calculatorGatewayCode = UserDefaults.standard.string(forKey: Self.calcCodeKey) ?? "0000"
    }

    /// Evaluates whether the vault must lock upon scene phase transitions.
    public func shouldLockForSceneTransition(to phase: ScenePhase, now: Date = Date()) -> Bool {
        switch phase {
        case .background:
            backgroundEnteredAt = now
            return autoLockSeconds == 0
        case .inactive:
            return false
        case .active:
            guard let entered = backgroundEnteredAt else { return false }
            backgroundEnteredAt = nil
            let elapsed = now.timeIntervalSince(entered)
            return elapsed >= Double(autoLockSeconds)
        @unknown default:
            return false
        }
    }
}

/// Root interactive shell coordinating Launch -> Onboarding -> Calculator Disguise -> Lock -> Vault Tabs.
public struct AppRootCoordinatorView: View {
    @State private var authManager: AuthenticationManager
    @State private var vaultVM: VaultSessionViewModel
    @State private var storeManager: StoreKitManager
    @State private var screenMonitor = ScreenSecurityMonitor()
    @State private var themeManager = ThemeManager()
    @State private var l10n = LocalizationManager()
    @State private var autoLock = AutoLockController()
    @State private var toastCenter = ToastBannerCenter()

    @State private var hasFinishedLaunchAnimation: Bool = false
    @State private var isShowingCalculatorCover: Bool = false
    @State private var selectedTab: VaultMainTab = .dashboard
    @State private var showSettingsSheet: Bool = false
    @State private var showPaywallSheet: Bool = false
    @State private var showBackupSheet: Bool = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext

    public init(
        authManager: AuthenticationManager? = nil,
        vaultVM: VaultSessionViewModel? = nil,
        storeManager: StoreKitManager? = nil
    ) {
        self._authManager = State(initialValue: authManager ?? AuthenticationManager())
        self._vaultVM = State(initialValue: vaultVM ?? VaultSessionViewModel())
        self._storeManager = State(initialValue: storeManager ?? StoreKitManager())
    }

    public var body: some View {
        ZStack(alignment: .top) {
            contentRouter

            if let toast = toastCenter.currentToast {
                ToastOverlayView(toast: toast, accent: themeManager.activeTheme.primaryAccent)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(50)
            }

            if screenMonitor.isPrivacyCurtainActive && hasFinishedLaunchAnimation {
                PrivacyShieldCurtainView(
                    isScreenCaptured: screenMonitor.isScreenCaptured,
                    themeManager: themeManager,
                    l10n: l10n
                )
                .transition(.opacity)
                .zIndex(100)
            }
        }
        .preferredColorScheme(themeManager.appearance.colorScheme)
        .environment(\.locale, l10n.locale)
        .onChange(of: scenePhase) { _, newPhase in
            screenMonitor.handleScenePhaseChange(newPhase)
            if newPhase == .background {
                SecureTempWorkspace.shared.purgeAll()
            }
            if autoLock.shouldLockForSceneTransition(to: newPhase) {
                performImmediateVaultLock()
            }
        }
        .task {
            SecureTempWorkspace.shared.purgeAll()
            if autoLock.calculatorModeEnabled && authManager.isVaultConfigured {
                isShowingCalculatorCover = true
            }
            await storeManager.refreshStoreState()
        }
    }

    @ViewBuilder
    private var contentRouter: some View {
        if !hasFinishedLaunchAnimation {
            CinematicVaultLaunchView(
                themeManager: themeManager,
                l10n: l10n
            ) {
                withAnimation(.easeInOut(duration: 0.35)) {
                    hasFinishedLaunchAnimation = true
                }
            }
        } else if !authManager.isVaultConfigured {
            OnboardingFlowView(
                authManager: authManager,
                themeManager: themeManager,
                l10n: l10n,
                toastCenter: toastCenter
            ) {
                if let activeSession = authManager.activeSession {
                    vaultVM.loadUnlockedPartition(session: activeSession, modelContext: modelContext)
                }
            }
        } else if let session = authManager.activeSession {
            unlockedVaultShell(session: session)
        } else if isShowingCalculatorCover && autoLock.calculatorModeEnabled {
            CalculatorDisguiseView(
                gatewayTriggerCode: autoLock.calculatorGatewayCode,
                themeManager: themeManager,
                l10n: l10n
            ) {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
                    isShowingCalculatorCover = false
                }
            }
        } else {
            VaultLockView(
                authManager: authManager,
                themeManager: themeManager,
                l10n: l10n,
                toastCenter: toastCenter,
                showCalculatorReturnButton: autoLock.calculatorModeEnabled,
                onReturnToCalculator: {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        isShowingCalculatorCover = true
                    }
                },
                onUnlocked: { unlockedSession in
                    selectedTab = .dashboard
                    vaultVM.loadUnlockedPartition(session: unlockedSession, modelContext: modelContext)
                }
            )
        }
    }

    private func unlockedVaultShell(session: UnlockedVaultSession) -> some View {
        ZStack(alignment: .bottom) {
            AnimatedAuroraBackground(themeManager: themeManager)

            Group {
                switch selectedTab {
                case .dashboard:
                    DashboardView(
                        session: session,
                        vaultVM: vaultVM,
                        authManager: authManager,
                        storeManager: storeManager,
                        screenMonitor: screenMonitor,
                        themeManager: themeManager,
                        l10n: l10n,
                        autoLockSeconds: autoLock.autoLockSeconds,
                        toastCenter: toastCenter,
                        selectedTab: $selectedTab,
                        onOpenSettings: { showSettingsSheet = true },
                        onOpenPaywall: { showPaywallSheet = true },
                        onOpenBackup: { showBackupSheet = true },
                        onLockRequested: { performImmediateVaultLock() }
                    )

                case .photos:
                    PhotoVaultView(
                        session: session,
                        vaultVM: vaultVM,
                        storeManager: storeManager,
                        themeManager: themeManager,
                        l10n: l10n,
                        toastCenter: toastCenter,
                        onOpenPaywall: { showPaywallSheet = true }
                    )

                case .videos:
                    VideoVaultView(
                        session: session,
                        vaultVM: vaultVM,
                        storeManager: storeManager,
                        themeManager: themeManager,
                        l10n: l10n,
                        toastCenter: toastCenter,
                        onOpenPaywall: { showPaywallSheet = true }
                    )

                case .documents:
                    DocumentVaultView(
                        session: session,
                        vaultVM: vaultVM,
                        storeManager: storeManager,
                        themeManager: themeManager,
                        l10n: l10n,
                        toastCenter: toastCenter,
                        onOpenPaywall: { showPaywallSheet = true }
                    )

                case .notes:
                    SecureNotesView(
                        session: session,
                        vaultVM: vaultVM,
                        storeManager: storeManager,
                        themeManager: themeManager,
                        l10n: l10n,
                        toastCenter: toastCenter,
                        onOpenPaywall: { showPaywallSheet = true }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            CustomFloatingTabBar(
                selectedTab: $selectedTab,
                l10n: l10n,
                themeManager: themeManager
            )
        }
        .sheet(isPresented: $showSettingsSheet) {
            SettingsView(
                session: session,
                vaultVM: vaultVM,
                authManager: authManager,
                storeManager: storeManager,
                screenMonitor: screenMonitor,
                themeManager: themeManager,
                l10n: l10n,
                toastCenter: toastCenter,
                autoLockSeconds: Bindable(autoLock).autoLockSeconds,
                calculatorModeEnabled: Bindable(autoLock).calculatorModeEnabled,
                calculatorGatewayCode: Bindable(autoLock).calculatorGatewayCode,
                onOpenBackup: { showBackupSheet = true },
                onOpenPaywall: { showPaywallSheet = true },
                onAllDataWiped: {
                    isShowingCalculatorCover = false
                }
            )
        }
        .sheet(isPresented: $showPaywallSheet) {
            PremiumPaywallView(
                storeManager: storeManager,
                themeManager: themeManager,
                l10n: l10n,
                toastCenter: toastCenter
            )
        }
        .sheet(isPresented: $showBackupSheet) {
            BackupRestoreView(
                session: session,
                vaultVM: vaultVM,
                themeManager: themeManager,
                l10n: l10n,
                toastCenter: toastCenter
            )
        }
    }

    private func performImmediateVaultLock() {
        showSettingsSheet = false
        showBackupSheet = false
        showPaywallSheet = false
        vaultVM.clearUnlockedStateOnLock()
        authManager.lockVault()
        if autoLock.calculatorModeEnabled {
            isShowingCalculatorCover = true
        }
    }
}

/// Full-screen privacy shield masking sensitive content in the iOS App Switcher and during active Screen Recording / AirPlay Mirroring.
public struct PrivacyShieldCurtainView: View {
    public let isScreenCaptured: Bool
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager

    public var body: some View {
        ZStack {
            Color(red: 0.02, green: 0.03, blue: 0.07)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                VaultDoorCanvasView(
                    accent: themeManager.activeTheme.primaryAccent,
                    dialDegrees: 0,
                    boltRetraction: 0
                )
                .frame(width: 112, height: 112)

                Text(l10n.text(.appName))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)

                if isScreenCaptured {
                    Text(l10n.text(.lockScreenCaptureWarning))
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                }
            }
        }
    }
}
