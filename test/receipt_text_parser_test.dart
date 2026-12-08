import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_manager/services/receipt_text_parser.dart';

void main() {
  group('ReceiptTextParser.parse', () {
    test('Türkçe banka SMS metninden marka, tutar, para birimi ve tarihi ayıklar', () {
      const sms =
          'Sayin musterimiz, 08.12.2026 tarihinde ****1234 kartinizdan '
          'NETFLIX.COM AMSTERDAM isyerinde 189,99 TL tutarinda harcama yapilmistir.';

      final parsed = ReceiptTextParser.parse(sms);
      expect(parsed.name, 'Netflix');
      expect(parsed.price, closeTo(189.99, 0.001));
      expect(parsed.currency, 'TRY');
      expect(parsed.category, 'video');
      expect(parsed.billingCycle, 'monthly');
      expect(parsed.date, DateTime(2026, 12, 8));
      expect(parsed.confidence, greaterThanOrEqualTo(0.8));
    });

    test('Apple/iCloud makbuzundan GB boyutunu tutarla karıştırmaz', () {
      const receipt =
          'Apple.com/bill - iCloud+ 200 GB Depolama - 39,99 ₺ / ay - Tarih: 2026-11-15';

      final parsed = ReceiptTextParser.parse(receipt);
      expect(parsed.name, 'iCloud+');
      expect(parsed.price, closeTo(39.99, 0.001));
      expect(parsed.currency, 'TRY');
      expect(parsed.category, 'cloud');
      expect(parsed.date, DateTime(2026, 11, 15));
    });

    test('USD ve GBP yabancı para birimi makbuzlarını ve yıllık döngüyü çözer', () {
      final usd = ReceiptTextParser.parse(
        'Your ChatGPT Plus subscription was charged \$20.00 on Dec 3, 2026 (Monthly).',
      );
      expect(usd.name, 'ChatGPT Plus');
      expect(usd.price, closeTo(20.0, 0.001));
      expect(usd.currency, 'USD');
      expect(usd.date, DateTime(2026, 12, 3));

      final gbp = ReceiptTextParser.parse(
        'IYZICO / EXXEN YILLIK PAKET 1.690,00 TL 5 Aralık 2026',
      );
      expect(gbp.name, 'Exxen');
      expect(gbp.price, closeTo(1690.0, 0.001));
      expect(gbp.currency, 'TRY');
      expect(gbp.billingCycle, 'yearly');
      expect(gbp.date, DateTime(2026, 12, 5));

      final uk = ReceiptTextParser.parse('Spotify UK £11.99 monthly 01/12/2026');
      expect(uk.name, 'Spotify');
      expect(uk.price, closeTo(11.99, 0.001));
      expect(uk.currency, 'GBP');
      expect(uk.date, DateTime(2026, 12, 1));

      final quarterly = ReceiptTextParser.parse(
        'JetBrains 3 aylık fatura €24.90 02.12.2026',
      );
      expect(quarterly.billingCycle, 'quarterly');
      expect(quarterly.currency, 'EUR');

      final weekly = ReceiptTextParser.parse(
        'Haftalık yayın paketi 49,90 TL',
      );
      expect(weekly.billingCycle, 'weekly');
    });

    test('bilinmeyen işyeri metnini temizleyip taslak oluşturur', () {
      const raw = 'IYZICO / ACME BULUT YAZILIM 299,00 TL 05.12.2026';
      final parsed = ReceiptTextParser.parse(raw);
      expect(parsed.name, 'Acme Bulut Yazilim');
      expect(parsed.price, closeTo(299.0, 0.001));
      expect(parsed.currency, 'TRY');
      expect(parsed.category, 'cloud');
    });
  });

  group('ReceiptTextParser sayı ve tarih yardımcıları', () {
    test('Türkçe ve İngilizce sayı biçimlerini doğru çözer', () {
      expect(ReceiptTextParser.parseFlexibleNumber('1.690,00'), closeTo(1690.0, 0.001));
      expect(ReceiptTextParser.parseFlexibleNumber('1,299.50'), closeTo(1299.5, 0.001));
      expect(ReceiptTextParser.parseFlexibleNumber('-189,99'), closeTo(-189.99, 0.001));
      expect(ReceiptTextParser.parseFlexibleNumber('(49.90)'), closeTo(-49.9, 0.001));
    });
  });
}
