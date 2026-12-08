import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:subscription_manager/database/app_database.dart';
import 'package:subscription_manager/models/subscription.dart';
import 'package:subscription_manager/services/bank_statement_import_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppDatabase.overrideDatabasePath = inMemoryDatabasePath;
    await AppDatabase.instance.resetForTesting();
    await AppDatabase.instance.database;
  });

  tearDown(() async {
    await AppDatabase.instance.resetForTesting();
  });

  test('noktalı virgüllü Türkçe banka ekstresinden tekrarlayan abonelikleri tespit eder',
      () {
    const csv = '''
Hesap No: TR12 0001 0002
Dönem: Ekim-Aralık 2026

Tarih;Açıklama;Tutar;Para Birimi
05.10.2026;IYZICO / NETFLIX.COM AMSTERDAM;-189,99;TRY
10.10.2026;MIGROS MARKET ISTANBUL;-642,50;TRY
12.10.2026;GOOGLE *YOUTUBE PREMIUM;-79,99;TRY
15.10.2026;MAAS ODEMESI;45.000,00;TRY
05.11.2026;NETFLIX.COM *9821;-189,99;TRY
12.11.2026;GOOGLE *YOUTUBE PREMIUM;-79,99;TRY
05.12.2026;NETFLIX.COM *9821;-189,99;TRY
12.12.2026;GOOGLE *YOUTUBE PREMIUM;-79,99;TRY
''';

    final res = BankStatementImportService.analyzeCsv(csv);
    expect(res.candidates.map((c) => c.name), containsAll(['Netflix', 'YouTube Premium']));
    // Tek seferlik market ve maaş girişi abonelik adayı olmamalı
    expect(res.candidates.any((c) => c.name.toLowerCase().contains('migros')), isFalse);
    expect(res.candidates.any((c) => c.name.toLowerCase().contains('maas')), isFalse);

    final netflix = res.candidates.firstWhere((c) => c.name == 'Netflix');
    expect(netflix.billingCycle, 'monthly');
    expect(netflix.price, closeTo(189.99, 0.001));
    expect(netflix.matchedTransactions, hasLength(3));
    expect(netflix.confidence, greaterThanOrEqualTo(0.85));
    expect(netflix.isDuplicate, isFalse);
  });

  test('mevcut abonelikle çakışmayı yakalar ve mükerrer kayıt oluşturmadan ödemeleri ekler',
      () async {
    final db = AppDatabase.instance;
    final existingId = await db.insertSubscription(Subscription(
      name: 'Netflix',
      price: 189.99,
      currency: 'TRY',
      billingCycle: 'monthly',
      startDate: DateTime(2026, 9, 5),
      category: 'video',
    ));

    const csv = '''
Date,Description,Debit,Currency
2026-10-05,NETFLIX.COM,189.99,TRY
2026-11-05,NETFLIX.COM,189.99,TRY
2026-10-18,OPENAI *CHATGPT,20.00,USD
2026-11-18,OPENAI *CHATGPT,20.00,USD
''';

    final existing = await db.getSubscriptions();
    final analysis = BankStatementImportService.analyzeCsv(
      csv,
      existingSubscriptions: existing,
    );

    final netflixDraft =
        analysis.candidates.firstWhere((c) => c.name == 'Netflix');
    expect(netflixDraft.isDuplicate, isTrue);
    expect(netflixDraft.existingSubscriptionId, existingId);

    final chatgptDraft =
        analysis.candidates.firstWhere((c) => c.name == 'ChatGPT Plus');
    expect(chatgptDraft.isDuplicate, isFalse);
    expect(chatgptDraft.currency, 'USD');

    final commitRes = await BankStatementImportService.commitDrafts(
      analysis.candidates,
      sourceLabel: 'ekstre.csv',
    );
    expect(commitRes.addedSubscriptions, 1);
    expect(commitRes.skippedDuplicates, 1);
    expect(commitRes.addedPayments, 4);

    // Aynı dosya ikinci kez işlenirse ne abonelik ne ödeme çoğalır
    final secondCommit = await BankStatementImportService.commitDrafts(
      analysis.candidates,
      sourceLabel: 'ekstre.csv',
    );
    expect(secondCommit.addedSubscriptions, 0);
    expect(secondCommit.addedPayments, 0);
    expect(await db.getSubscriptions(), hasLength(2));
    expect(await db.getAllPayments(), hasLength(4));

    final audit = await BankStatementImportService.getAuditHistory();
    expect(audit, hasLength(2));
    expect(audit.first.sourceLabel, 'ekstre.csv');
  });

  test('haftalık ve 3 aylık tekrar aralıklarını ayırt eder', () {
    const csv = '''
Tarih;Açıklama;Tutar;Para Birimi
2026-10-01;GAZETE HAFTALIK BAYI;-35.00;TRY
2026-10-08;GAZETE HAFTALIK BAYI;-35.00;TRY
2026-10-15;GAZETE HAFTALIK BAYI;-35.00;TRY
2026-04-01;BULUT YAZILIM A.S.;-450.00;TRY
2026-07-01;BULUT YAZILIM A.S.;-450.00;TRY
''';
    final res = BankStatementImportService.analyzeCsv(csv);
    final weekly = res.candidates.firstWhere((c) => c.billingCycle == 'weekly');
    final quarterly =
        res.candidates.firstWhere((c) => c.billingCycle == 'quarterly');
    expect(weekly.name, contains('Gazete'));
    expect(quarterly.name, contains('Bulut'));
  });
}
