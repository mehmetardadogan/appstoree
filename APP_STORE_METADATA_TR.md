# App Store Mağaza Metinleri — TÜRKÇE (`APP_STORE_METADATA_TR.md`)

## 1. Temel Mağaza Kimliği
- **Uygulama Adı (30 karakter sınırı):** `SecretBox: Özel Dosya Kasası` *(28 karakter)*
- **Alt Başlık (30 karakter sınırı):** `Şifreli Fotoğraf, Video ve Not` *(30 karakter)*
- **Geliştirici / Marka:** `ArdaCode`
- **Birincil Kategori:** `Yardımcı Programlar (Utilities)`
- **İkincil Kategori:** `Üretkenlik (Productivity)`
- **Yaş Sınırı:** `4+`

---

## 2. Promosyon Metni (170 karakter sınırı)
Fotoğraflarınızı, 4K videolarınızı, belgelerinizi ve notlarınızı hesap açmadan, %100 çevrimdışı Apple CryptoKit AES-256-GCM şifrelemesi ve Face ID korumasıyla saklayın.

---

## 3. Anahtar Kelimeler (100 karakter sınırı, boşluksuz virgülle ayrılmış)
`gizli,kasa,fotoğraf,video,kilitle,şifreli,notlar,belge,gizlilik,hesap makinesi,faceid,dosya,galeri` *(98 karakter)*

---

## 4. Mağaza Açıklaması (Tam Metin)
Özel anlarınız, kişisel belgeleriniz ve hassas notlarınız yalnızca size aittir.

**SecretBox**, ArdaCode tarafından geliştirilen; hesap açma, e-posta kaydı veya bulut sunucusu gerektirmeden tamamen cihazınız üzerinde çalışan yüksek güvenlikli dijital kasanızdır.

### NEDEN SECRETBOX?
• **Gerçek AES-256-GCM Şifreleme:** İçe aktardığınız her fotoğraf, video, küçük resim, dosya adı ve not; Apple CryptoKit kullanılarak benzersiz kriptografik anahtarlarla şifrelenir.
• **%100 Çevrimdışı Mimari:** Verileriniz cihazınızdan asla dışarı çıkmaz. Harici sunucu, takip kodu veya reklam SDK'sı bulunmaz.
• **Face ID ve Keychain Güvenliği:** Şifreleme anahtarlarınız cihazın güvenli Keychain alanında korunur; tek bakışla kasanızı açabilirsiniz.

### TEMEL KASA MODÜLLERİ
• **Gizli Fotoğraf Galerisi:** Çoklu fotoğraf aktarımı, doğrudan kamerayla şifreli çekim, özel albümler, kapak seçimi, tam ekran yakınlaştırma ve yalnızca sizin sistem onayınızla orijinal fotoğraf silme seçeneği.
• **Akışlı Gizli Video Kasası:** Büyük boyutlu videolar belleği yormadan 4 MB doğrulamalı parçalar halinde şifrelenir; hız kontrolü ve ileri/geri sarma destekli oynatıcıda geçici dosya bırakmadan izlenir.
• **Belge ve Dosya Kasası:** PDF, Word, Excel, PowerPoint, ZIP, TXT ve ses kayıtlarını dosya adları dahil şifreli saklayın ve uygulama içinde önizleyin.
• **Güvenli Notlar:** Başlık, kategori, sabitleme, özel renk etiketleri ve interaktif kontrol listeleriyle düz metin izi bırakmayan not editörü.
• **Sunucusuz Şifreli Yedekleme (.sbxbackup):** Tüm kasanızı parola korumalı ve bütünlük doğrulamalı tek bir yedek dosyası olarak Dosyalar uygulamasına aktarın.

### GELİŞMİŞ GİZLİLİK SEÇENEKLERİ (İSTEĞE BAĞLI)
• **Hesap Makinesi Arayüz Modu:** Ayarlardan etkinleştirildiğinde uygulama tam işlevli bir hesap makinesiyle açılır ve belirlediğiniz güvenli geçiş yöntemiyle PIN/Face ID doğrulama ekranına yönlendirir (kimlik doğrulamasını asla atlamaz).
• **Alternatif Kasa:** İkinci bir PIN koduyla açılan, bağımsız şifreleme anahtarlarına sahip ayrı kasa bölümü.

### ÖNEMLİ VERİ SORUMLULUĞU BİLGİSİ
SecretBox hiçbir verinizi uzak sunucularda yedeklemez ve gizli kurtarma parolası içermez. Uygulamayı silmeden önce şifreli yedek almanız ve PIN/yedek parolalarınızı unutmamanız gerekir.

Gizlilik Politikası: https://ardacode.github.io/secretbox-privacy/#tr  
Kullanım Koşulları (Apple Standard EULA): https://www.apple.com/legal/internet-services/itunes/dev/stdeula/

---

## 5. Uygulama İçi Satın Alma (IAP) Bilgileri
- **Ürün Kimliği:** `com.ardacode.secretbox.lifetime`
- **Tür:** Tüketilmeyen (Non-Consumable — Tek Seferlik Ömür Boyu)
- **Önerilen Türkiye Fiyat Katmanı:** `299,99 TL` *(Kod içinde sabitlenmemiştir; StoreKit 2 üzerinden canlı çekilir)*
- **Görünen Ad:** `SecretBox Ömür Boyu Premium`
- **Açıklama:** `Sınırsız şifreli fotoğraf, video, belge, klasör ve not kapasitesi; bağımsız alternatif kasa, çalışan hesap makinesi modu ve özel lüks temalara tek ödemeyle ömür boyu erişim.`

---

## 6. Ekran Görüntüsü Planı (iPhone 6.9" & iPad Pro 13")
1. **Kare 1 (Hero):** Güvenlik Kontrol Merkezi — Animasyonlu metalik kasa, depolama halkası ve doğrulanan güvenlik göstergeleri (*"Verileriniz Cihazınızda Şifreli Kalır"*).
2. **Kare 2:** Gizli Fotoğraf & 4K Video Kasası — Albüm kapakları, tam ekran önizleme ve akışlı video oynatıcı (*"AES-256-GCM ile Fotoğraf ve Video Koruması"*).
3. **Kare 3:** Belge Kasası & Güvenli Notlar — PDF/Office önizleme ve kontrol listeli şifreli notlar (*"Belgeler ve Özel Notlar İçin Tek Kasa"*).
4. **Kare 4:** Sunucusuz Şifreli Yedekleme — `.sbxbackup` dışa aktarma ekranı (*"Hesap Yok, Bulut Zorunluluğu Yok"*).
5. **Kare 5:** İsteğe Bağlı Hesap Makinesi Modu & Özel Temalar (*"Kişiselleştirilebilir Lüks Tasarım ve Face ID"*).

---

## 7. App Store İnceleme Notları (App Review Notes — Apple Ekibi İçin Şeffaf Açıklama)
> SecretBox is a 100% offline, on-device encrypted personal file and photo vault built with SwiftUI, SwiftData, and Apple CryptoKit (AES-256-GCM).
>
> **Transparency Note on Optional Features (Guideline 2.3.1 Compliance):**
> SecretBox contains NO hidden or undocumented functionality:
> 1. **Optional Calculator Interface Mode (Settings > Advanced Privacy Modules):** Disabled by default. When explicitly enabled by the user in Settings, the app opens with a genuinely functional standard calculator. Long-pressing the top "Calculator" header (0.9s) or typing the user's gateway digits (`0000`) followed by `%` navigates strictly to the standard PIN / Face ID Vault Authentication screen (it never bypasses authentication). This feature is openly documented in both our App Store description and Settings UI.
> 2. **Optional Alternative Vault:** Disabled by default. Allows configuring a secondary PIN that opens an isolated local partition. Failed PIN attempts enforce a progressive cooldown timer and NEVER delete user data.
> 3. **In-App Purchase (`com.ardacode.secretbox.lifetime`):** Non-consumable Lifetime Premium unlock using StoreKit 2. Core security (AES-256-GCM encryption, PIN, Face ID, and encrypted `.sbxbackup` export/restore) is available for free without purchase.
