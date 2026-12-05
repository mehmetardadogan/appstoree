# Sonraki Görevler ve Yol Haritası (`NEXT_TASKS.md`)

## Aşama 1 — Hemen Yapılacak Yayın Adımları (v1.0.0)

1. **Özel GitHub Deposu Oluşturma (Kullanıcı Onayıyla):**
   - `d:\appstoreuygulama\SecretBox` klasöründe `git init` çalıştırıp yalnızca kendi **Private** GitHub deponuza push edin.
2. **Gizlilik Politikası Statik Yayını:**
   - `docs/index.html` dosyasını GitHub Pages üzerinden yayınlayıp oluşan HTTPS bağlantısını App Store Connect'e girin.
3. **Codemagic macOS Derleme ve Test Koşumu:**
   - `IOS_BUILD.md` adımlarını izleyerek `secretbox-simulator-ci` ve `secretbox-appstore-release` iş akışlarını çalıştırın.
4. **Fiziksel Cihaz TestFlight Kontrolü ve Ekran Görüntüsü Çekimi:**
   - TestFlight üzerinden gerçek iPhone ve iPad'de 5'er adet Türkçe ve İngilizce mağaza ekran görüntüsü alın.

---

## Aşama 2 — v1.1.0 Ürün Geliştirme Önerileri (Yayın Sonrası)

1. **Şifreli Sesli Not Kaydedici:** Uygulama içinden doğrudan mikrofonla `AES-256-GCM` akış şifrelemeli sesli not kaydı.
2. **Belge Tarayıcı (`VNDocumentCameraViewController`):** VisionKit ile fiziksel kimlik, pasaport ve sözleşmeleri doğrudan PDF olarak tarayıp düz metin diske değmeden şifreli kasaya kaydetme.
3. **Apple Watch Kilit Tetikleyicisi:** Yakındaki iPhone kasasını bilekten tek dokunuşla anında kilitleyen yardımcı Watch uygulaması.
