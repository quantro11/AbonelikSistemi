# Platformlardan Abonelik İçe Aktarma

## Kısa cevap

Apple veya Google'ın, kullanıcının bütün üçüncü taraf aboneliklerini tek bir API ile uygulamalara veren genel bir servisi yoktur.

- **Apple StoreKit** yalnızca uygulamanın kendi App Store içi satın alımlarına ait entitlement/transaction verilerini sağlar.
- **Google Play Billing** yalnızca geliştiricinin kendi uygulamasında satılan Play aboneliklerini sorgulamak içindir.
- YouTube Premium, Netflix, Spotify, iCloud+ ve Microsoft 365 gibi farklı sağlayıcılardaki aboneliklerin tamamı tek bir güvenilir API'den çekilemez.

Bu nedenle uygulamanın kullanıcıdan habersiz biçimde tüm platform hesaplarına bağlanıp veri toplaması mümkün değildir ve güvenli değildir.

## Uygulanabilir veri kaynakları

### Mevcut yerel yedekler

Abonelik Yöneticisi şu veri biçimlerini destekler:

- JSON v2 yedeği
- CSV abonelik dosyası
- CSV ödeme geçmişi
- ICS yenileme takvimi

Bu yöntemler kullanıcı tarafından seçilen dosya üzerinden çalışır; hesap şifresi istemez.

### E-posta makbuzlarından içe aktarma

İleri bir sürümde Gmail veya Microsoft Graph için açık OAuth izniyle şu akış kurulabilir:

1. Kullanıcı sağlayıcıyı seçer.
2. Sağlayıcının resmi OAuth ekranında izin verir.
3. Uygulama yalnızca makbuz/ödeme e-postalarını okur.
4. Kayıtlar güvenilirlik puanıyla taslak olarak gösterilir.
5. Kullanıcı onayından sonra yerel SQLite veritabanına yazılır.

Uygulama hiçbir zaman kullanıcının e-posta şifresini istememeli veya saklamamalıdır.

### Banka ve açık bankacılık

Banka hareketlerinden abonelik tespiti için ülkeye ve bankaya göre lisanslı bir açık bankacılık sağlayıcısı gerekir. Bu entegrasyon açık kullanıcı izni, sağlayıcı sözleşmesi, token güvenliği ve KVKK/GDPR uyumluluğu gerektirir. Banka parolalarını doğrudan uygulamaya almak doğru değildir.

## Önerilen ürün davranışı

- Yerel JSON/CSV içe aktarmayı hemen kullanıma hazır tut.
- E-posta içe aktarmayı OAuth izinli ve taslak onaylı yap.
- Banka entegrasyonunu lisanslı sağlayıcıyla ayrı bir kurumsal özellik olarak planla.
- Her içe aktarma kaynağını ve zamanı audit geçmişinde sakla.
- Aynı aboneliği isim, sağlayıcı ve son ödeme tarihiyle eşleştirerek çoğaltmayı önle.

## Mevcut sesli asistan yetkisi

Siri ve Google Assistant komutları yerel veritabanındaki kayıtları değiştirebilir. Tam Yetki Modu açık olduğunda ek onay olmadan işlem yürütülür. PIN atlama ayarı ayrıca kontrol edilir.

Örnek:

> “Hey Siri, Abonelik Yöneticisindeki YouTube aboneliğimi kaldır.”

Bu komut, kayıtlı `YouTube Premium` aboneliğini uygulamanın yerel veritabanından siler. YouTube hesabındaki gerçek aboneliği iptal etmez; gerçek iptal için ilgili sağlayıcının resmi iptal ekranı açılmalıdır.
