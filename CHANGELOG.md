# Değişiklik Günlüğü (Changelog)

Bu proje [Semantic Versioning](https://semver.org/) standartlarını takip eder.

## [2.4.0] — 2026-12-08 (Tam Özellik, Güvenlik, Tablet & Web PWA Eşitleme Sürümü)

### Yeni Özellikler
- **Esnek Fatura Döngüleri & Ortak Paylaşım (`Subscription`, SQLite v6):** `weekly` (haftalık), `monthly` (aylık), `quarterly` (3 aylık), `semiannual` (6 aylık), `yearly` (yıllık) ve `custom` (her `N` günde bir) döngüleri; aile/ortak aboneliklerde kişi başı pay (`splitCount`) ve toplam-pay ayrımı eklendi.
- **Kart / Ödeme Yöntemi Etiketi, Notlar & Hızlı İptal Linki:** Her aboneliğe kart etiketi (`Enpara •••• 1234` vb.), not ve kopyalanabilir iptal adresi eklendi; ana ekranda kart bazlı filtreleme çipleri eklendi.
- **Kategori Bazlı Bütçeler (`CategoryBudgetService`) & Kullanım Kontrolü:** Her kategori için ayrı aylık tavan limitleri (`InsightsScreen`, `SettingsScreen`, sesli asistan ve JSON v2 yedek uyumlu) ve *"Hâlâ kullanıyor musun?"* periyodik kullanım/iptal hatırlatıcıları (`NotificationService` & ana ekran kartı) eklendi.
- **Tek Dokunuşla Ödeme Onayı:** Yenileme günü gelen abonelikler için ana ekranda ve detay ekranında tek dokunuşla `payments` tablosuna ödeme işleme eklendi.
- **Biyometrik Kilit (`local_auth`) & Şifreli Yedekleme (`.json.enc`):** Parmak izi / yüz tanıma destekli kilit açma (`BiometricAuthService`, `FlutterFragmentActivity`) ile PBKDF2-HMAC-SHA256 + AES-256-GCM parola korumalı `.json.enc` yedek dışa/içe aktarma eklendi.
- **Tablet Çift Panel Düzen & Geliştirilmiş Widget:** Geniş tabletlerde (`>= 720dp`) çift sütun master-detail düzeni ve aylık özet + yaklaşan 5 yenilemeyi gösteren güncellenmiş Android ana ekran widget'ı eklendi.
- **Web PWA (`docs/`) & UI Widget Test Paketi:** Web PWA sürümü (`docs/app.html`, `docs/index.html`, `docs/sw.js`) v2.4.0 ile eşitlendi (`.json.enc` dahil tam uyum) ve tüm ekranları kapsayan `widget_screens_test.dart` eklendi.

## [2.3.0] — 2026-12-08 (Çevrimdışı Otomasyon & Veri Aktarımı Sürümü)

### Yeni Özellikler
- **Fatura / SMS Metninden Hızlı Ekleme (`ReceiptTextParser`):** Banka SMS'i, App Store / Google Play makbuzu veya fatura metni yapıştırıldığında servis adını, tutarı, para birimini, fatura döngüsünü, tarihi ve kategoriyi %100 cihaz içinde otomatik ayrıştırır (`Abonelik Ekle` ekranından tek dokunuşla açılır).
- **Banka Ekstresi CSV Eşleştirici (`BankStatementImportService` & `BankImportScreen`):** Noktalı virgül/virgül/sekme ayrımlı banka ekstrelerini cihaz içinde analiz eder; tekrarlayan aylık/yıllık abonelik ödemelerini güven puanıyla taslak olarak listeler, mevcut aboneliklerle mükerrer kayıt oluşumunu engeller ve tüm aktarımları denetim günlüğünde saklar.
- **Özel Kategoriler & Ek Para Birimleri (`GBP`, `CHF`):** 7 yerleşik kategoriye ek olarak simge ve renk seçmeli kalıcı özel kategoriler (JSON v2 yedekleme uyumlu) ile İngiliz Sterlini (`£ GBP`) ve İsviçre Frangı (`CHF`) desteği eklendi (Ayarlar kur düzenleme ve sesli asistan dahil).

## [2.2.6] — 2026-12-08 (Üretim İmzalama Anahtarı & V1+V2 Uyumluluk Sürümü)

### İyileştirmeler
- **Kalıcı Üretim İmzalama (`build-apk.yml`):** CI hattındaki Gradle Kotlin DSL (`build.gradle.kts`) imzalama enjeksiyonu `plugins {}` bloğu sonrası konumlandırılacak şekilde düzeltildi; `enableV1Signing = true` ve `enableV2Signing = true` etkinleştirildi ve kalıcı `quantro-release` sertifikasıyla imzalama sağlandı (geçici `Android Debug` anahtarı çakışmaları ve cihaz güvenlik uyarıları önlendi).

## [2.2.5] — 2026-12-08 (Sesli Asistan Çözümleyici & Sürüm Paketi Düzeltmesi)

### Hata Düzeltmeleri & İyileştirmeler
- **Türkçe Doğal Dil Çözümleyici (`lib/services/assistant_command_parser.dart`):** Dart `RegExp` kelime sınırı (`\b`, `\w`) kurallarının Türkçe karakterlerde (`ç, ğ, ı, ö, ş, ü`) başarısız olmasına yol açan hata giderildi; `"Abonelik Yöneticisi'nde"`, `"Abonelik Yöneticisindeki"`, yazım sapmaları (`"yöneicisinde"`), kesme işaretli iyelik ekleri (`"Netflix'in"`) ve `"fiyatını"`, `"ödeme"` gibi Türkçe kelimelerin temizlenmesi düzeltildi.
- **Sesli Asistan Servisi & Kısayollar:** `VoiceAssistantService.listenAndExecute` sözdizimi düzeltmesi birleştirildi; Siri (`AppDelegate.swift`) için `"kaldır"` sesli kısayol kalıpları ve `docs/PLATFORM_IMPORT.md` rehberi eklendi.

## [2.2.0] — 2026-12-03 (Siri & Google Asistan Tam Yetki Sürümü)

### Yeni Özellikler
- **Apple Siri & Kestirmeler Entegrasyonu (`ios/Runner/AppDelegate.swift`):** iOS 16.4+ `AppIntents`, `EntityStringQuery` ve `AppShortcutsProvider` ile *"Hey Siri, Abonelik Yöneticisi içinde YouTube aboneliğini sil"*, ekle, iptal et, aktifleştir, ödeme kaydet, aylık gideri ve yaklaşan ödemeleri sorgula, ekran aç ve serbest doğal dil komutu çalıştır yetenekleri eklendi.
- **Google Assistant App Actions & Dinamik Kısayollar (`android/`):** `res/xml/shortcuts.xml` (`OPEN_APP_FEATURE`, `GET_THING`, `CREATE_THING` ve özel silme/iptal/komut niyetleri), `ShortcutManager` dinamik abonelik kısayolları, `SEARCH_ACTION` / `CREATE_NOTE` sesli intent filtreleri ve yerel Türkçe `RecognizerIntent` + `TextToSpeech` köprüsü eklendi.
- **Tam Yetkili Doğal Dil Komut Motoru (`lib/services/`):** Türkçe çekim eklerini, marka kısaltmalarını ve fonetik telaffuzları tanıyan bulanık eşleştirici ile abonelik silme, toplu temizleme, şablondan/özel tutarla ekleme, fiyat/ad/döngü güncelleme, ödeme kaydı/geri alma, bütçe/kur/para birimi/tema/bildirim yönetimi, dışa aktarma ve finansal analiz sorgularının tamamı desteklendi.
- **Uygulama İçi Sesli Asistan Merkezi & Canlı PWA Desteği:** `VoiceAssistantScreen` (yetki ve PIN atlama anahtarları, canlı mikrofon/metin konsolu, kısayol sabitleme ve son 25 komut denetim geçmişi) ile `docs/app.html` Web Speech + URL komutu (`?q=...`) desteği eklendi.

## [2.1.0] — 2026-11-22 (Google Play Store Uyum Sürümü)

### Google Play Politika ve Teknik Uyumu
- **Ön Plan Servisi (`FOREGROUND_SERVICE_DATA_SYNC`) Kaldırıldı:** Google Play 2026 ön plan servisi reddi riskini sıfırlamak için 7/24 çalışan `flutter_background_service` kaldırıldı; yerine işletim sistemi düzeyinde pil dostu yerel zamanlanmış bildirimler (`zonedSchedule` + `inexactAllowWhileIdle` + `ScheduledNotificationBootReceiver`) getirildi.
- **Android 16 (`targetSdk = 36` / `compileSdk = 36`):** Google Play 2026 yeni uygulama API 36 zorunluluğu CI/Gradle hattında doğrudan sabitlendi.
- **Google Play Mağaza Başvuru Paketi (`store/play_store/`):** Zorunlu `512×512` mağaza ikonu, `1024×500` öne çıkan grafik, 6 adet `1080×1920` telefon ekran görüntüsü ve kopyala-yapıştır Play Console başvuru rehberi eklendi.
- **Canlı Çevrimdışı PWA Web Uygulaması:** `docs/app.html` (Android v2.0/v2.1 ile birebir JSON v2 uyumlu).

## [2.0.0] — 2026-11-22

### Yeni Özellikler
- **Tek Dokunuşla Hızlı Şablonlar:** Netflix, Spotify, YouTube Premium, Amazon Prime, Disney+, iCloud+, Google One, ChatGPT Plus, Claude Pro, GitHub Copilot, Xbox Game Pass ve daha fazlası dahil 16 hazır şablon.
- **4 Haneli Yerel PIN Uygulama Kilidi:** Rastgele tuzlu (salted) SHA-256 doğrulama, 5 hatalı denemede 30 sn bekleme koruması ve arka planda 30 sn sonrası otomatik yeniden kilitleme.
- **Zam Analizi (Fiyat Artışları):** İstatistikler ekranında ilk fiyata göre zamlanan abonelikleri yüzde artışı ve yıllık ek maliyetiyle otomatik listeler.
- **12 Aylık Ödeme Projeksiyonu:** Yıllık aboneliklerin yenilendiği yoğun ayları önceden gösteren 12 aylık gerçek nakit çıkışı grafiği.
- **Ana Ekran Sıralama Seçici:** Yaklaşan yenileme, en yüksek fiyat veya isme göre (A–Z) anlık sıralama.
- **Fiyat Geçmişi Yüzde Değişim Etiketleri:** Detay ekranında her fiyat değişiminin yanında `(+%X)` / `(-%X)` göstergesi.
- **JSON v2 Tam Yedekleme:** Artık abonelikler ve ödemelerle birlikte `price_history` kayıtları da yedeklenir ve geri yüklenir (v1 yedeklerle geriye uyumlu).
- **Yayın & Dağıtım Paketi:** `com.quantro.subscription_manager` paket kimliği, doğrudan indirilebilir `.apk` + Google Play `.aab` + `SHA256SUMS.txt` üretimi, `PRIVACY_POLICY.md`, tanıtım/indirme sitesi (`docs/index.html`) ve Play Store yayın rehberi (`docs/RELEASE_GUIDE.md`).

### Hata Düzeltmeleri
- **Ayarlar Çökmesi Düzeltildi:** Döviz kuru ve aylık bütçe düzenleme diyaloglarındaki `TextEditingController` erken `dispose()` hatası giderildi.
- **Kişisel Hatırlatma Günleri Aktif Edildi:** Arka plan bildirimi artık sabit 3 gün yerine her aboneliğin kendi `reminderDays` (1/3/7 gün) ayarına göre çalışır.
- **İstatistik Para Birimi ve Sıralama Düzeltmeleri:** Önümüzdeki 7 gün kartında yanlış para birimi simgesi ve yıllık aboneliklerin 1/12 hesaplanması düzeltildi; En Pahalı Abonelikler kartı artık görüntüleme para birimine çevrilerek doğru sıralanır.
- **Ay Sonu Tarih Taşması Düzeltildi:** 31 Ocak başlayan aylık abonelikler artık 3 Mart yerine 28/29 Şubat'a sabitlenir.
- **Arama Temizleme & Kopya İptal UX Düzeltmeleri:** Arama kutusu temizleme butonu metni gerçekten sıfırlar; kopya uyarısından vazgeçildiğinde Kaydet butonu artık kilitli kalmaz.
- **Sıkı CI Kalite Kapısı:** `.github/workflows/build-apk.yml` içindeki tüm `continue-on-error: true` maskeleri kaldırıldı; `flutter analyze`, `flutter test`, APK ve AAB derlemeleri zorunlu hâle getirildi.

## [1.2.0] — 2026-08-03
- Fiyat geçmişi çizgi grafiği, aylık yenileme takvimi, aylık bütçe ilerleme çubuğu ve Android ana ekran widget'ı eklendi.

## [1.1.0] — 2026-08-02
- Çevrimdışı döviz kuru yönetimi, bildirim derin bağlantısı, son 6 ay gerçek harcama analizi, CSV içe/dışa aktarma, kopya abonelik uyarısı ve Hakkında ekranı eklendi.

## [1.0.1] — 2026-08-01
- İlk sürüm: çevrimdışı SQLite abonelik takibi, yerel sabah 09:00 bildirimleri, kategori filtresi, ödeme geçmişi, JSON/CSV/ICS dışa aktarma.
