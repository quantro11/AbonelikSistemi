import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:subscription_manager/database/app_database.dart';
import 'package:subscription_manager/models/categories.dart';
import 'package:subscription_manager/models/subscription.dart';
import 'package:subscription_manager/services/export_service.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    CategoryCatalog.clearInMemory();
    AppDatabase.overrideDatabasePath = inMemoryDatabasePath;
    await AppDatabase.instance.resetForTesting();
    await AppDatabase.instance.database;
  });

  tearDown(() async {
    CategoryCatalog.clearInMemory();
    await AppDatabase.instance.resetForTesting();
  });

  test('özel kategori eklenir, güncellenir, silinir ve kalıcı saklanır',
      () async {
    await CategoryCatalog.load();
    expect(CategoryCatalog.all, hasLength(CategoryCatalog.builtIn.length));

    final added = await CategoryCatalog.addCustom(
      label: 'Yapay Zeka',
      iconId: 'ai',
      colorValue: const Color(0xFF3949AB).toARGB32(),
    );
    expect(added.key, 'custom_yapay_zeka');
    expect(added.isCustom, isTrue);
    expect(CategoryCatalog.byKey(added.key).label, 'Yapay Zeka');

    // Yeniden yüklendiğinde korunur
    CategoryCatalog.clearInMemory();
    await CategoryCatalog.load();
    expect(CategoryCatalog.custom, hasLength(1));
    expect(CategoryCatalog.byKey(added.key).iconId, 'ai');

    await CategoryCatalog.updateCustom(
      added.key,
      label: 'AI Araçları',
      iconId: 'code',
      colorValue: const Color(0xFF00897B).toARGB32(),
    );
    expect(CategoryCatalog.byKey(added.key).label, 'AI Araçları');
    expect(CategoryCatalog.byKey(added.key).iconId, 'code');

    await CategoryCatalog.deleteCustom(added.key);
    expect(CategoryCatalog.custom, isEmpty);
    // Silinen anahtar güvenli biçimde Diğer'e düşer
    expect(CategoryCatalog.byKey(added.key).key, 'other');
  });

  test('JSON v2 yedeği özel kategorileri yedekler ve geri yükler', () async {
    final created = await CategoryCatalog.addCustom(
      label: 'Eğitim',
      iconId: 'school',
      colorValue: const Color(0xFF8E24AA).toARGB32(),
    );
    await AppDatabase.instance.insertSubscription(Subscription(
      name: 'Coursera',
      price: 49,
      currency: 'USD',
      billingCycle: 'monthly',
      startDate: DateTime(2026, 1, 10),
      category: created.key,
    ));

    final jsonStr = await ExportService.buildBackupJson();
    final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
    expect(decoded['custom_categories'], hasLength(1));

    await CategoryCatalog.deleteCustom(created.key);
    expect(CategoryCatalog.custom, isEmpty);

    final parsed = ExportService.parseBackupJson(jsonStr);
    await ExportService.restoreBackupData(parsed, replace: true);

    expect(CategoryCatalog.custom, hasLength(1));
    expect(CategoryCatalog.custom.single.label, 'Eğitim');
    expect(CategoryCatalog.custom.single.iconId, 'school');
  });
}
