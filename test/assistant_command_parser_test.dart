import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_manager/models/subscription.dart';
import 'package:subscription_manager/services/assistant_command_parser.dart';

void main() {
  Subscription sub(String name, {int id = 1, String status = 'active'}) =>
      Subscription(
        id: id,
        name: name,
        price: 100,
        currency: 'TRY',
        billingCycle: 'monthly',
        startDate: DateTime(2026, 1, 10),
        status: status,
      );

  group('Doğal dil komut çözümleme (Siri & Google Assistant)', () {
    test('Siri uyandırma cümlesiyle YouTube silme komutunu çözer', () {
      final cmd = AssistantCommandParser.parse(
        'hey siri abonelik yöneicisinde youtube aboneliğini sil',
      );
      expect(cmd.action, AssistantActionType.deleteSubscription);
      expect(cmd.targetName, 'YouTube Premium');
    });

    test('Google Assistant uyandırma cümlesiyle Netflix silme komutunu çözer',
        () {
      final cmd = AssistantCommandParser.parse(
        "Hey Google, Abonelik Yöneticisi'nde Netflix aboneliğini kaldır",
      );
      expect(cmd.action, AssistantActionType.deleteSubscription);
      expect(cmd.targetName, 'Netflix');
    });

    test('Abonelik Yöneticisindeki ve kesme işaretli ekleri temizler', () {
      final cmd1 = AssistantCommandParser.parse(
        'Hey Siri, Abonelik Yöneticisindeki YouTube aboneliğimi kaldır',
      );
      expect(cmd1.action, AssistantActionType.deleteSubscription);
      expect(cmd1.targetName, 'YouTube Premium');

      final cmd2 = AssistantCommandParser.parse("Netflix'in aboneliğini sil");
      expect(cmd2.action, AssistantActionType.deleteSubscription);
      expect(cmd2.targetName, 'Netflix');

      final cmd3 = AssistantCommandParser.parse(
        'YouTube ücretini 149,90 TL yap',
      );
      expect(cmd3.action, AssistantActionType.updateSubscription);
      expect(cmd3.targetName, 'YouTube Premium');
      expect(cmd3.price, closeTo(149.90, 0.001));
    });

    test('İptal etme ve yeniden aktifleştirme komutlarını ayırt eder', () {
      final cancel = AssistantCommandParser.parse(
        'Spotify aboneliğini iptal et',
      );
      expect(cancel.action, AssistantActionType.cancelSubscription);
      expect(cancel.targetName, 'Spotify');

      final reactivate = AssistantCommandParser.parse(
        'Spotify iptalini geri al',
      );
      expect(reactivate.action, AssistantActionType.reactivateSubscription);
      expect(reactivate.targetName, 'Spotify');
    });

    test('Tutar, para birimi, döngü ve deneme süresiyle ekleme komutunu çözer',
        () {
      final cmd = AssistantCommandParser.parse(
        '7 gün denemeli yıllık 20 dolar ChatGPT aboneliği ekle',
      );
      expect(cmd.action, AssistantActionType.addSubscription);
      expect(cmd.targetName, 'ChatGPT Plus');
      expect(cmd.price, closeTo(20, 0.001));
      expect(cmd.currency, 'USD');
      expect(cmd.billingCycle, 'yearly');
      expect(cmd.trialDays, 7);
    });

    test('Fiyat güncelleme ve isim değiştirme komutlarını çözer', () {
      final priceCmd = AssistantCommandParser.parse(
        'YouTube fiyatını 129,99 TL yap',
      );
      expect(priceCmd.action, AssistantActionType.updateSubscription);
      expect(priceCmd.targetName, 'YouTube Premium');
      expect(priceCmd.price, closeTo(129.99, 0.001));
      expect(priceCmd.currency, 'TRY');

      final renameCmd = AssistantCommandParser.parse(
        'Netflix adını Netflix Aile olarak değiştir',
      );
      expect(renameCmd.action, AssistantActionType.updateSubscription);
      expect(renameCmd.targetName, 'Netflix');
      expect(renameCmd.newName, 'Netflix Aile');
    });

    test('Ödeme kaydetme ve son ödemeyi silme komutlarını çözer', () {
      final pay = AssistantCommandParser.parse(
        'Netflix için 189,99 TL ödeme kaydet',
      );
      expect(pay.action, AssistantActionType.recordPayment);
      expect(pay.targetName, 'Netflix');
      expect(pay.price, closeTo(189.99, 0.001));

      final undo = AssistantCommandParser.parse('Netflix son ödemesini sil');
      expect(undo.action, AssistantActionType.deleteLastPayment);
      expect(undo.targetName, 'Netflix');
    });

    test('Finansal sorgu ve analiz komutlarını çözer', () {
      expect(
        AssistantCommandParser.parse('Aylık toplam giderim ne kadar?').action,
        AssistantActionType.queryMonthlySummary,
      );
      expect(
        AssistantCommandParser.parse('Yıllık toplam maliyet ne kadar?').action,
        AssistantActionType.queryYearlySummary,
      );
      final upcoming = AssistantCommandParser.parse(
        'Önümüzdeki 14 günde hangi ödemeler var?',
      );
      expect(upcoming.action, AssistantActionType.queryUpcomingRenewals);
      expect(upcoming.withinDays, 14);

      expect(
        AssistantCommandParser.parse('En pahalı aboneliğim hangisi?').action,
        AssistantActionType.queryMostExpensive,
      );
      expect(
        AssistantCommandParser.parse('Zam gelen abonelikler hangileri?').action,
        AssistantActionType.queryPriceIncreases,
      );
      expect(
        AssistantCommandParser.parse('Aboneliklerimi listele').action,
        AssistantActionType.listSubscriptions,
      );
    });

    test('Bütçe, kur, para birimi, tema, bildirim ve dışa aktarma komutlarını çözer',
        () {
      final budget = AssistantCommandParser.parse('Aylık bütçeyi 1500 TL yap');
      expect(budget.action, AssistantActionType.setBudget);
      expect(budget.price, closeTo(1500, 0.001));

      final fx = AssistantCommandParser.parse('Dolar kurunu 36,50 yap');
      expect(fx.action, AssistantActionType.setExchangeRate);
      expect(fx.price, closeTo(36.50, 0.001));
      expect(fx.currency, 'USD');

      final curr = AssistantCommandParser.parse('Para birimini euro yap');
      expect(curr.action, AssistantActionType.setDisplayCurrency);
      expect(curr.currency, 'EUR');

      final theme = AssistantCommandParser.parse('Karanlık modu aç');
      expect(theme.action, AssistantActionType.setTheme);
      expect(theme.themeMode, 'dark');

      final notif = AssistantCommandParser.parse('Bildirimleri kapat');
      expect(notif.action, AssistantActionType.setNotifications);
      expect(notif.notificationsEnabled, isFalse);

      final exp = AssistantCommandParser.parse('Takvime aktar');
      expect(exp.action, AssistantActionType.exportData);
      expect(exp.exportFormat, 'ics');

      final gbpRate = AssistantCommandParser.parse('Sterlin kurunu 0,79 yap');
      expect(gbpRate.action, AssistantActionType.setExchangeRate);
      expect(gbpRate.currency, 'GBP');
      expect(gbpRate.price, closeTo(0.79, 0.001));

      final gbpAdd = AssistantCommandParser.parse('Aylık 12 pound Spotify ekle');
      expect(gbpAdd.action, AssistantActionType.addSubscription);
      expect(gbpAdd.currency, 'GBP');
      expect(gbpAdd.price, closeTo(12, 0.001));
    });
  });

  group('Bulanık (fuzzy) ve Türkçe ekli abonelik eşleştirme', () {
    final items = [
      sub('YouTube Premium', id: 1),
      sub('Netflix', id: 2),
      sub('Disney+', id: 3),
      sub('iCloud+', id: 4),
    ];

    test('Kısa marka adı, fonetik yazım ve çekim ekleriyle eşleşir', () {
      expect(
        AssistantCommandParser.findBestSubscriptionMatch(items, 'youtube')?.name,
        'YouTube Premium',
      );
      expect(
        AssistantCommandParser.findBestSubscriptionMatch(items, 'yutup')?.name,
        'YouTube Premium',
      );
      expect(
        AssistantCommandParser.findBestSubscriptionMatch(items, 'netflixi')
            ?.name,
        'Netflix',
      );
      expect(
        AssistantCommandParser.findBestSubscriptionMatch(items, 'disney plus')
            ?.name,
        'Disney+',
      );
      expect(
        AssistantCommandParser.findBestSubscriptionMatch(items, 'icloud')?.name,
        'iCloud+',
      );
    });

    test('esnek döngü, ortak paylaşım ve kategori bütçesi komutlarını çözer', () {
      final sharedAdd = AssistantCommandParser.parse(
        '3 aylık 300 TL 4 kişilik Game Pass aboneliği ekle',
      );
      expect(sharedAdd.action, AssistantActionType.addSubscription);
      expect(sharedAdd.billingCycle, 'quarterly');
      expect(sharedAdd.price, closeTo(300, 0.001));
      expect(sharedAdd.splitCount, 4);

      final catBudget = AssistantCommandParser.parse(
        'Müzik kategorisi bütçesini 250 TL yap',
      );
      expect(catBudget.action, AssistantActionType.setBudget);
      expect(catBudget.category, 'music');
      expect(catBudget.price, closeTo(250, 0.001));
    });
  });
}
