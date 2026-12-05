import SwiftUI
import SwiftData

public struct SettingsView: View {
    public let session: UnlockedVaultSession
    public let vaultVM: VaultSessionViewModel
    public let authManager: AuthenticationManager
    public let storeManager: StoreKitManager
    public let screenMonitor: ScreenSecurityMonitor
    public let themeManager: ThemeManager
    public let l10n: LocalizationManager
    public let toastCenter: ToastBannerCenter
    @Binding public var autoLockSeconds: Int
    @Binding public var calculatorModeEnabled: Bool
    @Binding public var calculatorGatewayCode: String
    public let onOpenBackup: () -> Void
    public let onOpenPaywall: () -> Void
    public let onAllDataWiped: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var showChangePINSheet: Bool = false
    @State private var showFaceIDPINPrompt: Bool = false
    @State private var faceIDVerifyPIN: String = ""

    @State private var showDecoySetupSheet: Bool = false
    @State private var showRemoveDecoyPrompt: Bool = false
    @State private var removeDecoyPrimaryPIN: String = ""

    @State private var showWipeConfirmationSheet: Bool = false
    @State private var wipePINInput: String = ""
    @State private var wipeConfirmCheckbox: Bool = false

    @State private var activeLegalDoc: LegalDocumentKind?

    private let autoLockChoices: [Int] = [0, 30, 60, 300, 900]

    public var body: some View {
        NavigationStack {
            List {
                premiumStatusSection
                securitySection
                if session.scope == .primary {
                    stealthModulesSection
                }
                appearanceSection
                storageAndBackupSection
                legalAndAboutSection
                dangerZoneSection
            }
            .navigationTitle(l10n.text(.settingsTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.text(.done)) { dismiss() }
                }
            }
            .sheet(isPresented: $showChangePINSheet) {
                ChangePINFormSheet(
                    authManager: authManager,
                    themeManager: themeManager,
                    l10n: l10n,
                    toastCenter: toastCenter
                )
            }
            .sheet(isPresented: $showDecoySetupSheet) {
                DecoyVaultSetupSheet(
                    authManager: authManager,
                    themeManager: themeManager,
                    l10n: l10n,
                    toastCenter: toastCenter
                )
            }
            .sheet(item: $activeLegalDoc) { doc in
                InAppLegalDocumentSheet(document: doc, l10n: l10n)
            }
            .alert(l10n.text(.settingsFaceIDToggle), isPresented: $showFaceIDPINPrompt) {
                SecureField("PIN", text: $faceIDVerifyPIN)
                    .keyboardType(.numberPad)
                Button(l10n.text(.cancel), role: .cancel) { faceIDVerifyPIN = "" }
                Button(l10n.text(.confirm)) {
                    let entered = faceIDVerifyPIN
                    faceIDVerifyPIN = ""
                    do {
                        try authManager.setFaceIDEnabled(true, primaryPIN: entered)
                        toastCenter.show(l10n.text(.dashFaceIDActive), kind: .success, hapticsEnabled: themeManager.hapticsEnabled)
                    } catch {
                        toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
                    }
                }
            } message: {
                Text(l10n.isTurkish ? "Face ID anahtarını doğrulamak için ana kasa PIN kodunuzu girin." : "Enter your primary vault PIN to enroll Face ID.")
            }
            .alert(l10n.text(.settingsDecoyVault), isPresented: $showRemoveDecoyPrompt) {
                SecureField("PIN", text: $removeDecoyPrimaryPIN)
                    .keyboardType(.numberPad)
                Button(l10n.text(.cancel), role: .cancel) { removeDecoyPrimaryPIN = "" }
                Button(l10n.text(.delete), role: .destructive) {
                    let entered = removeDecoyPrimaryPIN
                    removeDecoyPrimaryPIN = ""
                    do {
                        if let decoyPartition = try authManager.removeDecoyVault(primaryPIN: entered) {
                            try? vaultVM.fileStore.wipePartitionCompletely(partitionID: decoyPartition, modelContext: modelContext)
                        }
                        toastCenter.show(
                            l10n.isTurkish ? "Alternatif kasa kaldırıldı." : "Alternative vault removed.",
                            kind: .success,
                            hapticsEnabled: themeManager.hapticsEnabled
                        )
                    } catch {
                        toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
                    }
                }
            } message: {
                Text(l10n.isTurkish ? "Alternatif kasayı ve içindeki dosyaları kaldırmak için Ana PIN kodunuzu girin." : "Enter your Primary PIN to disable and delete the alternative vault.")
            }
            .sheet(isPresented: $showWipeConfirmationSheet) {
                wipeVaultSheet
            }
        }
    }

    // MARK: - Sections

    private var premiumStatusSection: some View {
        Section {
            if storeManager.isPremiumUnlocked {
                HStack(spacing: 12) {
                    Image(systemName: "crown.fill")
                        .foregroundStyle(.yellow)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text(.dashPremiumActive))
                            .font(.subheadline.weight(.bold))
                        Text("ArdaCode Lifetime License")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Button {
                    dismiss()
                    onOpenPaywall()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "crown.fill")
                            .foregroundStyle(.yellow)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l10n.text(.dashUpgradeBannerTitle))
                                .font(.subheadline.weight(.bold))
                            Text(l10n.text(.dashUpgradeBannerSub))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Button(l10n.text(.paywallRestoreCTA)) {
                Task {
                    let ok = await storeManager.restorePurchases()
                    toastCenter.show(
                        ok ? l10n.text(.dashPremiumActive) : (l10n.isTurkish ? "Aktif satın alım bulunamadı." : "No purchase found."),
                        kind: ok ? .success : .warning,
                        hapticsEnabled: themeManager.hapticsEnabled
                    )
                }
            }
        }
    }

    private var securitySection: some View {
        Section(l10n.text(.settingsSecuritySection)) {
            Button {
                showChangePINSheet = true
            } label: {
                Label(l10n.text(.settingsChangePIN), systemImage: "key.fill")
            }

            if session.scope == .primary && authManager.supportedBiometricType() != .none {
                Toggle(
                    isOn: Binding(
                        get: { authManager.isFaceIDEnabled },
                        set: { wantsEnabled in
                            if wantsEnabled {
                                showFaceIDPINPrompt = true
                            } else {
                                try? authManager.setFaceIDEnabled(false, primaryPIN: nil)
                            }
                        }
                    )
                ) {
                    Label(l10n.text(.settingsFaceIDToggle), systemImage: "faceid")
                }
            }

            Picker(selection: $autoLockSeconds) {
                ForEach(autoLockChoices, id: \.self) { sec in
                    Text(labelForAutoLock(sec)).tag(sec)
                }
            } label: {
                Label(l10n.text(.settingsAutoLock), systemImage: "lock.badge.clock")
            }

            Toggle(
                isOn: Binding(
                    get: { screenMonitor.protectDuringScreenCapture },
                    set: { screenMonitor.protectDuringScreenCapture = $0 }
                )
            ) {
                Label(l10n.text(.settingsScreenShield), systemImage: "eye.slash.fill")
            }
        }
    }

    private var stealthModulesSection: some View {
        Section {
            // Alternative (Decoy) Vault
            HStack {
                Label(l10n.text(.settingsDecoyVault), systemImage: "rectangle.2.swap")
                Spacer()
                if !storeManager.isPremiumUnlocked {
                    Text("PRO")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.yellow)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.yellow.opacity(0.18), in: Capsule())
                } else if authManager.isDecoyConfigured {
                    Button(l10n.text(.delete), role: .destructive) {
                        showRemoveDecoyPrompt = true
                    }
                    .font(.caption.weight(.bold))
                } else {
                    Button(l10n.text(.create)) {
                        showDecoySetupSheet = true
                    }
                    .font(.caption.weight(.bold))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !storeManager.isPremiumUnlocked {
                    dismiss()
                    onOpenPaywall()
                }
            }

            // Calculator Mode
            Toggle(
                isOn: Binding(
                    get: { calculatorModeEnabled },
                    set: { newValue in
                        if newValue && !storeManager.isPremiumUnlocked {
                            dismiss()
                            onOpenPaywall()
                        } else {
                            calculatorModeEnabled = newValue
                        }
                    }
                )
            ) {
                Label(l10n.text(.settingsCalculatorMode), systemImage: "plus.forwardslash.minus")
            }

            if calculatorModeEnabled {
                HStack {
                    Text(l10n.isTurkish ? "Geçiş Kodu (% öncesi)" : "Gateway Code (before %)")
                        .font(.caption)
                    Spacer()
                    TextField("0000", text: $calculatorGatewayCode)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .font(.subheadline.monospacedDigit().weight(.bold))
                        .frame(width: 90)
                        .onChange(of: calculatorGatewayCode) { _, val in
                            calculatorGatewayCode = String(val.filter(\.isNumber).prefix(6))
                        }
                }
            }
        } header: {
            Text(l10n.text(.settingsStealthSection))
        } footer: {
            Text(l10n.text(.settingsCalcPinTriggerInfo))
        }
    }

    private var appearanceSection: some View {
        Section(l10n.text(.settingsAppearanceSection)) {
            Picker(selection: Bindable(themeManager).appearance) {
                ForEach(AppearancePreference.allCases) { mode in
                    Text(mode.localizedLabel(isTurkish: l10n.isTurkish)).tag(mode)
                }
            } label: {
                Label(l10n.text(.settingsAppearanceMode), systemImage: "circle.lefthalf.filled")
            }

            Picker(
                selection: Binding(
                    get: { themeManager.activeTheme },
                    set: { chosen in
                        if chosen.requiresPremium && !storeManager.isPremiumUnlocked {
                            dismiss()
                            onOpenPaywall()
                        } else {
                            themeManager.activeTheme = chosen
                        }
                    }
                )
            ) {
                ForEach(VaultAccentTheme.allCases) { theme in
                    Text(
                        theme.requiresPremium && !storeManager.isPremiumUnlocked
                            ? "\(theme.title(isTurkish: l10n.isTurkish)) (PRO)"
                            : theme.title(isTurkish: l10n.isTurkish)
                    )
                    .tag(theme)
                }
            } label: {
                Label(l10n.text(.settingsThemePicker), systemImage: "paintpalette.fill")
            }

            Picker(selection: Bindable(l10n).selectedOption) {
                ForEach(AppLanguageOption.allCases) { lang in
                    Text(lang.displayName).tag(lang)
                }
            } label: {
                Label(l10n.text(.settingsLanguage), systemImage: "globe")
            }

            Toggle(isOn: Bindable(themeManager).hapticsEnabled) {
                Label(l10n.text(.settingsHaptics), systemImage: "waveform.path")
            }
        }
    }

    private var storageAndBackupSection: some View {
        Section(l10n.text(.settingsDataSection)) {
            Button {
                dismiss()
                onOpenBackup()
            } label: {
                Label(l10n.text(.settingsEncryptedBackup), systemImage: "externaldrive.badge.checkmark")
            }

            HStack {
                Label(l10n.text(.settingsStorageManagement), systemImage: "internaldrive")
                Spacer()
                Text(ByteCountFormatter.string(fromByteCount: vaultVM.usedStorageBytes, countStyle: .file))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button {
                SecureTempWorkspace.shared.purgeAll()
                toastCenter.show(
                    l10n.isTurkish ? "Geçici önizleme alanı sıfırlanarak temizlendi." : "Ephemeral preview workspace scrubbed.",
                    kind: .success,
                    hapticsEnabled: themeManager.hapticsEnabled
                )
            } label: {
                Label(l10n.text(.settingsPurgeTempCache), systemImage: "sparkles")
            }
        }
    }

    private var legalAndAboutSection: some View {
        let shortVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return Section(l10n.text(.settingsLegalSection)) {
            Button {
                activeLegalDoc = .privacyPolicy
            } label: {
                Label(l10n.text(.settingsPrivacyPolicy), systemImage: "hand.raised.shield.fill")
            }

            Button {
                activeLegalDoc = .termsOfUse
            } label: {
                Label(l10n.text(.settingsTermsOfUse), systemImage: "doc.text")
            }

            HStack {
                Label(l10n.text(.settingsAboutApp), systemImage: "info.circle")
                Spacer()
                Text("ArdaCode • v\(shortVersion) (\(buildNumber))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var dangerZoneSection: some View {
        Section(l10n.text(.settingsDangerZone)) {
            Button(role: .destructive) {
                wipePINInput = ""
                wipeConfirmCheckbox = false
                showWipeConfirmationSheet = true
            } label: {
                Label(l10n.text(.settingsWipeAllVaultData), systemImage: "trash.slash.fill")
            }
        }
    }

    private var wipeVaultSheet: some View {
        NavigationStack {
            Form {
                Section {
                    Text(l10n.text(.settingsWipeConfirmPrompt))
                        .font(.subheadline)
                        .foregroundStyle(.red)

                    SecureField("PIN", text: $wipePINInput)
                        .keyboardType(.numberPad)

                    Toggle(isOn: $wipeConfirmCheckbox) {
                        Text(l10n.isTurkish ? "Tüm şifreli dosyalarımın kalıcı olarak silineceğini onaylıyorum." : "I confirm permanent deletion of all encrypted vault files.")
                            .font(.caption.weight(.semibold))
                    }
                }

                Section {
                    Button(role: .destructive) {
                        executeCompleteVaultWipe()
                    } label: {
                        Text(l10n.text(.settingsWipeAllVaultData))
                            .fontWeight(.bold)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!wipeConfirmCheckbox || wipePINInput.count < 6)
                }
            }
            .navigationTitle(l10n.text(.settingsDangerZone))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.text(.cancel)) { showWipeConfirmationSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func executeCompleteVaultWipe() {
        do {
            let partitions = try authManager.wipeAllCredentialsAfterVerification(pin: wipePINInput)
            for part in partitions {
                try? vaultVM.fileStore.wipePartitionCompletely(partitionID: part, modelContext: modelContext)
            }
            vaultVM.clearUnlockedStateOnLock()
            showWipeConfirmationSheet = false
            dismiss()
            onAllDataWiped()
        } catch {
            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
        }
    }

    private func labelForAutoLock(_ seconds: Int) -> String {
        switch seconds {
        case 0: return l10n.text(.autoLockImmediate)
        case 30: return l10n.text(.autoLock30s)
        case 60: return l10n.text(.autoLock1m)
        case 300: return l10n.text(.autoLock5m)
        default: return l10n.text(.autoLock15m)
        }
    }
}

// MARK: - Supporting Settings Modals (Change PIN, Decoy Setup, In-App Legal Viewer)

private struct ChangePINFormSheet: View {
    let authManager: AuthenticationManager
    let themeManager: ThemeManager
    let l10n: LocalizationManager
    let toastCenter: ToastBannerCenter
    @Environment(\.dismiss) private var dismiss

    @State private var currentPIN = ""
    @State private var newPIN = ""
    @State private var confirmPIN = ""

    var body: some View {
        NavigationStack {
            Form {
                Section(l10n.text(.settingsChangePIN)) {
                    SecureField(l10n.isTurkish ? "Mevcut PIN" : "Current PIN", text: $currentPIN)
                        .keyboardType(.numberPad)
                    SecureField(l10n.text(.onboardEnterPIN), text: $newPIN)
                        .keyboardType(.numberPad)
                    SecureField(l10n.text(.onboardConfirmPIN), text: $confirmPIN)
                        .keyboardType(.numberPad)
                }
            }
            .navigationTitle(l10n.text(.settingsChangePIN))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.text(.cancel)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.text(.save)) {
                        do {
                            try authManager.changePIN(currentPIN: currentPIN, newPIN: newPIN, confirmNewPIN: confirmPIN)
                            toastCenter.show(
                                l10n.isTurkish ? "PIN başarıyla güncellendi." : "Vault PIN updated.",
                                kind: .success,
                                hapticsEnabled: themeManager.hapticsEnabled
                            )
                            dismiss()
                        } catch {
                            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
                        }
                    }
                    .disabled(currentPIN.count < 6 || newPIN.count < 6 || newPIN != confirmPIN)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct DecoyVaultSetupSheet: View {
    let authManager: AuthenticationManager
    let themeManager: ThemeManager
    let l10n: LocalizationManager
    let toastCenter: ToastBannerCenter
    @Environment(\.dismiss) private var dismiss

    @State private var primaryPIN = ""
    @State private var decoyPIN = ""
    @State private var confirmDecoyPIN = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(
                        l10n.isTurkish
                            ? "Alternatif kasa, bağımsız şifreleme anahtarına sahip ayrı bir bölüm açar. Ana kasadaki hiçbir dosyaya alternatif kasadan erişilemez."
                            : "The alternative vault creates an isolated partition with independent encryption keys. Primary vault files are never accessible from the alternative vault."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    SecureField(l10n.isTurkish ? "Mevcut Ana Kasa PIN Kodu" : "Current Primary Vault PIN", text: $primaryPIN)
                        .keyboardType(.numberPad)
                    SecureField(l10n.isTurkish ? "Alternatif Kasa PIN (6–8 hane)" : "Alternative Vault PIN (6–8 digits)", text: $decoyPIN)
                        .keyboardType(.numberPad)
                    SecureField(l10n.text(.onboardConfirmPIN), text: $confirmDecoyPIN)
                        .keyboardType(.numberPad)
                }
            }
            .navigationTitle(l10n.text(.settingsDecoyVault))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(l10n.text(.cancel)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.text(.create)) {
                        do {
                            _ = try authManager.configureDecoyVault(
                                primaryPIN: primaryPIN,
                                decoyPIN: decoyPIN,
                                confirmDecoyPIN: confirmDecoyPIN
                            )
                            toastCenter.show(
                                l10n.isTurkish ? "Alternatif kasa etkinleştirildi." : "Alternative vault configured.",
                                kind: .success,
                                hapticsEnabled: themeManager.hapticsEnabled
                            )
                            dismiss()
                        } catch {
                            toastCenter.show(error.localizedDescription, kind: .error, hapticsEnabled: themeManager.hapticsEnabled)
                        }
                    }
                    .disabled(primaryPIN.count < 6 || decoyPIN.count < 6 || decoyPIN != confirmDecoyPIN)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private enum LegalDocumentKind: String, Identifiable {
    case privacyPolicy
    case termsOfUse
    var id: String { rawValue }
}

private struct InAppLegalDocumentSheet: View {
    let document: LegalDocumentKind
    let l10n: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(contentText)
                    .font(.subheadline)
                    .lineSpacing(5)
                    .padding(22)
            }
            .navigationTitle(document == .privacyPolicy ? l10n.text(.settingsPrivacyPolicy) : l10n.text(.settingsTermsOfUse))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(l10n.text(.close)) { dismiss() }
                }
            }
        }
    }

    private var contentText: String {
        switch (document, l10n.isTurkish) {
        case (.privacyPolicy, true):
            return """
            SECRETBOX GİZLİLİK POLİTİKASI (ArdaCode)

            1. Sıfır Veri Toplama İlkesi
            SecretBox hiçbir kişisel verinizi, fotoğrafınızı, videonuzu, belgenizi, notunuzu, PIN kodunuzu veya biyometrik verinizi harici sunuculara göndermez, toplamaz, analiz etmez ve üçüncü taraflarla paylaşmaz.

            2. Yerel Şifreleme ve Anahtar Yönetimi
            Tüm dosyalar ve dosya üst verileri cihazınız üzerinde Apple CryptoKit AES-256-GCM algoritması ile şifrelenir. Kriptografik anahtarlar yalnızca bu cihaza özel Apple Keychain alanında saklanır. Face ID doğrulaması Apple LocalAuthentication çerçevesi ile işletim sistemi düzeyinde yürütülür; uygulama biyometrik verinize erişemez.

            3. Satın Alma İşlemleri
            Premium satın alma ve geri yükleme işlemleri doğrudan Apple App Store (StoreKit 2) üzerinden gerçekleştirilir. ArdaCode kredi kartı veya ödeme bilgilerinizi görmez ve saklamaz.

            4. Veri Sorumluluğu ve Yedekleme
            Sunucu tabanlı hesap bulunmadığından, uygulamanın cihazdan silinmesi yerel kasa verilerini siler. Unutulan PIN veya yedekleme parolaları ArdaCode tarafından kurtarılamaz.
            """
        case (.privacyPolicy, false):
            return """
            SECRETBOX PRIVACY POLICY (ArdaCode)

            1. Zero Data Collection Principle
            SecretBox never collects, transmits, analyzes, or shares your personal files, photos, videos, documents, secure notes, PIN codes, or biometric data with external servers or third parties.

            2. On-Device Encryption & Key Custody
            Every file and metadata record is encrypted locally on your device using Apple CryptoKit AES-256-GCM. Keys remain inside device-bound iOS Keychain storage. Face ID verification is handled strictly by Apple's LocalAuthentication framework; SecretBox never accesses raw biometric templates.

            3. In-App Purchases
            Lifetime Premium purchases and restores are processed exclusively by Apple via StoreKit 2. ArdaCode never receives or stores your billing details.

            4. Data Custody & Backups
            Because no external cloud account exists, uninstalling SecretBox deletes local vault data. Forgotten PINs or backup passwords cannot be recovered by ArdaCode.
            """
        case (.termsOfUse, true):
            return """
            SECRETBOX KULLANIM KOŞULLARI (ArdaCode)

            1. Hizmet Kapsamı
            SecretBox, kişisel dosyalarınızı cihaz üzerinde şifreli biçimde saklamanızı sağlayan yerel bir güvenlik yazılımıdır.

            2. Kullanıcı Sorumluluğu
            Belirlediğiniz PIN kodlarının ve şifreli yedek (.sbxbackup) parolalarının güvenli biçimde hatırlanması tamamen kullanıcının sorumluluğundadır. Güvenlik gereği hiçbir arka kapı veya sıfırlama sunucusu bulunmaz.

            3. Ömür Boyu Premium Lisansı
            com.ardacode.secretbox.lifetime ürünü tek seferlik, tüketilmeyen (non-consumable) bir App Store satın alımıdır ve Apple kimliğinizle aynı platformdaki cihazlarınızda "Satın Alımları Geri Yükle" ile kullanılabilir.

            4. Yasal Kullanım
            Kullanıcı, uygulamayı yürürlükteki yasalara uygun amaçlarla kullanmayı kabul eder. Standart Apple Lisanslı Uygulama Son Kullanıcı Lisans Sözleşmesi (EULA) hükümleri geçerlidir.
            """
        case (.termsOfUse, false):
            return """
            SECRETBOX TERMS OF USE (ArdaCode)

            1. Scope of Software
            SecretBox is an offline on-device cryptographic vault application designed to protect personal media, documents, and notes.

            2. User Custody Responsibility
            Remembering your PIN codes and `.sbxbackup` passwords is your sole responsibility. By security design, no recovery backdoor or remote reset server exists.

            3. Lifetime Premium Unlock
            `com.ardacode.secretbox.lifetime` is a one-time non-consumable App Store purchase restorable across devices signed in to the same Apple Account via Restore Purchases.

            4. Lawful Use & Apple Standard EULA
            You agree to use SecretBox in compliance with applicable laws. Apple's Standard Licensed Application End User License Agreement (EULA) applies.
            """
        }
    }
}
