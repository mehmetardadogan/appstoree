# Windows Geliştirme Ortamından Codemagic ve macOS Üzerinde Derleme Rehberi (`IOS_BUILD.md`)

Geliştirme ortamı **Windows** olduğundan yerel makinede Apple `xcodebuild`, iOS SDK ve macOS imzalama zinciri bulunmamaktadır. Bu proje hem **Codemagic macOS CI/CD** bulut derleyicisinde hem de fiziksel bir Mac üzerinde sıfır ek kurulumla derlenecek şekilde yapılandırılmıştır.

---

## 1. Ön Gereksinimler

1. **Apple Developer Program Üyeliği** (`com.ardacode.secretbox` Bundle ID kaydı için).
2. **Private GitHub Deposu (Önerilen):** Kaynak kodunuzu yalnızca kendi özel (private) GitHub deponuza yükleyin.
3. **App Store Connect API Anahtarı (`.p8`):**
   - App Store Connect > *Users and Access* > *Integrations* > *App Store Connect API* sekmesinden **Admin** veya **App Manager** yetkili bir anahtar oluşturun.
   - Şu üç bilgiyi not edin (**asla kaynak koda eklemeyin**):
     - `Issuer ID`
     - `Key ID`
     - İndirilen `AuthKey_XXXXXX.p8` dosyasının içeriği

---

## 2. Codemagic Üzerinde Adım Adım Kurulum

### Adım 2.1 — Uygulamayı Bağlama
1. Codemagic paneline giriş yapın ve özel GitHub deponuzdaki `SecretBox` projesini ekleyin.
2. Kök dizindeki `codemagic.yaml` otomatik olarak algılanacak ve iki iş akışı görünecektir:
   - `secretbox-simulator-ci` *(İmza gerektirmeyen Simülatör derlemesi + XCTest güvenlik testleri)*
   - `secretbox-appstore-release` *(App Store imzalama + IPA üretimi + TestFlight yüklemesi)*

### Adım 2.2 — App Store Connect Entegrasyonu ve Environment Group Tanımlama
1. Codemagic > **Teams / Integrations** > **Developer Portal** bölümüne gidin ve entegrasyon adını `ArdaCode_AppStoreConnect` olarak kaydederek `Issuer ID`, `Key ID` ve `.p8` anahtarınızı girin.
2. Uygulama ayarlarında **Environment variables** sekmesine geçin ve **`app_store_credentials`** adında bir grup oluşturup aşağıdaki değişkenleri **Secure** işaretli olarak ekleyin:
   - `APP_STORE_CONNECT_ISSUER_ID`: Issuer ID değeriniz
   - `APP_STORE_CONNECT_KEY_IDENTIFIER`: Key ID değeriniz
   - `APP_STORE_CONNECT_PRIVATE_KEY`: `.p8` dosyasının tam metin içeriği
   - `CERTIFICATE_PRIVATE_KEY`: Dağıtım sertifikası oluşturmak için 2048-bit RSA özel anahtarı *(Windows PowerShell veya Git Bash üzerinde `openssl genrsa 2048` komutuyla üretebilirsiniz; bu anahtarı repoya koymayın)*.

### Adım 2.3 — İlk Simülatör Test Derlemesini Çalıştırma
1. Codemagic panelinde **Start new build** butonuna tıklayın ve **`secretbox-simulator-ci`** iş akışını seçin.
2. Bu iş akışı:
   - Güncel **Xcode 26+** ortamını açar,
   - `xcodegen generate` ile deterministik `.xcodeproj` dosyasını doğrular,
   - iOS Simülatör üzerinde tüm `SecretBoxTests` birim ve kriptografi testlerini çalıştırır ve `TestResults.xcresult` raporunu üretir.

### Adım 2.4 — İmzalı IPA Üretimi ve TestFlight Yüklemesi
1. App Store Connect üzerinde `com.ardacode.secretbox` Bundle ID'li uygulama kaydınızı oluşturun (bkz. `RELEASE_CHECKLIST.md`).
2. Git üzerinde sürüm etiketi oluşturun (`git tag v1.0.0 && git push origin v1.0.0`) veya Codemagic panelinden manuel olarak **`secretbox-appstore-release`** iş akışını başlatın.
3. İş akışı otomatik olarak:
   - Güvenlik testlerini koşturur,
   - Geçici Keychain açıp Apple Developer Portal'dan `IOS_APP_STORE` profil ve sertifikasını çeker,
   - Build numarasını artırır,
   - İmzalı `.ipa` paketini üretir ve doğrudan **TestFlight**'a yükler.

---

## 3. Fiziksel macOS & Xcode Üzerinde Yerel Derleme (İsteğe Bağlı)

Elinizde macOS ve Xcode 26+ bulunan bir sistem olduğunda:
```bash
cd SecretBox
# İsteğe bağlı: project.yml üzerinden yeniden üretmek için
brew install xcodegen && xcodegen generate

# Doğrudan Xcode ile açmak için
open SecretBox.xcodeproj
```
- **StoreKit 2 Yerel Testi:** `SecretBox` şemasına `SecretBox/StoreKit/SecretBoxProducts.storekit` dosyası önceden bağlanmıştır. Simülatörde satın alma, geri yükleme, bekleyen işlem (`Ask to Buy`) ve iade (`Refund Transaction`) senaryolarını Xcode > *Debug* > *StoreKit* > *Manage Transactions* menüsünden test edebilirsiniz.
