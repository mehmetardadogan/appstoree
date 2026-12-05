# Test ve Kalite Kontrol Raporu (`TEST_REPORT.md`)

**Proje:** SecretBox (`com.ardacode.secretbox`)  
**Ortam Durumu:** Geliştirme Windows ortamında gerçekleştirilmiştir (`swift` ve `xcodebuild` Windows üzerinde kurulu değildir).  
**Dürüst Doğrulama Beyanı:** Yerel Windows ortamında gerçek macOS/Xcode derlemesi veya iOS Simülatör koşumu **yapılmamıştır** ve yapılmış gibi gösterilmemiştir. Aşağıda Windows üzerinde gerçekleştirilen otomatik statik doğrulamalar ile macOS/Codemagic CI üzerinde koşacak XCTest/UI test kapsamı ayrı ayrı raporlanmıştır.

---

## 1. Windows Ortamında Gerçekleştirilen Doğrulamalar

`scripts/verify_project_integrity.js` denetim betiği ile tüm proje üzerinde aşağıdaki kontroller çalıştırılmış ve doğrulanmıştır:
1. **Kaynak Kod Tamlığı ve Sıfır Placeholder Denetimi:** 31 Swift dosyasının tamamında (`29` uygulama modülü + `1` birim test paketi + `1` UI test paketi) `TODO`, `FIXME`, `fatalError("Not implemented")` veya sahte veri üreten şablon kalıntısı bulunmadığı doğrulandı.
2. **Sözdizimsel Parantez/Blok Dengesi ve Modül Tutarlılığı:** Tüm Swift dosyalarında süslü parantez, normal parantez ve köşeli parantez dengesi; `@main` giriş noktası tekilliği ve çerçeve (`CryptoKit`, `CommonCrypto`, `Security`, `LocalAuthentication`, `SwiftData`, `StoreKit`, `AVKit`, `PhotosUI`, `QuickLook`) import uyumluluğu denetlendi.
3. **JSON ve Katalog Doğrulaması:** `Assets.xcassets/Contents.json`, `AppIcon.appiconset/Contents.json`, `AccentColor.colorset/Contents.json`, `Localizable.xcstrings`, `InfoPlist.xcstrings` ve `SecretBoxProducts.storekit` dosyalarının geçerli JSON yapısında olduğu ve hem `tr` hem `en` çevirilerini eksiksiz barındırdığı doğrulandı.
4. **Uygulama İkonu Teknik Denetimi:** `AppIcon-1024.png` dosyasının tam `1024x1024` piksel çözünürlükte ve alfa kanalsız (`Format24bppRgb` — Apple App Store zorunluluğu) geçerli bir PNG olduğu doğrulandı.
5. **XML/Plist ve Privacy Manifest Denetimi:** `Info.plist`, `PrivacyInfo.xcprivacy` ve `SecretBox.xcscheme` dosyalarının geçerli XML yapısında olduğu; tüm izin açıklamalarının ve Required Reason API kodlarının (`CA92.1`, `E174.1`, `B728.1`, `C617.1`, `DDA9.1`) tanımlandığı doğrulandı.
6. **Xcode Proje (`project.pbxproj`) Çapraz Referans Denetimi:** Diskteki tüm Swift kaynak dosyalarının ve kaynakların `SecretBox.xcodeproj/project.pbxproj` içinde eksiksiz referanslandığı ve kırık dosya yolu bulunmadığı doğrulandı.
7. **Sır / Anahtar Sızıntısı Taraması:** Kaynak kod içinde sabitlenmiş fiyat metni, `.p8` özel anahtarı, API anahtarı veya sertifika bulunmadığı doğrulandı.

---

## 2. Yazılan XCTest & XCUITest Senaryoları (macOS / Codemagic CI İçin Hazır)

### `SecretBoxTests/SecretBoxSecurityAndVaultTests.swift`
| Test Metodu | Kapsanan Senaryolar |
|---|---|
| `testCorrectAndIncorrectPINWithProgressiveBackoff` | Doğru/yanlış PIN, 5. hatada 30 sn bekleme süresi, bekleme sırasında kilit engeli, süre dolunca başarılı açılış, yanlış PIN'de dosya silinmemesi |
| `testBiometricUnlockSuccessAndFailure` | Mock `LAContext` ile Face ID başarılı açılış ve başarısız biyometrik denemede kasanın kilitli kalması |
| `testAES256GCMSealOpenUniqueNoncesAndWrongKey` | AES-256-GCM şifreleme/çözme, aynı düz metinde benzersiz rastgele nonce üretimi, yanlış anahtar ve değiştirilmiş `AAD` reddi |
| `testLargeMultiChunkVideoStreamAndCorruptionDetection` | 9.5 MB çok parçalı (`SBX1`) video akışı şifreleme, 4 MB parça sınırını aşan rastgele erişimli (`decryptPlaintextRange`) bellek dostu okuma, bozulmuş bayt tespiti |
| `testAtomicImportZeroPlaintextSwiftDataDiskFullAndCrashCleanup` | Atomik dosya içe aktarma, SwiftData ham kayıtlarında dosya adı ve not metninin düz metin bulunmaması, yetersiz disk alanı (`insufficientDiskSpace`) koruması, ani kapanma sonrası `staging/` temizliği |
| `testBackgroundAutoLockPolicyImmediateAndTimed` | Anında (`0 sn`) ve süreli (`60 sn`) arka plan otomatik kilitleme mantığı |
| `testDecoyVaultCryptographicAndPartitionIsolation` | Ana kasa ve alternatif kasa arasında bağımsız bölüm (`partitionID`), bağımsız anahtar ve tam veri izolasyonu |
| `testEncryptedBackupRestoreWrongPasswordAndTamperResistance` | `.sbxbackup` oluşturma, farklı anahtarlı yeni kasaya geri yükleme, yanlış yedek parolası reddi ve bozulmuş `HMAC` arşiv reddi |
| `testStoreKitPurchaseRestoreOfflineAndFreeLimits` | Ücretsiz sürüm limitleri (`50` fotoğraf, `5` video, `2` klasör), StoreKit 2 satın alma, çevrimdışı yetki önbelleği ve iade (`revocation`) durumunda yetkinin geri alınması |
| `testLocalizationCalculatorAndZeroSensitiveLogs` | Türkçe/İngilizce metin doğrulaması, Hesap Makinesi motoru işlemleri + güvenli geçiş kodu, `SafeLogger` denetim tamponunda PIN ve dosya adı sızıntısı olmaması |

### `SecretBoxUITests/SecretBoxUITests.swift`
| Test Metodu | Kapsanan Senaryolar |
|---|---|
| `testOnboardingVaultCreationLockAndDashboardFlow` | Açılış animasyonu geçişi, 5 adımlı onboarding, PIN oluşturma ve onaylama, veri sorumluluğu onayı, Güvenlik Kontrol Merkezi açılışı, kasayı kilitleme ve tuş takımıyla yeniden açma |

---

## 3. Henüz Doğrulanmamış (macOS Gerektiren) Adımlar

1. `codemagic.yaml` içindeki `secretbox-simulator-ci` iş akışının gerçek macOS / Xcode 26 ortamında çalıştırılarak derleme ve XCTest sonuç paketinin (`TestResults.xcresult`) alınması.
2. Gerçek iPhone (Face ID donanımı, kamera çekimi, `PHPhotoLibrary` sistem silme onayı ve haptik motoru) ile iPad ekran yerleşimlerinin TestFlight üzerinden fiziksel cihazda doğrulanması.
3. App Store Connect Sandbox hesabı ile canlı `com.ardacode.secretbox.lifetime` ürününün uçtan uca satın alma ve geri yükleme testi.
