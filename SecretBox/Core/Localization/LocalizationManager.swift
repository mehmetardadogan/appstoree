import Foundation
import SwiftUI
import Observation

public enum AppLanguageOption: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case turkish = "tr"
    case english = "en"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "Sistem / System"
        case .turkish: return "Türkçe"
        case .english: return "English"
        }
    }
}

/// Instant runtime localization engine supporting Turkish ("tr") and English ("en") seamlessly alongside Localizable.xcstrings.
@Observable
@MainActor
public final class LocalizationManager {
    private static let prefKey = "sbx.pref.app_language"

    public var selectedOption: AppLanguageOption {
        didSet {
            UserDefaults.standard.set(selectedOption.rawValue, forKey: Self.prefKey)
        }
    }

    public init() {
        let saved = UserDefaults.standard.string(forKey: Self.prefKey) ?? AppLanguageOption.system.rawValue
        self.selectedOption = AppLanguageOption(rawValue: saved) ?? .system
    }

    public var effectiveLanguageCode: String {
        switch selectedOption {
        case .turkish:
            return "tr"
        case .english:
            return "en"
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("tr") ? "tr" : "en"
        }
    }

    public var locale: Locale {
        Locale(identifier: effectiveLanguageCode)
    }

    public var isTurkish: Bool {
        effectiveLanguageCode == "tr"
    }

    public func text(_ key: L10nKey) -> String {
        isTurkish ? key.tr : key.en
    }
}

public enum L10nKey: Sendable {
    // Brand & Common
    case appName
    case appSubtitle
    case brandFooter
    case cancel
    case save
    case done
    case delete
    case confirm
    case close
    case create
    case edit
    case rename
    case move
    case export
    case select
    case selectAll
    case deselectAll
    case searchPlaceholder
    case favorites
    case allItems
    case sortNewest
    case sortOldest
    case sortNameAZ

    // Tabs
    case tabDashboard
    case tabPhotos
    case tabVideos
    case tabFiles
    case tabNotes

    // Onboarding
    case onboardTitle1, onboardSub1
    case onboardTitle2, onboardSub2
    case onboardTitle3, onboardSub3
    case onboardTitle4, onboardSub4
    case onboardTitle5, onboardSub5
    case onboardNext
    case onboardBack
    case onboardEnterPIN
    case onboardConfirmPIN
    case onboardEnableFaceID
    case onboardBackupAckTitle
    case onboardBackupAckBody
    case onboardAckToggle
    case onboardCreateVaultCTA

    // Lock Screen
    case lockVaultSecured
    case lockEnterPINPrompt
    case lockUnlockWithFaceID
    case lockCooldownTitle
    case lockScreenCaptureWarning

    // Dashboard
    case dashControlCenter
    case dashVaultUnlocked
    case dashDecoyActiveBadge
    case dashLockNow
    case dashPhotosCount
    case dashVideosCount
    case dashDocsCount
    case dashNotesCount
    case dashStorageTitle
    case dashVaultUsed
    case dashDeviceFree
    case dashQuickAdd
    case dashRecentItems
    case dashNoRecentItems
    case dashCustomFolders
    case dashNewFolder
    case dashSecurityPosture
    case dashFaceIDActive
    case dashFaceIDInactive
    case dashAutoLockLabel
    case dashCaptureShieldOn
    case dashLastBackup
    case dashNeverBackedUp
    case dashPremiumActive
    case dashUpgradeBannerTitle
    case dashUpgradeBannerSub

    // Photos & Videos & Files
    case photosTitle
    case photosAddFromLibrary
    case photosTakeCamera
    case photosEmptyTitle
    case photosEmptySub
    case photosAskDeleteOriginalTitle
    case photosAskDeleteOriginalMessage
    case photosDeleteOriginalConfirm
    case photosKeepOriginal
    case photosSetAlbumCover
    case photosExportSuccess

    case videosTitle
    case videosAddFromLibrary
    case videosEmptyTitle
    case videosEmptySub
    case videosPlaybackSpeed

    case docsTitle
    case docsImportFiles
    case docsEmptyTitle
    case docsEmptySub
    case docsPreviewButton

    // Notes
    case notesTitle
    case notesNewNote
    case notesEmptyTitle
    case notesEmptySub
    case notesTitlePlaceholder
    case notesCategoryPlaceholder
    case notesBodyPlaceholder
    case notesChecklistHeader
    case notesAddChecklistItem
    case notesPinnedSection
    case notesAutoSavedEncrypted

    // Calculator Disguise
    case calcTitle
    case calcHistoryTitle
    case calcNoHistory
    case calcClearHistory
    case calcHintInstruction

    // Backup & Restore
    case backupScreenTitle
    case backupCreateSection
    case backupRestoreSection
    case backupPasswordPlaceholder
    case backupConfirmPasswordPlaceholder
    case backupExportCTA
    case backupSelectFileCTA
    case backupRestoreCTA
    case backupCriticalWarningTitle
    case backupCriticalWarningBody
    case backupSuccessMessage
    case backupRestoreSuccessMessage

    // Premium Paywall
    case paywallHeadline
    case paywallSubheadline
    case paywallLifetimeBadge
    case paywallOneTimePurchase
    case paywallFreeColumn
    case paywallProColumn
    case paywallFeaturePhotos
    case paywallFeatureVideos
    case paywallFeatureDocsFoldersNotes
    case paywallFeatureDecoy
    case paywallFeatureCalculator
    case paywallFeatureThemes
    case paywallFeatureEncryptionFree
    case paywallBuyCTA
    case paywallRestoreCTA
    case paywallPriceUnavailableOffline
    case paywallPendingNotice

    // Settings
    case settingsTitle
    case settingsSecuritySection
    case settingsChangePIN
    case settingsFaceIDToggle
    case settingsAutoLock
    case settingsScreenShield
    case settingsStealthSection
    case settingsDecoyVault
    case settingsCalculatorMode
    case settingsCalcPinTriggerInfo
    case settingsAppearanceSection
    case settingsThemePicker
    case settingsAppearanceMode
    case settingsLanguage
    case settingsHaptics
    case settingsDataSection
    case settingsEncryptedBackup
    case settingsStorageManagement
    case settingsPurgeTempCache
    case settingsLegalSection
    case settingsPrivacyPolicy
    case settingsTermsOfUse
    case settingsAboutApp
    case settingsDangerZone
    case settingsWipeAllVaultData
    case settingsWipeConfirmPrompt

    // Auto-Lock Options
    case autoLockImmediate
    case autoLock30s
    case autoLock1m
    case autoLock5m
    case autoLock15m

    // Quota Prompts
    case quotaLimitReachedPrompt

    public var tr: String {
        switch self {
        case .appName: return "SecretBox"
        case .appSubtitle: return "Özel Fotoğraf ve Dosya Kasası"
        case .brandFooter: return "ArdaCode Siber Güvenlik Mimarisi • Tamamen Çevrimdışı"
        case .cancel: return "Vazgeç"
        case .save: return "Kaydet"
        case .done: return "Tamam"
        case .delete: return "Sil"
        case .confirm: return "Onayla"
        case .close: return "Kapat"
        case .create: return "Oluştur"
        case .edit: return "Düzenle"
        case .rename: return "Yeniden Adlandır"
        case .move: return "Klasöre Taşı"
        case .export: return "Dışarı Aktar"
        case .select: return "Seç"
        case .selectAll: return "Tümünü Seç"
        case .deselectAll: return "Seçimi Kaldır"
        case .searchPlaceholder: return "Kasa içinde ara..."
        case .favorites: return "Favoriler"
        case .allItems: return "Tümü"
        case .sortNewest: return "En Yeni"
        case .sortOldest: return "En Eski"
        case .sortNameAZ: return "İsim (A-Z)"

        case .tabDashboard: return "Merkez"
        case .tabPhotos: return "Fotoğraflar"
        case .tabVideos: return "Videolar"
        case .tabFiles: return "Belgeler"
        case .tabNotes: return "Notlar"

        case .onboardTitle1: return "Özel anların sadece sana ait."
        case .onboardSub1: return "Kişisel anılarınızı, hassas belgelerinizi ve özel notlarınızı meraklı gözlerden uzak, askeri düzeyde doğrulamalı şifreleme altında koruyun."
        case .onboardTitle2: return "Fotoğraflarını, videolarını ve belgelerini güvenli kasanda sakla."
        case .onboardSub2: return "Yüksek çözünürlüklü fotoğraflar, 4K videolar, PDF/Office belgeleri ve kontrol listeli notlar için tek bir şifreli dijital kasa."
        case .onboardTitle3: return "Face ID ve gelişmiş şifreleme ile kişisel gizliliğini koru."
        case .onboardSub3: return "Her dosya Apple CryptoKit AES-256-GCM ve benzersiz nonce değerleriyle şifrelenir; anahtarlarınız cihazın güvenli Keychain alanında korunur."
        case .onboardTitle4: return "Verilerin cihazında kalır. Harici sunuculara gönderilmez."
        case .onboardSub4: return "Hesap açma, e-posta veya bulut sunucusu yoktur. SecretBox tamamen çevrimdışı çalışır ve hiçbir verinizi cihaz dışına iletmez."
        case .onboardTitle5: return "Güvenli kasanı oluştur."
        case .onboardSub5: return "6-8 haneli ana kasa PIN kodunuzu belirleyin ve dilerseniz hızlı erişim için Face ID doğrulamasını etkinleştirin."
        case .onboardNext: return "Devam Et"
        case .onboardBack: return "Geri"
        case .onboardEnterPIN: return "6–8 Haneli PIN Oluştur"
        case .onboardConfirmPIN: return "PIN Kodunu Doğrula"
        case .onboardEnableFaceID: return "Face ID ile Hızlı Kilit Açma"
        case .onboardBackupAckTitle: return "Önemli Güvenlik Bilgilendirmesi"
        case .onboardBackupAckBody: return "Verileriniz yalnızca bu cihazda şifreli olarak saklanır ve hiçbir sunucuda kopyası yoktur. Uygulamayı silerseniz yerel dosyalar silinir; PIN veya yedek parolanızı unutursanız veriler kurtarılamaz. Düzenli şifreli yedek almanız önerilir."
        case .onboardAckToggle: return "Yerel depolama ve şifreli yedekleme kurallarını okudum, anladım."
        case .onboardCreateVaultCTA: return "Şifreli Kasayı Oluştur"

        case .lockVaultSecured: return "KASA KİLİTLİ"
        case .lockEnterPINPrompt: return "Kasa PIN kodunuzu girin"
        case .lockUnlockWithFaceID: return "Face ID ile Aç"
        case .lockCooldownTitle: return "Güvenlik Bekleme Süresi Aktif"
        case .lockScreenCaptureWarning: return "Ekran kaydı veya yansıtma algılandı. Gizliliğiniz için içerik maskelendi."

        case .dashControlCenter: return "Güvenlik Kontrol Merkezi"
        case .dashVaultUnlocked: return "AES-256-GCM Koruması Aktif"
        case .dashDecoyActiveBadge: return "Kasa Oturumu Aktif"
        case .dashLockNow: return "Kasayı Kilitle"
        case .dashPhotosCount: return "Fotoğraf"
        case .dashVideosCount: return "Video"
        case .dashDocsCount: return "Belge"
        case .dashNotesCount: return "Güvenli Not"
        case .dashStorageTitle: return "Yerel Şifreli Depolama"
        case .dashVaultUsed: return "Kasa Kullanımı"
        case .dashDeviceFree: return "Cihazda Boş Alan"
        case .dashQuickAdd: return "Hızlı Ekle"
        case .dashRecentItems: return "Son Şifrelenen Dosyalar"
        case .dashNoRecentItems: return "Henüz kasanıza dosya eklenmedi. Hızlı Ekle ile başlayın."
        case .dashCustomFolders: return "Özel Klasörler"
        case .dashNewFolder: return "Yeni Klasör"
        case .dashSecurityPosture: return "Doğrulanmış Güvenlik Durumu"
        case .dashFaceIDActive: return "Face ID Etkin"
        case .dashFaceIDInactive: return "Yalnızca PIN"
        case .dashAutoLockLabel: return "Otomatik Kilit"
        case .dashCaptureShieldOn: return "Ekran Kaydı Kalkanı Açık"
        case .dashLastBackup: return "Son Şifreli Yedek"
        case .dashNeverBackedUp: return "Henüz alınmadı"
        case .dashPremiumActive: return "Lifetime Premium Aktif"
        case .dashUpgradeBannerTitle: return "SecretBox Lifetime Premium"
        case .dashUpgradeBannerSub: return "Sınırsız kasa, alternatif kasa, hesap makinesi modu ve özel temaları tek ödemeyle açın."

        case .photosTitle: return "Gizli Fotoğraflar"
        case .photosAddFromLibrary: return "Galeriden Seç"
        case .photosTakeCamera: return "Kamerayla Çek"
        case .photosEmptyTitle: return "Fotoğraf Kasası Boş"
        case .photosEmptySub: return "Galerinizden çoklu fotoğraf aktarın veya doğrudan kamerayla şifreli çekim yapın."
        case .photosAskDeleteOriginalTitle: return "İçe Aktarma Tamamlandı"
        case .photosAskDeleteOriginalMessage: return "Fotoğraflarınız başarıyla şifrelenerek SecretBox kasasına kaydedildi. Orijinal kopyaları sistem Fotoğraflar arşivinden silmek ister misiniz?"
        case .photosDeleteOriginalConfirm: return "Orijinalleri Sistem Onayıyla Sil"
        case .photosKeepOriginal: return "Galeride Tut"
        case .photosSetAlbumCover: return "Albüm Kapağı Yap"
        case .photosExportSuccess: return "Seçilen öğeler dışarı aktarıma hazırlandı."

        case .videosTitle: return "Gizli Videolar"
        case .videosAddFromLibrary: return "Video İçe Aktar"
        case .videosEmptyTitle: return "Video Kasası Boş"
        case .videosEmptySub: return "Videolarınız 4 MB doğrulamalı parçalar halinde RAM'i yormadan şifrelenir ve geçici dosya bırakmadan oynatılır."
        case .videosPlaybackSpeed: return "Hız"

        case .docsTitle: return "Belgeler ve Dosyalar"
        case .docsImportFiles: return "Dosya Seç"
        case .docsEmptyTitle: return "Belge Kasası Boş"
        case .docsEmptySub: return "PDF, Word, Excel, PowerPoint, ZIP, TXT ve ses kayıtlarını dosya adları dahil şifreli saklayın."
        case .docsPreviewButton: return "Güvenli Önizleme"

        case .notesTitle: return "Güvenli Notlar"
        case .notesNewNote: return "Yeni Şifreli Not"
        case .notesEmptyTitle: return "Henüz Güvenli Not Yok"
        case .notesEmptySub: return "Parolalar, özel fikirler ve kontrol listeleri AES-256-GCM ile anında şifrelenerek saklanır."
        case .notesTitlePlaceholder: return "Not başlığı..."
        case .notesCategoryPlaceholder: return "Kategori (örn. Finans, Kişisel)"
        case .notesBodyPlaceholder: return "Şifreli not içeriğinizi yazın..."
        case .notesChecklistHeader: return "Kontrol Listesi"
        case .notesAddChecklistItem: return "Madde ekle..."
        case .notesPinnedSection: return "Sabitlenenler"
        case .notesAutoSavedEncrypted: return "Otomatik şifrelenerek kaydedildi"

        case .calcTitle: return "Hesap Makinesi"
        case .calcHistoryTitle: return "İşlem Geçmişi"
        case .calcNoHistory: return "Henüz hesaplama yapılmadı."
        case .calcClearHistory: return "Geçmişi Temizle"
        case .calcHintInstruction: return "Kasa doğrulama ekranına geçmek için üstteki kilit/başlık simgesine uzun basın veya '0000' yazıp '%' tuşuna dokunun."

        case .backupScreenTitle: return "Şifreli Yedekleme"
        case .backupCreateSection: return "Yeni Şifreli Yedek Oluştur (.sbxbackup)"
        case .backupRestoreSection: return "Şifreli Yedekten Geri Yükle"
        case .backupPasswordPlaceholder: return "Yedekleme parolası (en az 8 karakter)"
        case .backupConfirmPasswordPlaceholder: return "Yedekleme parolasını doğrulayın"
        case .backupExportCTA: return "Şifreli Yedek Dosyası Oluştur"
        case .backupSelectFileCTA: return ".sbxbackup Dosyası Seç ve Doğrula"
        case .backupRestoreCTA: return "Kasaya Güvenli Geri Yükle"
        case .backupCriticalWarningTitle: return "Sıfır Sunucu ve Kurtarma Uyarısı"
        case .backupCriticalWarningBody: return "ArdaCode hiçbir anahtarınızı veya parolanızı saklamaz ve gizli bir arka kapı bulunmaz. Uygulama silindiğinde cihazdaki yerel kasa verileri silinir. Yedek parolanızı unutursanız yedeğiniz kriptografik olarak açılamaz."
        case .backupSuccessMessage: return "Şifreli yedek başarıyla oluşturuldu. Dosyalar uygulamasına kaydedebilirsiniz."
        case .backupRestoreSuccessMessage: return "Yedek bütünlüğü doğrulandı ve kasaya güvenle aktarıldı."

        case .paywallHeadline: return "SecretBox Lifetime Premium"
        case .paywallSubheadline: return "Abonelik yok. Tek seferlik ödemeyle ömür boyu sınırsız kapasite ve gelişmiş gizlilik modülleri."
        case .paywallLifetimeBadge: return "ÖMÜR BOYU ERİŞİM"
        case .paywallOneTimePurchase: return "Tek Seferlik Satın Alma • Abonelik Yok"
        case .paywallFreeColumn: return "Ücretsiz"
        case .paywallProColumn: return "Premium"
        case .paywallFeaturePhotos: return "Şifreli Fotoğraf Kapasitesi"
        case .paywallFeatureVideos: return "Şifreli Video Kapasitesi"
        case .paywallFeatureDocsFoldersNotes: return "Belge, Klasör ve Notlar"
        case .paywallFeatureDecoy: return "Bağımsız Alternatif Kasa"
        case .paywallFeatureCalculator: return "Çalışan Hesap Makinesi Modu"
        case .paywallFeatureThemes: return "Özel Lüks Temalar ve Toplu Düzenleme"
        case .paywallFeatureEncryptionFree: return "AES-256-GCM, PIN, Face ID ve Yedekleme her sürümde ücretsizdir."
        case .paywallBuyCTA: return "Ömür Boyu Premium'u Aç"
        case .paywallRestoreCTA: return "Satın Alımları Geri Yükle"
        case .paywallPriceUnavailableOffline: return "Fiyat bilgisi için App Store bağlantısı bekleniyor"
        case .paywallPendingNotice: return "İşleminiz onay bekliyor (Satın Alma İzni). Onaylandığında otomatik etkinleşecektir."

        case .settingsTitle: return "Ayarlar"
        case .settingsSecuritySection: return "Kasa Güvenliği"
        case .settingsChangePIN: return "Kasa PIN Kodunu Değiştir"
        case .settingsFaceIDToggle: return "Face ID ile Kimlik Doğrulama"
        case .settingsAutoLock: return "Otomatik Kilitleme Süresi"
        case .settingsScreenShield: return "Ekran Kaydı ve Yansıtma Koruması"
        case .settingsStealthSection: return "Gelişmiş Gizlilik Modülleri"
        case .settingsDecoyVault: return "Alternatif Kasa (İkinci PIN)"
        case .settingsCalculatorMode: return "Hesap Makinesi Arayüz Modu"
        case .settingsCalcPinTriggerInfo: return "Etkinleştirildiğinde uygulama gerçek bir hesap makinesiyle açılır. Başlığa uzun basarak veya '0000%' girerek PIN/Face ID kasa doğrulama ekranına geçebilirsiniz."
        case .settingsAppearanceSection: return "Görünüm ve Deneyim"
        case .settingsThemePicker: return "Renk Teması"
        case .settingsAppearanceMode: return "Tema Görünümü"
        case .settingsLanguage: return "Uygulama Dili"
        case .settingsHaptics: return "Haptik Geri Bildirim"
        case .settingsDataSection: return "Depolama ve Yedekleme"
        case .settingsEncryptedBackup: return "Şifreli Yedekleme ve Geri Yükleme"
        case .settingsStorageManagement: return "Depolama Analizi"
        case .settingsPurgeTempCache: return "Geçici Önizleme Belleğini Temizle"
        case .settingsLegalSection: return "Yasal ve Uygulama Bilgileri"
        case .settingsPrivacyPolicy: return "Gizlilik Politikası"
        case .settingsTermsOfUse: return "Kullanım Koşulları"
        case .settingsAboutApp: return "SecretBox Hakkında"
        case .settingsDangerZone: return "Tehlikeli Bölge"
        case .settingsWipeAllVaultData: return "Tüm Kasa Verilerini Kalıcı Olarak Sil"
        case .settingsWipeConfirmPrompt: return "Bu işlem geri alınamaz. Devam etmek için mevcut kasa PIN kodunuzu girin."

        case .autoLockImmediate: return "Anında"
        case .autoLock30s: return "30 Saniye"
        case .autoLock1m: return "1 Dakika"
        case .autoLock5m: return "5 Dakika"
        case .autoLock15m: return "15 Dakika"

        case .quotaLimitReachedPrompt: return "Ücretsiz sürüm limitine ulaştınız. Sınırsız şifreli depolama için Lifetime Premium'a yükseltin."
        }
    }

    public var en: String {
        switch self {
        case .appName: return "SecretBox"
        case .appSubtitle: return "Private Photo & File Vault"
        case .brandFooter: return "ArdaCode Security Architecture • 100% Offline"
        case .cancel: return "Cancel"
        case .save: return "Save"
        case .done: return "Done"
        case .delete: return "Delete"
        case .confirm: return "Confirm"
        case .close: return "Close"
        case .create: return "Create"
        case .edit: return "Edit"
        case .rename: return "Rename"
        case .move: return "Move to Folder"
        case .export: return "Export"
        case .select: return "Select"
        case .selectAll: return "Select All"
        case .deselectAll: return "Deselect All"
        case .searchPlaceholder: return "Search inside vault..."
        case .favorites: return "Favorites"
        case .allItems: return "All"
        case .sortNewest: return "Newest"
        case .sortOldest: return "Oldest"
        case .sortNameAZ: return "Name (A-Z)"

        case .tabDashboard: return "Center"
        case .tabPhotos: return "Photos"
        case .tabVideos: return "Videos"
        case .tabFiles: return "Files"
        case .tabNotes: return "Notes"

        case .onboardTitle1: return "Your private moments belong only to you."
        case .onboardSub1: return "Safeguard personal memories, confidential documents, and private notes under authenticated AES-256-GCM encryption."
        case .onboardTitle2: return "Store your photos, videos, and documents in your secure vault."
        case .onboardSub2: return "One unified encrypted digital vault for high-resolution photos, 4K videos, PDF/Office files, and rich checklist notes."
        case .onboardTitle3: return "Protect your personal privacy with Face ID and advanced encryption."
        case .onboardSub3: return "Every file is sealed with Apple CryptoKit AES-256-GCM and unique random nonces while keys stay inside hardware-protected Keychain."
        case .onboardTitle4: return "Your data stays on your device. Never sent to external servers."
        case .onboardSub4: return "Zero accounts, zero emails, and zero cloud servers. SecretBox works completely offline and never transmits your files anywhere."
        case .onboardTitle5: return "Create your secure vault."
        case .onboardSub5: return "Set your 6–8 digit master PIN code and optionally enable Face ID for instant biometric access."
        case .onboardNext: return "Continue"
        case .onboardBack: return "Back"
        case .onboardEnterPIN: return "Create 6–8 Digit PIN"
        case .onboardConfirmPIN: return "Confirm PIN Code"
        case .onboardEnableFaceID: return "Quick Unlock with Face ID"
        case .onboardBackupAckTitle: return "Important Data Custody Notice"
        case .onboardBackupAckBody: return "Your files are stored strictly encrypted on this device with no cloud copy. Deleting the app removes local vault data, and forgotten PINs or backup passwords cannot be recovered. Regular encrypted backups are recommended."
        case .onboardAckToggle: return "I understand the local storage and encrypted backup policy."
        case .onboardCreateVaultCTA: return "Initialize Encrypted Vault"

        case .lockVaultSecured: return "VAULT LOCKED"
        case .lockEnterPINPrompt: return "Enter your vault PIN code"
        case .lockUnlockWithFaceID: return "Unlock with Face ID"
        case .lockCooldownTitle: return "Security Cooldown Active"
        case .lockScreenCaptureWarning: return "Screen recording or mirroring detected. Vault contents are masked for privacy."

        case .dashControlCenter: return "Security Control Center"
        case .dashVaultUnlocked: return "AES-256-GCM Protection Active"
        case .dashDecoyActiveBadge: return "Vault Session Active"
        case .dashLockNow: return "Lock Vault"
        case .dashPhotosCount: return "Photos"
        case .dashVideosCount: return "Videos"
        case .dashDocsCount: return "Documents"
        case .dashNotesCount: return "Secure Notes"
        case .dashStorageTitle: return "Local Encrypted Storage"
        case .dashVaultUsed: return "Vault Used"
        case .dashDeviceFree: return "Device Free"
        case .dashQuickAdd: return "Quick Add"
        case .dashRecentItems: return "Recently Encrypted Files"
        case .dashNoRecentItems: return "No encrypted files yet. Tap Quick Add to secure your first item."
        case .dashCustomFolders: return "Custom Folders"
        case .dashNewFolder: return "New Folder"
        case .dashSecurityPosture: return "Verified Security Posture"
        case .dashFaceIDActive: return "Face ID Enabled"
        case .dashFaceIDInactive: return "PIN Only"
        case .dashAutoLockLabel: return "Auto-Lock"
        case .dashCaptureShieldOn: return "Capture Shield Active"
        case .dashLastBackup: return "Last Encrypted Backup"
        case .dashNeverBackedUp: return "None yet"
        case .dashPremiumActive: return "Lifetime Premium Active"
        case .dashUpgradeBannerTitle: return "SecretBox Lifetime Premium"
        case .dashUpgradeBannerSub: return "Unlock unlimited storage, alternative vault, calculator mode, and luxury themes forever."

        case .photosTitle: return "Private Photos"
        case .photosAddFromLibrary: return "Select Photos"
        case .photosTakeCamera: return "Camera Capture"
        case .photosEmptyTitle: return "Photo Vault Is Empty"
        case .photosEmptySub: return "Import multiple photos from your library or capture directly into encrypted storage."
        case .photosAskDeleteOriginalTitle: return "Import Verified & Complete"
        case .photosAskDeleteOriginalMessage: return "Your photos have been encrypted and saved inside SecretBox. Would you like to delete the originals from Apple Photos?"
        case .photosDeleteOriginalConfirm: return "Delete Originals via iOS Prompt"
        case .photosKeepOriginal: return "Keep in Photos"
        case .photosSetAlbumCover: return "Set as Album Cover"
        case .photosExportSuccess: return "Selected items prepared for export."

        case .videosTitle: return "Private Videos"
        case .videosAddFromLibrary: return "Import Videos"
        case .videosEmptyTitle: return "Video Vault Is Empty"
        case .videosEmptySub: return "Videos are encrypted in memory-safe 4 MB authenticated chunks and streamed without leaving temp files."
        case .videosPlaybackSpeed: return "Speed"

        case .docsTitle: return "Documents & Files"
        case .docsImportFiles: return "Import Files"
        case .docsEmptyTitle: return "Document Vault Is Empty"
        case .docsEmptySub: return "Secure PDF, Word, Excel, PowerPoint, ZIP, TXT, and audio recordings with encrypted filenames."
        case .docsPreviewButton: return "Secure Preview"

        case .notesTitle: return "Secure Notes"
        case .notesNewNote: return "New Encrypted Note"
        case .notesEmptyTitle: return "No Secure Notes Yet"
        case .notesEmptySub: return "Credentials, private thoughts, and checklists are auto-saved directly as AES-256-GCM ciphertext."
        case .notesTitlePlaceholder: return "Note title..."
        case .notesCategoryPlaceholder: return "Category (e.g. Finance, Personal)"
        case .notesBodyPlaceholder: return "Write your encrypted note..."
        case .notesChecklistHeader: return "Checklist"
        case .notesAddChecklistItem: return "Add checklist item..."
        case .notesPinnedSection: return "Pinned"
        case .notesAutoSavedEncrypted: return "Auto-saved with encryption"

        case .calcTitle: return "Calculator"
        case .calcHistoryTitle: return "Calculation History"
        case .calcNoHistory: return "No calculations yet."
        case .calcClearHistory: return "Clear History"
        case .calcHintInstruction: return "Long-press the top header emblem or enter '0000' then press '%' to open the Vault Authentication screen."

        case .backupScreenTitle: return "Encrypted Backup"
        case .backupCreateSection: return "Create Encrypted Backup (.sbxbackup)"
        case .backupRestoreSection: return "Restore from Encrypted Backup"
        case .backupPasswordPlaceholder: return "Backup password (min. 8 characters)"
        case .backupConfirmPasswordPlaceholder: return "Confirm backup password"
        case .backupExportCTA: return "Generate Encrypted Backup"
        case .backupSelectFileCTA: return "Select & Verify .sbxbackup File"
        case .backupRestoreCTA: return "Restore Safely into Vault"
        case .backupCriticalWarningTitle: return "Zero-Server & Recovery Warning"
        case .backupCriticalWarningBody: return "ArdaCode never stores your keys or passwords and there is no master backdoor. Deleting SecretBox deletes local vault files. If you forget your backup password, the archive cannot be decrypted."
        case .backupSuccessMessage: return "Encrypted backup created successfully. Save it to Files or your preferred storage."
        case .backupRestoreSuccessMessage: return "Backup integrity verified and restored cleanly into your vault."

        case .paywallHeadline: return "SecretBox Lifetime Premium"
        case .paywallSubheadline: return "No subscriptions. One-time purchase unlocks unlimited encrypted capacity and advanced privacy modules forever."
        case .paywallLifetimeBadge: return "LIFETIME ACCESS"
        case .paywallOneTimePurchase: return "One-Time Purchase • No Subscription"
        case .paywallFreeColumn: return "Free"
        case .paywallProColumn: return "Premium"
        case .paywallFeaturePhotos: return "Encrypted Photo Capacity"
        case .paywallFeatureVideos: return "Encrypted Video Capacity"
        case .paywallFeatureDocsFoldersNotes: return "Documents, Folders & Notes"
        case .paywallFeatureDecoy: return "Isolated Alternative Vault"
        case .paywallFeatureCalculator: return "Functional Calculator Mode"
        case .paywallFeatureThemes: return "Luxury Themes & Batch Organization"
        case .paywallFeatureEncryptionFree: return "AES-256-GCM encryption, PIN, Face ID, and Encrypted Backup are free forever."
        case .paywallBuyCTA: return "Unlock Lifetime Premium"
        case .paywallRestoreCTA: return "Restore Purchases"
        case .paywallPriceUnavailableOffline: return "Connect to App Store to load live regional price"
        case .paywallPendingNotice: return "Your purchase is pending approval (Ask to Buy) and will unlock automatically once approved."

        case .settingsTitle: return "Settings"
        case .settingsSecuritySection: return "Vault Security"
        case .settingsChangePIN: return "Change Vault PIN"
        case .settingsFaceIDToggle: return "Face ID Authentication"
        case .settingsAutoLock: return "Auto-Lock Timeout"
        case .settingsScreenShield: return "Screen Recording & Mirroring Shield"
        case .settingsStealthSection: return "Advanced Privacy Modules"
        case .settingsDecoyVault: return "Alternative Vault (Second PIN)"
        case .settingsCalculatorMode: return "Calculator Interface Mode"
        case .settingsCalcPinTriggerInfo: return "When enabled, SecretBox opens into a genuine calculator. Long-press the header title or enter '0000%' to proceed to PIN/Face ID authentication."
        case .settingsAppearanceSection: return "Appearance & Experience"
        case .settingsThemePicker: return "Accent Theme"
        case .settingsAppearanceMode: return "Color Scheme"
        case .settingsLanguage: return "App Language"
        case .settingsHaptics: return "Haptic Feedback"
        case .settingsDataSection: return "Storage & Backup"
        case .settingsEncryptedBackup: return "Encrypted Backup & Restore"
        case .settingsStorageManagement: return "Storage Breakdown"
        case .settingsPurgeTempCache: return "Scrub Ephemeral Preview Workspace"
        case .settingsLegalSection: return "Legal & About"
        case .settingsPrivacyPolicy: return "Privacy Policy"
        case .settingsTermsOfUse: return "Terms of Use"
        case .settingsAboutApp: return "About SecretBox"
        case .settingsDangerZone: return "Danger Zone"
        case .settingsWipeAllVaultData: return "Permanently Delete All Vault Data"
        case .settingsWipeConfirmPrompt: return "This action is irreversible. Enter your active vault PIN to confirm complete deletion."

        case .autoLockImmediate: return "Immediately"
        case .autoLock30s: return "30 Seconds"
        case .autoLock1m: return "1 Minute"
        case .autoLock5m: return "5 Minutes"
        case .autoLock15m: return "15 Minutes"

        case .quotaLimitReachedPrompt: return "You reached the free tier limit. Upgrade to Lifetime Premium for unlimited encrypted storage."
        }
    }
}
