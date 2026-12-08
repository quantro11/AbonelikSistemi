import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:subscription_manager/database/app_database.dart';
import 'package:subscription_manager/models/payment.dart';
import 'package:subscription_manager/models/subscription.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    AppDatabase.overrideDatabasePath = inMemoryDatabasePath;
    await AppDatabase.instance.resetForTesting();
    await AppDatabase.instance.database;
  });

  tearDown(() async {
    await AppDatabase.instance.resetForTesting();
  });

  Subscription makeSub({
    int? id,
    String name = 'Netflix',
    double price = 100,
    String currency = 'TRY',
    String billingCycle = 'monthly',
    String status = Subscription.active,
    String category = 'video',
    DateTime? startDate,
  }) {
    return Subscription(
      id: id,
      name: name,
      price: price,
      currency: currency,
      billingCycle: billingCycle,
      startDate: startDate ?? DateTime(2026, 1, 15),
      status: status,
      category: category,
    );
  }

  test('insert + getSubscriptions döngüsü', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub(name: 'Spotify'));
    expect(id, greaterThan(0));

    final all = await db.getSubscriptions();
    expect(all, hasLength(1));
    expect(all.first.id, id);
    expect(all.first.name, 'Spotify');
    expect(all.first.category, 'video');
    expect(all.first.status, Subscription.active);
  });

  test('getActiveSubscriptions iptal edilmişleri dışlar', () async {
    final db = AppDatabase.instance;
    await db.insertSubscription(makeSub(name: 'Aktif'));
    await db.insertSubscription(
      makeSub(name: 'İptal', status: Subscription.cancelled),
    );

    final active = await db.getActiveSubscriptions();
    expect(active, hasLength(1));
    expect(active.first.name, 'Aktif');
  });

  test('cancel / reactivate durumu değiştirir', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub());

    await db.cancelSubscription(id);
    expect(await db.getActiveSubscriptions(), isEmpty);

    await db.reactivateSubscription(id);
    expect(await db.getActiveSubscriptions(), hasLength(1));
  });

  test('updateSubscription alanları günceller', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub(name: 'Eski Ad'));

    await db.updateSubscription(makeSub(id: id, name: 'Yeni Ad'));

    final all = await db.getSubscriptions();
    expect(all.single.name, 'Yeni Ad');
    expect(all.single.id, id);
  });

  test('getSubscriptionById kimliğe göre getirir', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub(name: 'Netflix'));

    expect((await db.getSubscriptionById(id))?.name, 'Netflix');
    expect(await db.getSubscriptionById(999), isNull);
  });

  test('getSubscriptionsByName harf duyarsız eşleşir', () async {
    final db = AppDatabase.instance;
    await db.insertSubscription(makeSub(name: 'Netflix'));
    await db.insertSubscription(makeSub(name: 'Spotify'));

    final matches = await db.getSubscriptionsByName('netflix');
    expect(matches, hasLength(1));
    expect(matches.single.name, 'Netflix');

    expect(await db.getSubscriptionsByName('Netflix'), hasLength(1));
    expect(await db.getSubscriptionsByName('Yok'), isEmpty);
  });

  test('deleteSubscription kaydı siler', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub());
    await db.deleteSubscription(id);
    expect(await db.getSubscriptions(), isEmpty);
  });

  test('getMonthlyTotalByCurrency para birimine göre toplar', () async {
    final db = AppDatabase.instance;
    await db.insertSubscription(makeSub(price: 100, currency: 'TRY'));
    await db.insertSubscription(makeSub(price: 200, currency: 'TRY'));
    await db.insertSubscription(
      makeSub(price: 1200, currency: 'USD', billingCycle: 'yearly'),
    );

    final totals = await db.getMonthlyTotalByCurrency();
    expect(totals['TRY'], closeTo(300, 0.001));
    expect(totals['USD'], closeTo(100, 0.001));
  });

  test('getMonthlyTotal seçili birime çevirir', () async {
    final db = AppDatabase.instance;
    // 300 TRY -> USD (0.029) -> 8.7 USD
    await db.insertSubscription(makeSub(price: 100, currency: 'TRY'));
    await db.insertSubscription(makeSub(price: 200, currency: 'TRY'));

    final total = await db.getMonthlyTotal(displayCurrency: 'USD');
    expect(total, closeTo(300 * 0.029, 0.001));
  });

  test('getUpcomingRenewals sadece aktif ve yaklaşanları döndürür', () async {
    final db = AppDatabase.instance;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Bugün yenilenecek (kalan 0 gün)
    await db.insertSubscription(
      makeSub(name: 'Bugün Yenilenen', startDate: today),
    );
    // Çok sonra yenilenecek
    await db.insertSubscription(
      makeSub(
        name: 'Uzak',
        startDate: DateTime(now.year, now.month + 1, now.day),
      ),
    );
    // İptal edilmiş, bugün yenilense de dahil edilmemeli
    await db.insertSubscription(
      makeSub(name: 'İptal', status: Subscription.cancelled, startDate: today),
    );

    final upcoming = await db.getUpcomingRenewals(3);
    expect(upcoming, hasLength(1));
    expect(upcoming.first.name, 'Bugün Yenilenen');
  });

  test('updateLastNotifiedDate kaydedilir', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub());
    final date = DateTime(2026, 5, 1);

    await db.updateLastNotifiedDate(id, date);

    final saved = (await db.getSubscriptions()).single;
    expect(saved.lastNotifiedDate, date);
  });

  test('insertPayment + getPaymentsForSubscription döngüsü', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub());

    await db.insertPayment(
      Payment(
        subscriptionId: id,
        amount: 100,
        currency: 'TRY',
        paidAt: DateTime(2026, 7, 20),
        note: 'İlk ödeme',
      ),
    );
    await db.insertPayment(
      Payment(
        subscriptionId: id,
        amount: 100,
        currency: 'TRY',
        paidAt: DateTime(2026, 8, 20),
      ),
    );

    final payments = await db.getPaymentsForSubscription(id);
    expect(payments, hasLength(2));
    expect(payments.first.paidAt, DateTime(2026, 8, 20));
    expect(payments.last.note, 'İlk ödeme');
    expect(payments.last.amount, closeTo(100, 0.001));
  });

  test('deletePayment kaydı siler', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub());
    final payId = await db.insertPayment(
      Payment(
        subscriptionId: id,
        amount: 100,
        currency: 'TRY',
        paidAt: DateTime(2026, 7, 20),
      ),
    );

    await db.deletePayment(payId);
    expect(await db.getPaymentsForSubscription(id), isEmpty);
  });

  test('deleteSubscription ödemeleri de siler', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub());
    await db.insertPayment(
      Payment(
        subscriptionId: id,
        amount: 100,
        currency: 'TRY',
        paidAt: DateTime(2026, 7, 20),
      ),
    );

    await db.deleteSubscription(id);
    expect(await db.getAllPayments(), isEmpty);
  });

  test('insertSubscription ilk fiyat geçmişi kaydını atar', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub(price: 99.9));

    final history = await db.getPriceHistoryForSubscription(id);
    expect(history, hasLength(1));
    expect(history.first.price, closeTo(99.9, 0.001));
    expect(history.first.subscriptionId, id);
  });

  test('updateSubscription fiyat değişince geçmişe kayıt ekler', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub(price: 100));

    // Fiyat değişti -> yeni kayıt
    await db.updateSubscription(makeSub(id: id, price: 120));
    // Para birimi değişti -> yeni kayıt
    await db.updateSubscription(
      makeSub(id: id, price: 120, currency: 'USD'),
    );
    // Sadece ad değişti -> kayıt eklenmemeli
    await db.updateSubscription(
      makeSub(id: id, price: 120, currency: 'USD', name: 'Yeni Ad'),
    );

    final history = await db.getPriceHistoryForSubscription(id);
    expect(history, hasLength(3));
    expect(history.map((h) => h.price).toList(), [100, 120, 120]);
    expect(history.last.currency, 'USD');
    expect(history.first.currency, 'TRY');
  });

  test('deleteSubscription fiyat geçmişini de siler', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(makeSub());
    await db.updateSubscription(makeSub(id: id, price: 150));

    expect(await db.getPriceHistoryForSubscription(id), hasLength(2));
    await db.deleteSubscription(id);
    expect(await db.getPriceHistoryForSubscription(id), isEmpty);
  });

  test('getSubscriptionsDueForReminder her aboneliğin reminderDays ayarını kullanır',
      () async {
    final db = AppDatabase.instance;
    final now = DateTime.now();
    final inFiveDays = DateTime(now.year, now.month, now.day + 5);

    // 7 gün önce uyar -> 5 gün kaldığı için dahil edilmeli
    await db.insertSubscription(Subscription(
      name: 'Erken Hatırlatma',
      price: 100,
      currency: 'TRY',
      billingCycle: 'monthly',
      startDate: inFiveDays,
      reminderDays: 7,
    ));
    // 3 gün önce uyar -> 5 gün kaldığı için henüz dahil edilmemeli
    await db.insertSubscription(Subscription(
      name: 'Standart Hatırlatma',
      price: 100,
      currency: 'TRY',
      billingCycle: 'monthly',
      startDate: inFiveDays,
      reminderDays: 3,
    ));

    final due = await db.getSubscriptionsDueForReminder();
    expect(due, hasLength(1));
    expect(due.single.name, 'Erken Hatırlatma');
  });

  test('getAllPriceHistory tüm aboneliklerin fiyat geçmişini döndürür', () async {
    final db = AppDatabase.instance;
    final id1 = await db.insertSubscription(makeSub(name: 'A', price: 100));
    await db.updateSubscription(makeSub(id: id1, name: 'A', price: 150));
    await db.insertSubscription(makeSub(name: 'B', price: 50));

    final allHistory = await db.getAllPriceHistory();
    expect(allHistory, hasLength(3));
  });

  test('yeni alanlar (paylaşım, kart, not, iptal URL, kullanım kontrolü) ve onaylar', () async {
    final db = AppDatabase.instance;
    final id = await db.insertSubscription(Subscription(
      name: 'Netflix Aile',
      price: 400,
      currency: 'TRY',
      billingCycle: 'quarterly',
      startDate: DateTime(2026, 1, 1),
      splitCount: 4,
      paymentMethod: 'Enpara •••• 1234',
      notes: 'Ortak ödeme',
      cancelUrl: 'https://netflix.com/account',
      reviewIntervalDays: 30,
    ));

    final saved = (await db.getSubscriptionById(id))!;
    expect(saved.billingCycle, 'quarterly');
    expect(saved.splitCount, 4);
    expect(saved.paymentMethod, 'Enpara •••• 1234');
    expect(saved.notes, 'Ortak ödeme');
    expect(saved.cancelUrl, 'https://netflix.com/account');
    expect(saved.reviewIntervalDays, 30);

    await db.confirmRenewalPayment(saved, paidAt: DateTime(2026, 4, 1));
    final payments = await db.getPaymentsForSubscription(id);
    expect(payments, hasLength(1));
    expect(payments.single.amount, closeTo(100, 0.001));
    expect(payments.single.note, contains('1/4'));

    await db.markSubscriptionReviewed(id, reviewedAt: DateTime(2026, 4, 2));
    final reviewed = (await db.getSubscriptionById(id))!;
    expect(reviewed.lastReviewedAt, DateTime(2026, 4, 2));
  });
}
