import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:subscription_manager/database/app_database.dart';
import 'package:subscription_manager/models/categories.dart';
import 'package:subscription_manager/models/subscription.dart';
import 'package:subscription_manager/screens/add_subscription_screen.dart';
import 'package:subscription_manager/screens/bank_import_screen.dart';
import 'package:subscription_manager/screens/calendar_screen.dart';
import 'package:subscription_manager/screens/dashboard_screen.dart';
import 'package:subscription_manager/screens/insights_screen.dart';
import 'package:subscription_manager/screens/pin_lock_screen.dart';
import 'package:subscription_manager/screens/settings_screen.dart';
import 'package:subscription_manager/screens/subscription_detail_screen.dart';
import 'package:subscription_manager/screens/voice_assistant_screen.dart';
import 'package:subscription_manager/services/biometric_auth_service.dart';
import 'package:subscription_manager/services/category_budget_service.dart';
import 'package:subscription_manager/services/notification_service.dart';
import 'package:subscription_manager/services/pin_lock_service.dart';
import 'package:subscription_manager/services/voice_assistant_service.dart';

void main() {
  const MethodChannel notificationsChannel =
      MethodChannel('dexterous.com/flutter/local_notifications');
  const MethodChannel homeWidgetChannel = MethodChannel('home_widget');
  const MethodChannel assistantChannel =
      MethodChannel(VoiceAssistantService.channelName);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({'welcome_seen': true});
    await CategoryCatalog.load();
    await CurrencyConverter.load();
    BiometricAuthService.overrideIsSupported = () async => false;
    BiometricAuthService.overrideAuthenticate = null;
    NotificationService.overrideNotificationsPermissionGranted = () async => true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(notificationsChannel, (call) async {
      if (call.method == 'areNotificationsEnabled' ||
          call.method == 'initialize') {
        return true;
      }
      if (call.method == 'pendingNotificationRequests' ||
          call.method == 'getActiveNotifications') {
        return <Map<String, Object?>>[];
      }
      return null;
    });
    messenger.setMockMethodCallHandler(homeWidgetChannel, (call) async => true);
    messenger.setMockMethodCallHandler(assistantChannel, (call) async => true);
    AppDatabase.overrideDatabasePath = inMemoryDatabasePath;
    await AppDatabase.instance.resetForTesting();
    await AppDatabase.instance.database;
  });

  tearDown(() async {
    BiometricAuthService.overrideIsSupported = null;
    BiometricAuthService.overrideAuthenticate = null;
    NotificationService.overrideNotificationsPermissionGranted = null;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(notificationsChannel, null);
    messenger.setMockMethodCallHandler(homeWidgetChannel, null);
    messenger.setMockMethodCallHandler(assistantChannel, null);
    await AppDatabase.instance.resetForTesting();
  });

  Future<void> pumpApp(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(412, 892),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  testWidgets('Dashboard telefon görünümü toplam gider, onay ve kart filtresi gösterir',
      (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await AppDatabase.instance.insertSubscription(Subscription(
      name: 'Netflix Aile',
      price: 400,
      currency: 'TRY',
      billingCycle: 'monthly',
      splitCount: 4,
      paymentMethod: 'Enpara •••• 1234',
      startDate: today,
      category: 'video',
    ));

    await pumpApp(tester, const DashboardScreen());

    expect(find.text('Aylık Toplam Gider'), findsOneWidget);
    expect(find.textContaining('100.00 TRY'), findsAtLeastNWidgets(1));
    expect(find.text('Ödendi'), findsOneWidget);
    expect(find.text('Enpara •••• 1234'), findsOneWidget);

    await tester.tap(find.text('Enpara •••• 1234'));
    await tester.pumpAndSettle();
    expect(find.text('Filtreyi Kaldır'), findsOneWidget);

    await tester.tap(find.text('Ödendi'));
    await tester.pumpAndSettle();
    expect(await AppDatabase.instance.getAllPayments(), hasLength(1));
    expect(find.text('Ödendi'), findsNothing);
  });

  testWidgets('Dashboard tablet genişliğinde çift sütun master-detail düzeni açar',
      (tester) async {
    await AppDatabase.instance.insertSubscription(Subscription(
      name: 'Spotify',
      price: 59.99,
      currency: 'TRY',
      billingCycle: 'monthly',
      paymentMethod: 'Apple Pay',
      notes: 'Öğrenci planı',
      startDate: DateTime(2026, 1, 15),
      category: 'music',
    ));

    await pumpApp(
      tester,
      const DashboardScreen(),
      size: const Size(1100, 800),
    );

    expect(find.byType(VerticalDivider), findsOneWidget);
    expect(find.text('Öğrenci planı'), findsOneWidget);
    expect(find.text('Ödemeyi Onayla (Tek Dokunuş)'), findsOneWidget);
  });

  testWidgets('AddSubscriptionScreen özel döngü, paylaşım ve fatura ayrıştırıcıyı çalıştırır',
      (tester) async {
    await pumpApp(tester, const AddSubscriptionScreen());

    await tester.tap(find.text('Fatura / SMS Metninden Hızlı Doldur'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      '05.12.2026 tarihinde SPOTIFY 3 aylık 179,97 TL',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Formu Otomatik Doldur'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, 'Spotify'), findsOneWidget);
    expect(find.text('3 Aylık'), findsOneWidget);
  });

  testWidgets('SubscriptionDetailScreen tek dokunuşla ödeme onaylar',
      (tester) async {
    final id = await AppDatabase.instance.insertSubscription(Subscription(
      name: 'Claude Pro',
      price: 20,
      currency: 'USD',
      billingCycle: 'monthly',
      paymentMethod: 'Wise •••• 9876',
      cancelUrl: 'https://claude.ai/settings',
      startDate: DateTime(2026, 1, 1),
      category: 'software',
    ));
    final sub = (await AppDatabase.instance.getSubscriptionById(id))!;

    await pumpApp(tester, SubscriptionDetailScreen(subscription: sub));

    expect(find.text('Wise •••• 9876'), findsOneWidget);
    await tester.tap(find.text('Ödemeyi Onayla (Tek Dokunuş)'));
    await tester.pumpAndSettle();
    expect(await AppDatabase.instance.getAllPayments(), hasLength(1));
  });

  testWidgets('InsightsScreen kategori bütçelerini ve istatistik kartlarını gösterir',
      (tester) async {
    await AppDatabase.instance.insertSubscription(Subscription(
      name: 'YouTube Premium',
      price: 80,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'video',
      startDate: DateTime(2026, 1, 1),
    ));
    await CategoryBudgetService.setLimit('video', 50);

    await pumpApp(tester, const InsightsScreen());

    expect(find.text('Kategori Bazlı Bütçeler'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('12 Aylık Ödeme Projeksiyonu'),
      300,
    );
    expect(find.text('12 Aylık Ödeme Projeksiyonu'), findsOneWidget);
  });

  testWidgets('CalendarScreen yenileme takvimini çizer', (tester) async {
    final now = DateTime.now();
    await AppDatabase.instance.insertSubscription(Subscription(
      name: 'Haftalık Yayın',
      price: 25,
      currency: 'TRY',
      billingCycle: 'weekly',
      startDate: DateTime(now.year, now.month, 1),
    ));

    await pumpApp(tester, const CalendarScreen());

    expect(find.text('Takvim'), findsOneWidget);
    expect(find.text('Pzt'), findsOneWidget);
  });

  testWidgets('SettingsScreen döviz kurları, şifreli yedek ve biyometrik kilidi gösterir',
      (tester) async {
    BiometricAuthService.overrideIsSupported = () async => true;
    await PinLockService.setPin('1234');

    await pumpApp(tester, const SettingsScreen());

    expect(find.text('GBP'), findsNothing);
    expect(find.text('£ GBP'), findsOneWidget);
    expect(find.text('CHF CHF'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Parmak izi / Yüz tanıma'),
      300,
    );
    expect(find.text('Parmak izi / Yüz tanıma'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Şifreli yedek (.json.enc)'),
      300,
    );
    expect(find.text('Şifreli yedek (.json.enc)'), findsOneWidget);
  });

  testWidgets('PinLockScreen biyometrik butonla kilit açar', (tester) async {
    BiometricAuthService.overrideIsSupported = () async => true;
    BiometricAuthService.overrideAuthenticate = (_) async => false;
    await PinLockService.setPin('4321');
    await BiometricAuthService.setEnabled(true);

    var unlocked = false;
    await pumpApp(
      tester,
      PinLockScreen(
        mode: PinLockMode.unlock,
        onUnlocked: () => unlocked = true,
      ),
    );

    expect(find.text('Parmak İzi / Yüz Tanıma ile Aç'), findsOneWidget);
    BiometricAuthService.overrideAuthenticate = (_) async => true;
    await tester.tap(find.text('Parmak İzi / Yüz Tanıma ile Aç'));
    await tester.pumpAndSettle();
    expect(unlocked, isTrue);
  });

  testWidgets('BankImportScreen CSV yapıştırma ile abonelik adaylarını listeler',
      (tester) async {
    await pumpApp(tester, const BankImportScreen());

    await tester.tap(find.text('Metin Yapıştır'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      'Tarih;Açıklama;Tutar;Para Birimi\n'
      '2026-10-05;NETFLIX.COM;-189,99;TRY\n'
      '2026-11-05;NETFLIX.COM;-189,99;TRY\n',
    );
    await tester.tap(find.text('Ekstreyi Çözümle'));
    await tester.pumpAndSettle();

    expect(find.text('Netflix'), findsOneWidget);
    expect(find.textContaining('Seçilenleri İçe Aktar'), findsOneWidget);
  });

  testWidgets('VoiceAssistantScreen tam yetkili komutu arayüzden yürütür',
      (tester) async {
    await pumpApp(tester, const VoiceAssistantScreen());

    await tester.enterText(
      find.byType(TextField).first,
      'Aylık 169 TL Exxen aboneliği ekle',
    );
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(find.text('Abonelik Eklendi'), findsOneWidget);
    final subs = await AppDatabase.instance.getSubscriptions();
    expect(subs.map((s) => s.name), contains('Exxen'));
  });
}
