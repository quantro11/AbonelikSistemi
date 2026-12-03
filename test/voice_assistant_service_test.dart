import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:subscription_manager/database/app_database.dart';
import 'package:subscription_manager/models/subscription.dart';
import 'package:subscription_manager/services/assistant_command_parser.dart';
import 'package:subscription_manager/services/pin_lock_service.dart';
import 'package:subscription_manager/services/voice_assistant_service.dart';
import 'package:subscription_manager/theme/theme_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppDatabase.overrideDatabasePath = inMemoryDatabasePath;
    await AppDatabase.instance.resetForTesting();
    await AppDatabase.instance.database;
    await CurrencyConverter.load();
    await ThemeController.instance.load();
  });

  tearDown(() async {
    await AppDatabase.instance.resetForTesting();
  });

  test(
    'Siri ile YouTube ekleme ve "youtube aboneliğini sil" komutu uçtan uca çalışır',
    () async {
      final service = VoiceAssistantService.instance;

      final addRes = await service.executeCommand(
        'Hey Siri Abonelik Yöneticisinde YouTube aboneliği ekle',
        source: 'siri',
      );
      expect(addRes.success, isTrue);
      expect(addRes.action, AssistantActionType.addSubscription);

      final afterAdd = await AppDatabase.instance.getSubscriptions();
      expect(afterAdd, hasLength(1));
      expect(afterAdd.single.name, 'YouTube Premium');

      final delRes = await service.executeCommand(
        'hey siri abonelik yöneicisinde youtube aboneliğini sil',
        source: 'siri',
      );
      expect(delRes.success, isTrue);
      expect(delRes.action, AssistantActionType.deleteSubscription);
      expect(delRes.spokenResponse, contains('YouTube Premium'));
      expect(await AppDatabase.instance.getSubscriptions(), isEmpty);
    },
  );

  test('Siri “YouTube aboneliğini kaldır” komutunu tam yetkiyle yürütür',
      () async {
    final service = VoiceAssistantService.instance;
    await service.executeCommand('YouTube aboneliği ekle', source: 'siri');

    final result = await service.executeCommand(
      'Hey Siri, Abonelik Yöneticisindeki YouTube aboneliğimi kaldır',
      source: 'siri',
    );

    expect(result.success, isTrue);
    expect(result.action, AssistantActionType.deleteSubscription);
    expect(await AppDatabase.instance.getSubscriptions(), isEmpty);
  });

  test(
    'Google Assistant derin bağlantısı ile ekleme, fiyat güncelleme, zam analizi, ödeme ve iptal döngüsü',
    () async {
      final service = VoiceAssistantService.instance;

      // 1) Özel tutarla abonelik ekle
      final add = await service.executeCommand(
        'Aylık 150 TL Exxen aboneliği ekle',
        source: 'google_assistant',
      );
      expect(add.success, isTrue);

      // 2) Fiyat güncelle -> fiyat geçmişi otomatik oluşmalı
      final upd = await service.executeCommand(
        'Exxen fiyatını 200 TL yap',
        source: 'google_assistant',
      );
      expect(upd.success, isTrue);

      // 3) Zam analizini sorgula
      final hike = await service.executeCommand(
        'Zam gelen abonelikler hangileri?',
        source: 'google_assistant',
      );
      expect(hike.success, isTrue);
      expect(hike.spokenResponse, contains('Exxen'));

      // 4) Ödeme kaydet ve son ödemeyi sil
      final pay = await service.executeCommand('Exxen ödemesini kaydet');
      expect(pay.success, isTrue);
      expect(await AppDatabase.instance.getAllPayments(), hasLength(1));

      final undoPay = await service.executeCommand('Exxen son ödemesini sil');
      expect(undoPay.success, isTrue);
      expect(await AppDatabase.instance.getAllPayments(), isEmpty);

      // 5) İptal et -> yeniden aktif et -> derin bağlantıyla sil
      final cancel = await service.executeCommand('Exxen aboneliğini iptal et');
      expect(cancel.success, isTrue);
      expect((await AppDatabase.instance.getActiveSubscriptions()), isEmpty);

      final reactivate =
          await service.executeCommand('Exxen aboneliğini aktif et');
      expect(reactivate.success, isTrue);
      expect(
        (await AppDatabase.instance.getActiveSubscriptions()),
        hasLength(1),
      );

      final deepLinkDel = await service.executeDeepLinkUri(
        'subscriptionmanager://assistant?action=delete&name=Exxen&source=google_assistant',
      );
      expect(deepLinkDel.success, isTrue);
      expect(await AppDatabase.instance.getSubscriptions(), isEmpty);
    },
  );

  test('Bütçe, döviz kuru, para birimi ve tema ayarları sesle değiştirilir',
      () async {
    final service = VoiceAssistantService.instance;

    await service.executeCommand('Aylık bütçeyi 1200 TL yap');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('monthly_budget'), closeTo(1200, 0.001));

    await service.executeCommand('Dolar kurunu 36,50 yap');
    expect(CurrencyConverter.usdToTryRate, closeTo(36.50, 0.001));

    await service.executeCommand('Para birimini dolar yap');
    expect(prefs.getString('display_currency'), 'USD');

    await service.executeCommand('Karanlık modu aç');
    expect(ThemeController.instance.value, ThemeMode.dark);
  });

  test('Tam Yetki kapatıldığında yıkıcı işlemler engellenir, sorgular çalışır',
      () async {
    final service = VoiceAssistantService.instance;
    await AppDatabase.instance.insertSubscription(Subscription(
      name: 'Netflix',
      price: 189.99,
      currency: 'TRY',
      billingCycle: 'monthly',
      startDate: DateTime(2026, 1, 15),
    ));

    await service.setFullAccessEnabled(false);

    final blockedDelete = await service.executeCommand(
      'Netflix aboneliğini sil',
      source: 'siri',
    );
    expect(blockedDelete.success, isFalse);
    expect(await AppDatabase.instance.getSubscriptions(), hasLength(1));

    final summaryAllowed = await service.executeCommand(
      'Aylık toplam giderim ne kadar?',
      source: 'siri',
    );
    expect(summaryAllowed.success, isTrue);

    await service.setFullAccessEnabled(true);
    final allowedDelete = await service.executeCommand(
      'Netflix aboneliğini sil',
      source: 'siri',
    );
    expect(allowedDelete.success, isTrue);
    expect(await AppDatabase.instance.getSubscriptions(), isEmpty);
  });

  test('PIN kilidi açıkken varsayılan PIN atlama yetkisi ve kilit davranışı',
      () async {
    final service = VoiceAssistantService.instance;
    await PinLockService.setPin('1234');
    await AppDatabase.instance.insertSubscription(Subscription(
      name: 'Spotify',
      price: 59.99,
      currency: 'TRY',
      billingCycle: 'monthly',
      startDate: DateTime(2026, 1, 15),
    ));

    // Varsayılan olarak bypassPin = true -> Siri komutu çalışır
    final okWithBypass = await service.executeCommand(
      'Aylık toplam giderim ne kadar?',
      source: 'siri',
    );
    expect(okWithBypass.success, isTrue);
    expect(okWithBypass.bypassedPin, isTrue);

    // bypassPin kapatılırsa dış asistan PIN uyarısı döndürür
    await service.setBypassPinEnabled(false);
    final blockedByPin = await service.executeCommand(
      'Spotify aboneliğini sil',
      source: 'siri',
    );
    expect(blockedByPin.success, isFalse);
    expect(blockedByPin.requiresPinUnlock, isTrue);
    expect(await AppDatabase.instance.getSubscriptions(), hasLength(1));

    final history = await service.getHistory();
    expect(history.length, greaterThanOrEqualTo(2));
  });
}
