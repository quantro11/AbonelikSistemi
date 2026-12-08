import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/payment.dart';
import '../models/price_history.dart';
import '../models/subscription.dart';

/// Yerel SQLite veritabanı katmanı.
/// Tüm CRUD işlemleri ve aylık toplam maliyet hesapları burada yapılır.
class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  /// Şema sürümü. Değişiklik yapıldığında bir üst sayıya çekilir ve
  /// [onUpgrade] içine eski sürümden gelen migration'lar eklenir.
  static const int schemaVersion = 6;

  /// Testlerde normal dosya yolunu geçersiz kılar (örn. `:memory:`).
  @visibleForTesting
  static String? overrideDatabasePath;

  Database? _db;

  Future<Database> get database async {
    _db ??= await _initDb();
    return _db!;
  }

  /// Test sonrası veritabanını kapatıp sıfırlar.
  @visibleForTesting
  Future<void> resetForTesting() async {
    await _db?.close();
    _db = null;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    return openDatabase(
      overrideDatabasePath ?? join(dbPath, 'subscriptions.db'),
      version: schemaVersion,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE subscriptions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            price REAL NOT NULL,
            currency TEXT NOT NULL,
            billing_cycle TEXT NOT NULL,
            start_date TEXT NOT NULL,
            last_notified_date TEXT,
            status TEXT NOT NULL DEFAULT 'active',
            category TEXT NOT NULL DEFAULT 'other',
            trial_end_date TEXT,
            reminder_days INTEGER NOT NULL DEFAULT 3,
            custom_cycle_days INTEGER,
            split_count INTEGER NOT NULL DEFAULT 1,
            payment_method TEXT,
            notes TEXT,
            cancel_url TEXT,
            review_interval_days INTEGER,
            last_reviewed_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE payments (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            subscription_id INTEGER NOT NULL,
            amount REAL NOT NULL,
            currency TEXT NOT NULL,
            paid_at TEXT NOT NULL,
            note TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE price_history (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            subscription_id INTEGER NOT NULL,
            price REAL NOT NULL,
            currency TEXT NOT NULL,
            changed_at TEXT NOT NULL
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE subscriptions ADD COLUMN status TEXT NOT NULL DEFAULT 'active'",
          );
        }
        if (oldVersion < 3) {
          await db.execute(
            "ALTER TABLE subscriptions ADD COLUMN category TEXT NOT NULL DEFAULT 'other'",
          );
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN trial_end_date TEXT',
          );
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN reminder_days INTEGER NOT NULL DEFAULT 3',
          );
        }
        if (oldVersion < 4) {
          await db.execute('''
            CREATE TABLE payments (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              subscription_id INTEGER NOT NULL,
              amount REAL NOT NULL,
              currency TEXT NOT NULL,
              paid_at TEXT NOT NULL,
              note TEXT
            )
          ''');
        }
        if (oldVersion < 5) {
          await db.execute('''
            CREATE TABLE price_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              subscription_id INTEGER NOT NULL,
              price REAL NOT NULL,
              currency TEXT NOT NULL,
              changed_at TEXT NOT NULL
            )
          ''');
        }
        if (oldVersion < 6) {
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN custom_cycle_days INTEGER',
          );
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN split_count INTEGER NOT NULL DEFAULT 1',
          );
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN payment_method TEXT',
          );
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN notes TEXT',
          );
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN cancel_url TEXT',
          );
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN review_interval_days INTEGER',
          );
          await db.execute(
            'ALTER TABLE subscriptions ADD COLUMN last_reviewed_at TEXT',
          );
        }
      },
    );
  }

  // ---------- CREATE ----------

  Future<int> insertSubscription(
    Subscription subscription, {
    bool recordInitialPriceHistory = true,
  }) async {
    final db = await database;
    final id = await db.insert(
      'subscriptions',
      subscription.toMap()..remove('id'),
    );
    if (id != 0 && recordInitialPriceHistory) {
      // İlk fiyat kaydını at; geçmiş grafiği bunun üzerine kurulur.
      await insertPriceHistory(PriceHistory(
        subscriptionId: id,
        price: subscription.price,
        currency: subscription.currency,
        changedAt: DateTime.now(),
      ));
    }
    return id;
  }

  // ---------- READ ----------

  Future<List<Subscription>> getSubscriptions() async {
    final db = await database;
    final rows = await db.query('subscriptions', orderBy: 'name COLLATE NOCASE ASC');
    return rows.map(Subscription.fromMap).toList();
  }

  /// Sadece aktif (iptal edilmemiş) abonelikler.
  Future<List<Subscription>> getActiveSubscriptions() async {
    final subscriptions = await getSubscriptions();
    return subscriptions.where((s) => !s.isCancelled).toList();
  }

  /// Belirtilen kimliğe sahip aboneliği getirir (yoksa null).
  Future<Subscription?> getSubscriptionById(int id) async {
    final matches = (await getSubscriptions()).where((s) => s.id == id).toList();
    return matches.isEmpty ? null : matches.first;
  }

  /// Adı (harf duyarlılığı olmadan) verilen isimle birebir aynı olan
  /// abonelikler. Kopya kayıt uyarısı için kullanılır.
  Future<List<Subscription>> getSubscriptionsByName(String name) async {
    final query = name.trim().toLowerCase();
    final subscriptions = await getSubscriptions();
    return subscriptions
        .where((s) => s.name.trim().toLowerCase() == query)
        .toList();
  }

  /// Yenilenmesine [withinDays] gün veya daha az kalmış **aktif**
  /// abonelikler, yenileme tarihine göre sıralı.
  Future<List<Subscription>> getUpcomingRenewals(int withinDays) async {
    final subscriptions = await getActiveSubscriptions();
    return subscriptions
        .where((s) => s.daysUntilRenewal <= withinDays)
        .toList()
      ..sort((a, b) => a.daysUntilRenewal.compareTo(b.daysUntilRenewal));
  }

  /// Her aboneliğin kendi [Subscription.reminderDays] ayarına göre
  /// bildirim zamanı gelmiş **aktif** abonelikler.
  Future<List<Subscription>> getSubscriptionsDueForReminder() async {
    final subscriptions = await getActiveSubscriptions();
    return subscriptions
        .where((s) => s.daysUntilRenewal <= s.reminderDays)
        .toList()
      ..sort((a, b) => a.daysUntilRenewal.compareTo(b.daysUntilRenewal));
  }

  /// Her para birimi için aylık baza indirgenmiş toplam (sadece aktif olanlar).
  Future<Map<String, double>> getMonthlyTotalByCurrency() async {
    final subscriptions = await getActiveSubscriptions();
    final totals = <String, double>{};
    for (final s in subscriptions) {
      totals[s.currency] = (totals[s.currency] ?? 0) + s.monthlyEquivalent;
    }
    return totals;
  }

  /// [displayCurrency] cinsinden aylık toplam gider.
  /// Yıllık abonelikler /12 ile aylık baza indirgenir.
  Future<double> getMonthlyTotal({required String displayCurrency}) async {
    final totals = await getMonthlyTotalByCurrency();
    var total = 0.0;
    totals.forEach((from, amount) {
      total += CurrencyConverter.convert(amount, from, displayCurrency);
    });
    return total;
  }

  // ---------- UPDATE ----------

  Future<int> updateSubscription(Subscription subscription) async {
    final db = await database;
    final old = await getSubscriptionById(subscription.id!);
    final result = await db.update(
      'subscriptions',
      subscription.toMap()..remove('id'),
      where: 'id = ?',
      whereArgs: [subscription.id],
    );
    // Fiyat ya da para birimi değiştiyse fiyat geçmişine yeni kayıt ekle.
    final priceOrCurrencyChanged = old != null &&
        (old.price != subscription.price ||
            old.currency != subscription.currency);
    if (priceOrCurrencyChanged) {
      await insertPriceHistory(PriceHistory(
        subscriptionId: subscription.id!,
        price: subscription.price,
        currency: subscription.currency,
        changedAt: DateTime.now(),
      ));
    }
    return result;
  }

  /// Aynı gün birden fazla bildirim gönderilmemesi için kullanılır.
  Future<void> updateLastNotifiedDate(int id, DateTime date) async {
    final db = await database;
    await db.update(
      'subscriptions',
      {'last_notified_date': date.toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Aboneliği iptal eder: toplam gider ve bildirimlere dahil edilmez.
  Future<void> cancelSubscription(int id) async {
    final db = await database;
    await db.update(
      'subscriptions',
      {'status': Subscription.cancelled},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// İptal edilmiş aboneliği tekrar aktif eder.
  Future<void> reactivateSubscription(int id) async {
    final db = await database;
    await db.update(
      'subscriptions',
      {'status': Subscription.active},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Kullanım/iptal kontrolünü onaylandı olarak işaretler.
  Future<void> markSubscriptionReviewed(int id, {DateTime? reviewedAt}) async {
    final db = await database;
    await db.update(
      'subscriptions',
      {'last_reviewed_at': (reviewedAt ?? DateTime.now()).toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Tek dokunuşla yenileme ödemesini kaydeder (varsa ortak pay tutarıyla).
  Future<int> confirmRenewalPayment(
    Subscription subscription, {
    DateTime? paidAt,
    String? note,
  }) async {
    final effectiveNote = note ??
        (subscription.isShared
            ? 'Yenileme onayı (1/${subscription.effectiveSplitCount} pay)'
            : 'Yenileme onayı');
    return insertPayment(
      Payment(
        subscriptionId: subscription.id!,
        amount: double.parse(subscription.effectivePrice.toStringAsFixed(2)),
        currency: subscription.currency,
        paidAt: paidAt ?? DateTime.now(),
        note: effectiveNote,
      ),
    );
  }

  // ---------- DELETE ----------

  Future<int> deleteSubscription(int id) async {
    final db = await database;
    await db.delete('payments', where: 'subscription_id = ?', whereArgs: [id]);
    await db.delete('price_history',
        where: 'subscription_id = ?', whereArgs: [id]);
    return db.delete('subscriptions', where: 'id = ?', whereArgs: [id]);
  }

  /// Tüm verileri siler (yedekten "değiştir" modunda geri yükleme için).
  Future<void> deleteAllData() async {
    final db = await database;
    await db.delete('payments');
    await db.delete('price_history');
    await db.delete('subscriptions');
  }

  // ---------- ÖDEMELER (payment history) ----------

  Future<int> insertPayment(Payment payment) async {
    final db = await database;
    return db.insert('payments', {
      'subscription_id': payment.subscriptionId,
      'amount': payment.amount,
      'currency': payment.currency,
      'paid_at': payment.paidAt.toIso8601String(),
      'note': payment.note,
    });
  }

  /// Bir aboneliğin tüm ödemeleri, en yenisi üstte olacak şekilde.
  Future<List<Payment>> getPaymentsForSubscription(int subscriptionId) async {
    final db = await database;
    final rows = await db.query(
      'payments',
      where: 'subscription_id = ?',
      whereArgs: [subscriptionId],
      orderBy: 'paid_at DESC, id DESC',
    );
    return rows.map(Payment.fromMap).toList();
  }

  /// Tüm ödemeler (yedekleme ve istatistik için).
  Future<List<Payment>> getAllPayments() async {
    final db = await database;
    final rows = await db.query('payments', orderBy: 'paid_at DESC, id DESC');
    return rows.map(Payment.fromMap).toList();
  }

  Future<int> deletePayment(int id) async {
    final db = await database;
    return db.delete('payments', where: 'id = ?', whereArgs: [id]);
  }

  // ---------- FİYAT GEÇMİŞİ (price history) ----------

  Future<int> insertPriceHistory(PriceHistory history) async {
    final db = await database;
    return db.insert('price_history', history.toMap()..remove('id'));
  }

  /// Bir aboneliğin fiyat geçmişi, en eskisi üstte olacak şekilde.
  Future<List<PriceHistory>> getPriceHistoryForSubscription(
    int subscriptionId,
  ) async {
    final db = await database;
    final rows = await db.query(
      'price_history',
      where: 'subscription_id = ?',
      whereArgs: [subscriptionId],
      orderBy: 'changed_at ASC, id ASC',
    );
    return rows.map(PriceHistory.fromMap).toList();
  }

  /// Tüm aboneliklerin fiyat geçmişi (yedekleme ve zam analizi için).
  Future<List<PriceHistory>> getAllPriceHistory() async {
    final db = await database;
    final rows = await db.query(
      'price_history',
      orderBy: 'changed_at ASC, id ASC',
    );
    return rows.map(PriceHistory.fromMap).toList();
  }
}
