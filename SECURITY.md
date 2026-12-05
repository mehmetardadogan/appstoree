# SecretBox Güvenlik Mimarisi (`SECURITY.md`)

Bu belge, **SecretBox (`com.ardacode.secretbox`)** uygulamasının kriptografik tasarımını, tehdit modelini, anahtar yaşam döngüsünü, PIN/Face ID doğrulama yapısını, veri koruma sınırlarını ve bilinen işletim sistemi kısıtlarını şeffaf biçimde açıklar.

---

## 1. Tehdit Modeli (Threat Model)

### Korunan Varlıklar
- İçe aktarılan fotoğraflar, videolar, belgeler ve ses kayıtlarının ham içerikleri
- Küçük resimler (thumbnails)
- Dosya adları, uzantılar, MIME türleri, çözünürlük/süre bilgileri ve klasör isimleri
- Güvenli not başlıkları, gövde metinleri, kategorileri ve kontrol listesi maddeleri
- Kasa şifreleme anahtarları (`VMK`) ve PIN doğrulama zarfı

### Hedeflenen Tehdit Aktörleri
1. **Fiziksel Cihaz Erişimi (Kilitli Uygulama):** Cihaz kilidi açıkken telefonu eline alan yetkisiz kişilerin PIN veya Face ID olmadan kasaya erişmeye çalışması.
2. **Dosya Sistemi / Yedek İncelemesi:** Uygulama dizinlerinin veya dışarı aktarılan `.sbxbackup` arşivlerinin harici araçlarla okunması ya da değiştirilmesi.
3. **Omuz Üstü Gözlem & Ekran Yansıtma:** Uygulama değiştiricide (App Switcher) ekran görüntüsü önizlemesi oluşması veya AirPlay/ekran kaydı sırasında kasa içeriğinin görünmesi.
4. **Zorlayıcı Sosyal Ortamlar:** İsteğe bağlı Alternatif Kasa (Decoy Vault) ve Hesap Makinesi arayüzü ile temel mahremiyet katmanı.

### Kapsam Dışı (Out-of-Scope) Tehditler
- **Jailbreak Yapılmış veya Çekirdek (Kernel) Düzeyinde Ele Geçirilmiş Cihazlar:** İşletim sistemi çekirdeği ele geçirildiyse çalışma zamanında (kasa açıkken) RAM okuma saldırıları Apple'ın uygulama sanal alanı (sandbox) sınırlarının dışındadır.
- **Donanımsal Ekran Görüntüsü Engelleme Yanılsaması:** iOS işletim sistemi, üçüncü taraf uygulamalara sistem ekran görüntüsü alma işlevini %100 engelleme yetkisi vermez. SecretBox bu konuda yanıltıcı iddiada bulunmaz; bunun yerine resmi `UIScreen.capturedDidChangeNotification` (ekran kaydı/yansıtma kalkanı), `scenePhase` gizlilik perdesi ve `userDidTakeScreenshotNotification` izlemesini kullanır.

---

## 2. Kriptografik Mimari ve Anahtar Yaşam Döngüsü

SecretBox hiçbir özel/ev yapımı şifreleme algoritması kullanmaz; yalnızca **Apple CryptoKit** ve **Apple CommonCrypto / Security** standartlarını uygular.

### 2.1 Anahtar Hiyerarşisi
1. **PIN Girişi ve Anahtar Türetme (`PBKDF2-HMAC-SHA256`):**
   - Kasa oluşturulurken `SecRandomCopyBytes` ile **32 baytlık kriptografik rastgele salt** üretilir.
   - Kullanıcının 6–8 haneli PIN kodu ve bu salt, **310.000 iterasyonlu `PBKDF2-HMAC-SHA256`** fonksiyonundan geçirilerek 256-bit **Key Encryption Key (`KEK`)** türetilir.
2. **Rastgele Kasa Ana Anahtarı (`Vault Master Key - VMK`):**
   - Dosyalar doğrudan PIN'den türetilen anahtarla şifrelenmez; bunun yerine CSPRNG ile üretilen bağımsız 256-bit `VMK` kullanılır.
   - `VMK`, `KEK` kullanılarak `AES-256-GCM` ve bağlam doğrulama verisi (`AAD = com.ardacode.secretbox.vmk.<scope>.<partitionID>`) ile sarmalanır (`WrappedVaultCredential`) ve Keychain'de saklanır.
   - **Avantajı:** Kullanıcı PIN kodunu değiştirdiğinde gigabaytlarca videonun yeniden şifrelenmesine gerek kalmaz; yalnızca 32 baytlık `VMK` yeni rastgele salt ve yeni `KEK` ile yeniden sarmalanır.
3. **Alt Anahtar İzolasyonu (`HKDF-SHA256`):**
   - Oturum açıldığında `VMK` üzerinden `HKDF<SHA256>` ile dört bağımsız 256-bit alt anahtar türetilir:
     - `fileKey` (`sbx.v1.file-encryption`) — Dosya ve video parçaları
     - `metadataKey` (`sbx.v1.metadata-encryption`) — Dosya/klasör üst verileri
     - `thumbnailKey` (`sbx.v1.thumbnail-encryption`) — Küçük resimler
     - `noteKey` (`sbx.v1.secure-note-encryption`) — Güvenli not içerikleri
   - Kasa kilitlendiği anda (`lockVault()`) oturum nesnesi ve tüm türetilmiş anahtarlar RAM referanslarından düşürülür; çözülmüş küçük resim önbelleği (`NSCache`) boşaltılır.

### 2.2 Parçalı Kimlik Doğrulamalı Akış Formatı (`SBX1`)
Büyük videoların tamamını RAM'e yüklememek için tüm dosyalar **4 MB (`4.194.304` bayt)** düz metin bloklarına bölünerek `SBX1` kapsayıcısında saklanır:
- **48 Bayt Sabit Başlık:** `"SBX1"` sihirli dizisi, sürüm (`1`), parça boyutu, toplam düz metin uzunluğu, toplam parça sayısı ve 16 bayt dosya `UUID` değeri.
- **Her Parça İçin:**
  - Taze üretilmiş kriptografik rastgele **96-bit (12 bayt) `AES.GCM.Nonce`**
  - Bağlamsal `AAD`: `"SBX1-CHUNK" || fileUUID || partitionID || chunkIndex (UInt64 LE) || isFinalChunkFlag (0x01/0x00)`
  - **128-bit (16 bayt) GCM doğrulama etiketi (tag)**
- Bu `AAD` yapısı; parçaların sırasının değiştirilmesini (reordering), son parçanın kesilmesini (truncation) veya başka bir dosyadan parça eklenmesini (splicing) matematiksel olarak engeller.
- Ayrıca tüm şifreli dosyanın **SHA-256** özeti hesaplanarak bütünlük doğrulamasında kullanılır.

---

## 3. PIN Doğrulama, Face ID ve Kademeli Bekleme Süresi

- **Düz Metin PIN Yasağı:** PIN değeri hiçbir zaman düz metin veya tersinir biçimde saklanmaz. Doğrulama, `WrappedVaultCredential` üzerindeki `AES-256-GCM` kimlik doğrulama etiketinin açılıp açılamamasıyla gerçekleşir.
- **Face ID (`LocalAuthentication` + Donanım Keychain):** Face ID etkinleştirildiğinde Ana Kasa `VMK` kopyası `SecAccessControlCreateWithFlags(..., kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet)` politikasıyla Keychain'e kaydedilir. Cihazdaki biyometrik kayıt değişirse (`biometryCurrentSet`) anahtar geçersiz kılınır ve PIN gerekir.
- **Kalıcı Kademeli Bekleme Süresi (Progressive Backoff):**
  - Yanlış PIN sayacı Keychain üzerinde kalıcı olarak tutulur; uygulamayı kapatıp açmak süreyi sıfırlamaz:
    - 1–4. hata: Bekleme yok
    - 5. hata: **30 saniye**
    - 6. hata: **60 saniye**
    - 7. hata: **5 dakika**
    - 8. hata: **15 dakika**
    - 9 ve üzeri her hata: **60 dakika**
  - **Veri Koruma Garantisi:** Yanlış PIN denemelerinde kullanıcının dosyaları **asla otomatik olarak silinmez**.

---

## 4. Alternatif Kasa (Decoy Vault) İzolasyonu ve Sınırları

- Alternatif kasa kendi rastgele `partitionID`, `pbkdf2Salt` ve `VMK` değerlerine sahiptir.
- Alternatif PIN ile giriş yapıldığında Ana Kasa'nın `VMK` anahtarı çözülemez ve Ana Kasa dosyaları belleğe yüklenmez.
- **Dürüst Güvenlik Sınırı:** Adli bilişim düzeyinde dosya sistemi incelendiğinde cihazda iki ayrı şifreli bölüm (`Partitions/<id1>` ve `Partitions/<id2>`) bulunduğu görülebilir; ancak Ana PIN bilinmeden Ana Kasa bölümünün içeriği, dosya adları veya türleri çözülemez.

---

## 5. Dosya Koruması, Geçici Bellek ve Log Disiplini

- Tüm kasa dizinleri `FileProtectionType.completeUnlessOpen` ve `isExcludedFromBackup = true` öznitelikleriyle yapılandırılır.
- Şifreli videolar `AVAssetResourceLoaderDelegate` (`sbxstream://`) üzerinden doğrudan RAM içinde parça parça çözülerek oynatılır; diskte geçici video dosyası oluşturulmaz.
- Yalnızca `QLPreviewController` (belge önizleme) ve kullanıcı onaylı dışarı aktarma (`UIActivityViewController`) için oluşturulan geçici dosyalar `FileProtectionType.complete` ile korunur ve ekran kapandığında, kasa kilitlendiğinde, arka plana geçildiğinde ve uygulama açılışında **sıfır baytlarla üzerine yazılarak (`zero-fill`)** silinir (`SecureTempWorkspace`).
- `SafeLogger` yalnızca statik olay kodlarını (`StaticString`) kabul eder; dosya adı, PIN, parola veya not metni parametre olarak verilemez.

---

## 6. Şifreleme İhracat Uygunluğu (`ITSAppUsesNonExemptEncryption`)

SecretBox; özel/tescilli algoritma veya üçüncü taraf kriptografi kütüphanesi (OpenSSL vb.) içermez ve ağ üzerinden uçtan uca şifreli mesajlaşma/VPN sunmaz. Yalnızca işletim sisteminin yerleşik `Apple CryptoKit` ve `CommonCrypto` API'lerini **cihaz üzerindeki yerel verileri ve kullanıcı yedeklerini korumak** amacıyla kullandığından `Info.plist` içerisinde `ITSAppUsesNonExemptEncryption = false` olarak yapılandırılmıştır.
