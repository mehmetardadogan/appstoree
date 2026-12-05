# App Store Yayın Hazırlık Kontrol Listesi (`RELEASE_CHECKLIST.md`)

Bu kontrol listesi, **SecretBox (`com.ardacode.secretbox`)** uygulamasını App Store incelemesine göndermeden önce tamamlanması gereken tüm teknik ve idari adımları içerir.

---

## 1. GitHub Pages Gizlilik Politikası Yayını
- [ ] `docs/index.html` dosyasını barındıracak genel (sadece yasal metin için) veya mevcut kurumsal web sitenizde statik URL yayınlayın (Örn: `https://ardacode.github.io/secretbox-privacy/`).
- [ ] Yayınlanan URL'nin hem `#tr` hem `#en` bölümlerinin mobil tarayıcıda sorunsuz açıldığını doğrulayın.

## 2. Apple Developer Portal & App Store Connect Kurulumu
- [ ] Apple Developer Portal > *Identifiers* altında `com.ardacode.secretbox` Bundle ID'sini oluşturun.
- [ ] App Store Connect > *Apps* altında yeni uygulama oluşturun:
  - Platform: **iOS**
  - Ad: `SecretBox: Özel Dosya Kasası` (TR) / `SecretBox: Private File Vault` (EN)
  - Birincil Dil: Türkçe (veya İngilizce) + İkinci Dil eklemesi
  - Bundle ID: `com.ardacode.secretbox`
  - SKU: `ARDACODE-SECRETBOX-001`

## 3. Uygulama İçi Satın Alma (`StoreKit 2`) Tanımlaması
- [ ] App Store Connect > *Monetization* > *In-App Purchases* bölümüne gidin.
- [ ] **Non-Consumable (Tüketilmeyen)** türünde yeni ürün oluşturun:
  - Product ID: `com.ardacode.secretbox.lifetime`
  - Reference Name: `SecretBox Lifetime Premium`
- [ ] Fiyatlandırma sekmesinden Türkiye için hedef fiyat katmanını (**299,99 TL** karşılığı katman) ve diğer ülkeler için otomatik kur karşılıklarını seçin.
- [ ] Türkçe ve İngilizce görünen ad/açıklama alanlarını `APP_STORE_METADATA_TR.md` ve `APP_STORE_METADATA_EN.md` dosyalarından doldurun ve inceleme ekran görüntüsünü ekleyin.
- [ ] **Önemli:** İlk sürümde uygulama binary'sini gönderirken IAP ürününü de sürüm sayfasındaki *In-App Purchases and Subscriptions* bölümüne bağlamayı unutmayın.

## 4. App Privacy (Gizlilik Etiketleri) Beyanı
- [ ] App Store Connect > *App Privacy* bölümünde Gizlilik Politikası URL'nizi girin.
- [ ] Uygulamanın gerçek davranışına uygun olarak **"Data Not Collected" (Veri Toplanmıyor)** seçeneğini işaretleyin (SecretBox hiçbir veriyi cihaz dışına aktarmaz ve üçüncü taraf SDK içermez).

## 5. Şifreleme İhracat Uygunluğu (Export Compliance)
- [ ] `Info.plist` içinde `ITSAppUsesNonExemptEncryption = false` tanımlıdır. App Store Connect ek belge sorarsa uygulamanın yalnızca yerleşik Apple OS kriptografisini (`CryptoKit`) yerel veri koruması için kullandığını doğrulayın.

## 6. Codemagic Derlemesi ve TestFlight Doğrulaması
- [ ] Özel (Private) GitHub deposuna kodu yükleyin.
- [ ] Codemagic üzerinde `app_store_credentials` değişkenlerini tanımlayın (`IOS_BUILD.md`).
- [ ] Önce `secretbox-simulator-ci` iş akışını çalıştırıp tüm XCTest senaryolarının yeşil geçtiğini doğrulayın.
- [ ] Ardından `secretbox-appstore-release` iş akışıyla TestFlight'a ilk derlemeyi gönderin.
- [ ] Fiziksel bir iPhone ve iPad üzerinde TestFlight sürümünü kurarak şu akışları test edin:
  - [ ] Onboarding + PIN oluşturma + Face ID açma
  - [ ] Fotoğraf ve 4K video içe aktarma + sistem onaylı orijinal silme + video hız/sarma kontrolleri
  - [ ] PDF/Office belge önizleme + Güvenli Notlar kontrol listesi
  - [ ] `.sbxbackup` dışa aktarma ve geri yükleme
  - [ ] Hesap Makinesi Modu ve Alternatif Kasa geçişi
  - [ ] Sandbox hesabıyla `com.ardacode.secretbox.lifetime` satın alma ve geri yükleme

## 7. Son Gönderim
- [ ] `APP_STORE_METADATA_TR.md` içindeki **App Review Notes** metnini App Store Connect *App Review Information > Notes* kutusuna yapıştırın (Hesap Makinesi Modunun şeffaf açıklaması incelemenin tek seferde onaylanmasını sağlar).
- [ ] 6.9" iPhone ve 13" iPad ekran görüntülerini yükleyip **Submit for Review** butonuna basın.
