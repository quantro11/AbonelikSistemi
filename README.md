# Abonelik Yöneticisi (`AbonelikSistemi` v2.4.0)

[![Build & Release](https://github.com/quantro11/AbonelikSistemi/actions/workflows/build-apk.yml/badge.svg)](https://github.com/quantro11/AbonelikSistemi/actions/workflows/build-apk.yml)
[![Latest Release](https://img.shields.io/github/v/release/quantro11/AbonelikSistemi?label=S%C3%BCr%C3%BCm)](https://github.com/quantro11/AbonelikSistemi/releases/latest)
[![Google Play Ready](https://img.shields.io/badge/Google%20Play-API%2036%20Haz%C4%B1r-34a853.svg)](store/play_store/PLAY_CONSOLE_BASVURU_PAKETI.md)
[![License: AGPL v3](https://img.shields.io/badge/Lisans-AGPL--3.0-blue.svg)](LICENSE)
[![Offline First](https://img.shields.io/badge/%C3%87evrimd%C4%B1%C5%9F%C4%B1-%25100%20Yerel-22c55e.svg)](PRIVACY_POLICY.md)

Tamamen **çevrimdışı (offline)**, sunucusuz, reklamsız ve gizlilik öncelikli **Kişisel Finans ve Abonelik Yönetimi** uygulaması (Flutter + SQLite • `targetSdk 36` Google Play Store uyumlu).  
Paket kimliği: `com.quantro.subscription_manager`

> **Android İndir (`v2.4.0`):** [Doğrudan APK & Google Play AAB Release Sayfası](https://github.com/quantro11/AbonelikSistemi/releases/latest)  
> **Google Play Mağaza Paketi:** [store/play_store/PLAY_CONSOLE_BASVURU_PAKETI.md](store/play_store/PLAY_CONSOLE_BASVURU_PAKETI.md) (`512×512` ikon, `1024×500` öne çıkan grafik, 6 adet `1080×1920` ekran görüntüsü ve tüm form metinleri)  
> **Canlı Web Uygulaması (PWA):** `docs/app.html` (`v2.4.0`) — Android ile birebir JSON v2 & şifreli (`.json.enc`) uyumlu (Vercel `vercel.json` + GitHub Pages hazır)  
> **Gizlilik Politikası:** [PRIVACY_POLICY.md](PRIVACY_POLICY.md) • **Yayınlama Rehberi:** [docs/RELEASE_GUIDE.md](docs/RELEASE_GUIDE.md) • **Değişiklik Günlüğü:** [CHANGELOG.md](CHANGELOG.md)

---

## Özellikler (`v2.4.0`)

| Modül | Özellikler |
| :--- | :--- |
| **Çevrimdışı Otomasyon & Ekstre Eşleştirici** | **Fatura/SMS metninden hızlı form doldurma** + **Banka Ekstresi CSV Eşleştirici** (`BankStatementImportService` + `BankImportScreen`; haftalık/aylık/3-6 aylık/yıllık tekrarları güven puanıyla bulur, mükerrer kayıtları önler ve denetim günlüğü tutar). |
| **Esnek Döngüler, Paylaşım & Kart Filtresi** | Haftalık, aylık, 3 aylık, 6 aylık, yıllık veya **her N günde bir** döngüler; **ortak/aile paylaşımı (`splitCount`)**, kart etiketi (`paymentMethod`), notlar, kopyalanabilir iptal linki ve tek dokunuşla ödeme onayı. |
| **Özel Kategoriler, 5 Para Birimi & Kategori Bütçeleri** | Simge/renkli sınırsız özel kategori, `TRY`, `USD`, `EUR`, **`GBP (£)`**, **`CHF`** kurları, genel aylık bütçe + **kategori bazlı bütçe tavanları** ve **"Hâlâ kullanıyor musun?"** kullanım kontrolü. |
| **Siri & Google Asistan (Tam Yetki)** | **Apple Siri (`AppIntents` & `AppShortcutsProvider`)** ve **Google Assistant (`App Actions` `shortcuts.xml` + Dinamik Kısayollar)** ile silme, ekleme, iptal/aktifleştirme, paylaşım/bütçe/kur güncelleme ve finansal sorgular. |
| **Ana Ekran, Tablet Düzeni & Widget** | Büyük puntolu kişisel gider özeti, bütçe çubukları, kart & kategori filtreleri, **tabletler (`>= 720dp`) için çift panel master-detail görünüm** ve aylık özetli **Android ana ekran widget'ı** (`SubscriptionWidgetProvider.kt`). |
| **Biyometrik + 4 Haneli PIN Kilidi** | Rastgele tuzlu **SHA-256** 4 haneli PIN kilidi + **parmak izi / yüz tanıma** (`local_auth`), 5 hatalı denemede 30 sn koruma ve 30 sn arka plan sonrası otomatik yeniden kilitleme. |
| **Zam Analizi, Projeksiyon & Takvim** | İlk kayda göre **Zam Alan Abonelikler**, 12 aylık nakit çıkışı projeksiyonu, kategori donut grafiği ve ay sonu taşmasız yenileme takvimi. |
| **Şifreli & Taşınabilir Yedekleme** | **PBKDF2-HMAC-SHA256 + AES-256-GCM (`.json.enc`) şifreli tam yedekleme**, **JSON v2** (özel kategoriler + kategori bütçeleri dahil), **CSV** ve **Takvim (.ics)** dışa/içe aktarma. |

> Platformlardan veri alma sınırları ve güvenli içe aktarma planı: [docs/PLATFORM_IMPORT.md](docs/PLATFORM_IMPORT.md). Apple/Google API'leri tüm üçüncü taraf aboneliklerini tek seferde vermez; hesap erişimi yalnızca açık OAuth izniyle yapılmalıdır.

---

## Proje Yapısı

```text
AbonelikSistemi/
├── lib/
│   ├── main.dart                         # Uygulama başlangıcı, tema, kur, özel kategori ve PIN kilidi kapısı
│   ├── app_info.dart                     # Sürüm (2.4.0), paket kimliği ve uygulama meta verisi
│   ├── app_navigation.dart               # Bildirim derin bağlantı yönlendiricisi
│   ├── database/app_database.dart        # SQLite şeması (v6), CRUD, paylaşım/kart/inceleme & fiyat geçmişi sorguları
│   ├── models/
│   │   ├── subscription.dart             # Esnek döngü hesabı, ortak paylaşım ve CurrencyConverter (TRY/USD/EUR/GBP/CHF)
│   │   ├── popular_templates.dart        # 16 popüler servis hızlı ekleme şablonu
│   │   ├── payment.dart                  # Ödeme geçmişi modeli
│   │   ├── price_history.dart            # Fiyat değişim geçmişi modeli
│   │   └── categories.dart               # Yerleşik + kalıcı özel kategori renk ve ikon kataloğu
│   ├── screens/
│   │   ├── dashboard_screen.dart         # Ana ekran, tablet çift panel, kart/kategori filtresi, bütçe & onay kartları
│   │   ├── add_subscription_screen.dart  # Ekle/düzenle formu, SMS/fatura hızlı doldurma + hazır şablonlar
│   │   ├── bank_import_screen.dart       # Banka ekstresi CSV eşleştirici ve denetim günlüğü ekranı
│   │   ├── subscription_detail_screen.dart # Detay (ve gömülü tablet modu), tek dokunuş ödeme onayı, grafik
│   │   ├── insights_screen.dart          # Kategori bütçeleri, zam analizi, 12 aylık projeksiyon, donut
│   │   ├── calendar_screen.dart          # Esnek döngü destekli aylık yenileme takvimi
│   │   ├── settings_screen.dart          # Biyometrik + PIN kilidi, kur/kategori/bütçe ve şifreli (.json.enc) yedek
│   │   ├── pin_lock_screen.dart          # 4 haneli PIN + parmak izi / yüz tanıma giriş ekranı
│   │   └── voice_assistant_screen.dart   # Siri, Google Asistan ve tam yetkili sesli komut merkezi
│   ├── services/
│   │   ├── assistant_command_parser.dart # Türkçe/İngilizce doğal dil komut çözümleyici ve bulanık eşleştirici
│   │   ├── voice_assistant_service.dart  # Tam yetkili komut yürütücü ve yerel MethodChannel köprüsü
│   │   ├── biometric_auth_service.dart   # Parmak izi / yüz tanıma doğrulama köprüsü (local_auth)
│   │   ├── category_budget_service.dart  # Kategori bazlı aylık bütçe limitleri servisi
│   │   ├── receipt_text_parser.dart      # Fatura / banka SMS'i çevrimdışı ayrıştırıcı
│   │   ├── bank_statement_import_service.dart # Banka ekstresi CSV eşleştirici ve denetim günlüğü servisi
│   │   ├── notification_service.dart     # Yerel zamanlanmış yenileme, deneme & kullanım kontrol bildirimleri
│   │   ├── pin_lock_service.dart         # Tuzlu SHA-256 PIN doğrulama ve kilitleme
│   │   ├── analytics_service.dart        # Zam tespiti, kategori bütçeleri ve 12 aylık nakit projeksiyonu
│   │   ├── export_service.dart           # Şifreli (.json.enc), JSON v2, CSV ve ICS içe/dışa aktarma
│   │   └── widget_service.dart           # Aylık özetli Android App Widget köprüsü
│   ├── theme/theme_controller.dart       # Açık/koyu/sistem tema yöneticisi
│   └── widgets/
│       ├── category_budget_dialog.dart   # Kategori bazlı bütçe limiti düzenleme penceresi
│       ├── custom_category_dialog.dart   # Özel kategori oluşturma/düzenleme penceresi
│       └── empty_state.dart              # Ortak boş durum bileşeni
├── android/                              # Manifest, Google Assistant shortcuts.xml, MainActivity (Fragment) ve App Widget
├── ios/                                  # Siri AppIntents, AppShortcutsProvider, Face ID ve Info.plist yapılandırması
├── test/                                 # Birim, SQLite FFI ve tüm ekranları kapsayan Flutter Widget UI testleri
├── docs/                                 # Tanıtım sitesi, canlı PWA v2.4.0 (app.html), gizlilik ve yayın rehberi
├── .github/workflows/                    # Sıkı CI: analyze + test + Release APK & Play Store AAB
├── PRIVACY_POLICY.md                     # Türkçe + İngilizce Gizlilik Politikası
└── CHANGELOG.md                          # Sürüm geçmişi
```

---

## Geliştirici Kurulumu ve Test

```bash
# 1. Depoyu klonlayın
git clone https://github.com/quantro11/AbonelikSistemi.git
cd AbonelikSistemi

# 2. Android platform dosyalarını oluşturun (mevcut özelleştirmeler korunur)
flutter create --org com.quantro --project-name subscription_manager --platforms=android .
rm -f test/widget_test.dart

# 3. Bağımlılıkları yükleyin, statik analiz ve tüm testleri çalıştırın
flutter pub get
flutter analyze
flutter test

# 4. Android cihazda çalıştırın veya Release APK / AAB üretin
flutter run
flutter build apk --release
flutter build appbundle --release
```

> **Google Play Politika & Pil Dostu Mimari:** `v2.1.0` ile kalıcı ön plan servisi (`FOREGROUND_SERVICE_DATA_SYNC`) tamamen kaldırıldı; hatırlatmalar Android'in doğal zamanlayıcısıyla (`POST_NOTIFICATIONS` + `RECEIVE_BOOT_COMPLETED`) sıfır pil tüketimiyle çalışır ve `targetSdk 36` (Android 16) ile Google Play Store gereksinimlerini %100 karşılar.

---

## Otomatik Derleme ve Yayınlama (CI/CD)

Her `main` güncellemesinde ve `v*` etiketinde GitHub Actions otomatik olarak:
1. `flutter analyze` (sıfır hata/uyarı) çalıştırır,
2. `flutter test` tüm birim testlerini geçirir,
3. Release **`.apk`** + Google Play **`.aab`** + **`.zip`** + **`SHA256SUMS.txt`** paketlerini üretir.

Play Store üretim keystore imzalama ve GitHub Pages canlı site kurulumu için bkz. [docs/RELEASE_GUIDE.md](docs/RELEASE_GUIDE.md).

---

## Lisans

Bu proje **GNU Affero General Public License v3.0 (AGPL-3.0)** ile lisanslanmıştır — bkz. [LICENSE](LICENSE).
