# Gizlilik Politikası / Privacy Policy — SecretBox

**Yürürlük Tarihi / Effective Date:** 5 Aralık 2026  
**Geliştirici / Developer:** ArdaCode  
**Uygulama / Application:** SecretBox – Private Photo & File Vault (`com.ardacode.secretbox`)

---

## TÜRKÇE

### 1. Genel Bakış ve Sıfır Veri Toplama Taahhüdü
ArdaCode tarafından geliştirilen **SecretBox**, tamamen cihaz üzerinde çalışan çevrimdışı bir dijital kasa uygulamasıdır. SecretBox:
- Kullanıcı hesabı, ad-soyad, e-posta adresi veya telefon numarası **istemez**.
- Fotoğraflarınızı, videolarınızı, belgelerinizi, ses kayıtlarınızı, güvenli notlarınızı, PIN kodlarınızı veya yedekleme parolalarınızı hiçbir sunucuya **göndermez, toplamaz, işlemez ve paylaşmaz**.
- Üçüncü taraf reklam ağı, kullanıcı takip (tracking) SDK'sı veya davranışsal analitik servisi **kullanmaz**.

### 2. Cihaz İçi Şifreleme ve Biyometrik Doğrulama
- Uygulamaya eklediğiniz tüm dosyalar ve dosya üst verileri (dosya adları, klasör adları ve not içerikleri dahil) cihazınızda **Apple CryptoKit AES-256-GCM** standardı ile şifrelenir.
- Şifreleme anahtarları yalnızca bu cihaza özgü **Apple Keychain (`WhenUnlockedThisDeviceOnly`)** alanında korunur.
- Face ID ile kilit açma özelliği isteğe bağlıdır ve tamamen Apple'ın **LocalAuthentication** sistem çerçevesi tarafından yürütülür. SecretBox yüz verilerinize veya biyometrik şablonlarınıza hiçbir zaman erişemez.

### 3. Kamera, Fotoğraf Arşivi ve Dosya Erişimi İzinleri
- **Fotoğraflar İzni:** Yalnızca kasanıza aktarmak üzere seçtiğiniz medya öğelerini okumak veya kendi açık onayınızla dışarı aktarmak için kullanılır. İçe aktarma tamamlandıktan sonra orijinal fotoğraflar asla kendiliğinden silinmez; silme işlemi yalnızca sizin talebiniz ve iOS sistem onayıyla gerçekleşir.
- **Kamera İzni:** Yalnızca uygulama içinden doğrudan şifreli fotoğraf çekmek istediğinizde kullanılır.
- **Dosyalar Erişimi:** Yalnızca seçtiğiniz belgeleri içe aktarmak ve `.sbxbackup` şifreli yedek dosyalarını tercih ettiğiniz konuma kaydetmek için kullanılır.

### 4. Uygulama İçi Satın Alımlar (StoreKit 2)
Lifetime Premium (`com.ardacode.secretbox.lifetime`) satın alma ve geri yükleme işlemleri doğrudan **Apple App Store (StoreKit 2)** tarafından yürütülür. ArdaCode kredi kartı veya fatura bilgilerinize erişmez.

### 5. Veri Saklama, Yedekleme ve Silme Sorumluluğu
Tüm veriler yalnızca cihazınızda tutulduğu için:
- Uygulamayı cihazınızdan sildiğinizde yerel şifreli kasa dosyaları da silinir.
- PIN kodunuzu veya `.sbxbackup` yedek parolanızı unutmanız halinde ArdaCode'un verilerinizi kurtarması teknik olarak imkânsızdır (arka kapı veya ana parola yoktur).
- Ayarlar > *Tüm Kasa Verilerini Kalıcı Olarak Sil* seçeneği ile tüm şifreli dosyalarınızı ve Keychain anahtarlarınızı istediğiniz an silebilirsiniz.

### 6. İletişim
Gizlilik politikamızla ilgili sorularınız için: `privacy@ardacode.com`

---

## ENGLISH

### 1. Overview & Zero Data Collection Commitment
**SecretBox**, developed by **ArdaCode**, is an offline, on-device cryptographic digital vault. SecretBox:
- Requires **no user account, name, email address, or phone number**.
- **Never collects, uploads, transmits, analyzes, or shares** your photos, videos, documents, audio files, secure notes, PIN codes, or backup passwords with any external server or third party.
- Contains **zero third-party advertising SDKs, cross-app trackers, or telemetry frameworks**.

### 2. Local Encryption & Biometric Authentication
- All imported files and sensitive metadata (including filenames, folder names, and secure notes) are encrypted locally on your iPhone or iPad using **Apple CryptoKit AES-256-GCM**.
- Cryptographic keys are stored exclusively inside device-bound **Apple Keychain (`WhenUnlockedThisDeviceOnly`)**.
- Optional Face ID authentication is performed strictly by iOS **LocalAuthentication**; SecretBox never receives or stores biometric data.

### 3. Device Permissions
- **Photo Library:** Used strictly to encrypt media you explicitly pick and, only if you confirm iOS's native prompt after verified import, delete original copies or export decrypted items.
- **Camera:** Used strictly when you capture a photo directly into your encrypted vault.
- **Files:** Used strictly to import selected documents and export/restore `.sbxbackup` encrypted archives.

### 4. In-App Purchases
Purchases and restores for **SecretBox Lifetime Premium (`com.ardacode.secretbox.lifetime`)** are processed solely by Apple via **StoreKit 2**. ArdaCode never sees or stores your payment details.

### 5. Data Retention, Backups & User Custody
Because no cloud server holds copies of your vault:
- Uninstalling SecretBox deletes all local encrypted vault data on that device.
- Forgotten PIN codes or forgotten `.sbxbackup` passwords cannot be reset or recovered by ArdaCode (there is no master key or backdoor).
- You can permanently erase all vault files and Keychain credentials at any time from Settings > *Permanently Delete All Vault Data*.

### 6. Contact
For privacy inquiries: `privacy@ardacode.com`
