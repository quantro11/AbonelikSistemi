import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/categories.dart';
import '../models/payment.dart';
import '../models/subscription.dart';
import '../theme/theme_controller.dart';
import 'analytics_service.dart';
import 'assistant_command_parser.dart';
import 'category_budget_service.dart';
import 'export_service.dart';
import 'notification_service.dart';
import 'pin_lock_service.dart';
import 'widget_service.dart';

/// Çalıştırılan bir sesli asistan komutunun sonucu.
class AssistantExecutionResult {
  final bool success;
  final AssistantActionType action;
  final String title;
  final String spokenResponse;
  final String source; // 'siri' | 'google_assistant' | 'in_app' | 'shortcut'
  final bool dataChanged;
  final bool requiresPinUnlock;
  final bool bypassedPin;
  final AssistantTargetScreen? navigateTo;
  final int? subscriptionId;
  final String? initialDraftName;
  final DateTime executedAt;

  const AssistantExecutionResult({
    required this.success,
    required this.action,
    required this.title,
    required this.spokenResponse,
    required this.source,
    this.dataChanged = false,
    this.requiresPinUnlock = false,
    this.bypassedPin = false,
    this.navigateTo,
    this.subscriptionId,
    this.initialDraftName,
    required this.executedAt,
  });

  Map<String, dynamic> toMap() => {
        'success': success,
        'action': action.name,
        'title': title,
        'spokenResponse': spokenResponse,
        'source': source,
        'dataChanged': dataChanged,
        'requiresPinUnlock': requiresPinUnlock,
        'bypassedPin': bypassedPin,
        'navigateTo': navigateTo?.name,
        'subscriptionId': subscriptionId,
        'executedAt': executedAt.toIso8601String(),
      };
}

/// Son çalıştırılan asistan komutlarının yerel denetim kaydı (audit log).
class AssistantHistoryEntry {
  final String command;
  final String response;
  final String source;
  final bool success;
  final DateTime timestamp;

  const AssistantHistoryEntry({
    required this.command,
    required this.response,
    required this.source,
    required this.success,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() => {
        'command': command,
        'response': response,
        'source': source,
        'success': success,
        'timestamp': timestamp.toIso8601String(),
      };

  factory AssistantHistoryEntry.fromMap(Map<String, dynamic> map) =>
      AssistantHistoryEntry(
        command: (map['command'] as String?) ?? '',
        response: (map['response'] as String?) ?? '',
        source: (map['source'] as String?) ?? 'in_app',
        success: (map['success'] as bool?) ?? false,
        timestamp: DateTime.tryParse((map['timestamp'] as String?) ?? '') ??
            DateTime.now(),
      );
}

/// Google Assistant (Android App Actions & Kısayollar) ve Siri (iOS App Intents
/// & Kestirmeler) için tam yetkili komut yürütme servisi.
class VoiceAssistantService {
  VoiceAssistantService._();

  static final VoiceAssistantService instance = VoiceAssistantService._();

  static const String channelName = 'com.quantro.subscription_manager/assistant';
  static const MethodChannel _channel = MethodChannel(channelName);

  static const String prefEnabled = 'assistant_enabled';
  static const String prefFullAccess = 'assistant_full_access';
  static const String prefBypassPin = 'assistant_bypass_pin';
  static const String prefTtsEnabled = 'assistant_tts_enabled';
  static const String prefHistory = 'assistant_command_history';
  static const int _maxHistoryItems = 25;

  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  final StreamController<AssistantExecutionResult> _resultController =
      StreamController<AssistantExecutionResult>.broadcast();

  /// Ekran yönlendirme kancası (`app_navigation.dart` tarafından bağlanır).
  void Function(AssistantExecutionResult result)? onNavigationRequested;

  /// PIN kilidi açıkken dış asistan komutu geldiğinde kilidi açmak için kanca.
  VoidCallback? onPinBypassRequested;

  bool _initialized = false;

  Stream<AssistantExecutionResult> get results => _resultController.stream;

  /// Platform kanalını başlatır, soğuk başlangıçta bekleyen Siri / Google
  /// Assistant komutunu çeker ve dinamik kısayolları senkronize eder.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler(_handleNativeCall);

    await syncNativeShortcutsAndEntities();

    try {
      final initialPayload =
          await _channel.invokeMapMethod<String, dynamic>('getInitialCommand');
      if (initialPayload != null && initialPayload.isNotEmpty) {
        await executePayload(initialPayload);
      }
    } catch (_) {
      // Masaüstü test ortamında veya platform kanalı henüz bağlı değilse yoksay.
    }
  }

  // ---------- Yetki ve Tercih Yönetimi ----------

  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefEnabled) ?? true;
  }

  Future<void> setEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefEnabled, value);
    await syncNativeShortcutsAndEntities();
  }

  /// Tam Yetki Modu: Açık olduğunda (varsayılan: `true`), Siri ve Google
  /// Assistant silme, toplu silme, fiyat/bütçe/kur güncelleme dahil tüm
  /// eylemleri ek onay diyaloğu olmadan doğrudan yürütür.
  Future<bool> isFullAccessEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefFullAccess) ?? true;
  }

  Future<void> setFullAccessEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefFullAccess, value);
  }

  /// Asistan komutlarında uygulama içi PIN kilidini atlama izni (varsayılan: `true`).
  Future<bool> isBypassPinEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefBypassPin) ?? true;
  }

  Future<void> setBypassPinEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefBypassPin, value);
  }

  Future<bool> isTtsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefTtsEnabled) ?? true;
  }

  Future<void> setTtsEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefTtsEnabled, value);
  }

  Future<List<AssistantHistoryEntry>> getHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(prefHistory);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map>()
          .map((m) => AssistantHistoryEntry.fromMap(m.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> clearHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefHistory);
    revision.value++;
  }

  Future<void> _appendHistory({
    required String command,
    required String response,
    required String source,
    required bool success,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final current = await getHistory();
    final updated = [
      AssistantHistoryEntry(
        command: command,
        response: response,
        source: source,
        success: success,
        timestamp: DateTime.now(),
      ),
      ...current,
    ];
    final trimmed = updated.length > _maxHistoryItems
        ? updated.sublist(0, _maxHistoryItems)
        : updated;
    await prefs.setString(
      prefHistory,
      jsonEncode(trimmed.map((e) => e.toMap()).toList()),
    );
  }

  // ---------- Yerel Platform Köprüsü (Siri & Google Assistant) ----------

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'executeVoiceCommand':
        final args = (call.arguments as Map?)?.cast<String, dynamic>() ??
            <String, dynamic>{};
        final res = await executePayload(args);
        return res.toMap();
      case 'executeUri':
        final uriString = (call.arguments as String?) ?? '';
        final res = await executeDeepLinkUri(uriString);
        return res.toMap();
      case 'getSubscriptionsInventory':
        final subs = await AppDatabase.instance.getSubscriptions();
        return subs
            .map((s) => {
                  'id': s.id,
                  'name': s.name,
                  'price': s.price,
                  'currency': s.currency,
                  'billingCycle': s.billingCycle,
                  'status': s.status,
                })
            .toList();
      default:
        throw MissingPluginException('Bilinmeyen metot: ${call.method}');
    }
  }

  /// Cihazın yerel ses tanıma ekranını (Android Google Ses / iOS SFSpeech)
  /// başlatır, tanınan Türkçe metni alır ve komutu anında yürütür.
  Future<AssistantExecutionResult?> listenAndExecute() async {
    String? spoken;
    try {
      spoken = await _channel.invokeMethod<String>('startVoiceListening');
    } on PlatformException catch (e) {
      return AssistantExecutionResult(
        success: false,
        action: AssistantActionType.unknown,
        title: 'Ses Tanıma Kullanılamadı',
        spokenResponse:
            e.message ?? 'Cihazda ses tanıma servisi başlatılamadı.',
        source: 'in_app_voice',
        executedAt: DateTime.now(),
      );
    } catch (_) {
      return AssistantExecutionResult(
        success: false,
        action: AssistantActionType.unknown,
        title: 'Ses Tanıma Desteklenmiyor',
        spokenResponse:
            'Bu ortamda yerel mikrofon tanıma desteklenmiyor; komutu yazarak çalıştırabilirsiniz.',
        source: 'in_app_voice',
        executedAt: DateTime.now(),
      );
    }

    final command = spoken;
    if (command == null || command.trim().isEmpty) return null;
    return executeCommand(
      command,
      source: 'in_app_voice',
      speakReply: true,
    );
  }

  /// Metni işletim sisteminin yerleşik TTS motoruyla Türkçe seslendirir.
  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    if (!(await isTtsEnabled())) return;
    try {
      await _channel.invokeMethod<void>('speakText', {'text': text});
    } catch (_) {
      // Desteklenmeyen platformlarda sessizce geç.
    }
  }

  /// Android'de Google Assistant Rutinleri ve Ana Ekran için dinamik kısayol
  /// sabitler (`ShortcutManager.requestPinShortcut`).
  Future<bool> requestPinShortcut({
    required String id,
    required String shortLabel,
    required String command,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('pinAssistantShortcut', {
        'id': id,
        'shortLabel': shortLabel,
        'command': command,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Mevcut abonelikleri Android Dinamik Kısayollarına (Google Assistant) ve
  /// iOS Siri `AppEntity` önbelleğine (`UserDefaults`) aktarır.
  Future<void> syncNativeShortcutsAndEntities() async {
    try {
      final enabled = await isEnabled();
      final subs = enabled
          ? await AppDatabase.instance.getSubscriptions()
          : const <Subscription>[];
      await _channel.invokeMethod<void>('syncSubscriptions', {
        'enabled': enabled,
        'subscriptions': subs
            .map((s) => {
                  'id': s.id,
                  'name': s.name,
                  'price': s.price,
                  'currency': s.currency,
                  'billingCycle': s.billingCycle,
                  'status': s.status,
                })
            .toList(),
      });
    } catch (_) {
      // Test veya masaüstü ortamında yoksay.
    }
  }

  /// `subscriptionmanager://assistant?action=delete&name=YouTube` veya
  /// `subscriptionmanager://assistant?q=youtube+aboneliğini+sil` biçimindeki
  /// derin bağlantıları çözümler ve yürütür.
  Future<AssistantExecutionResult> executeDeepLinkUri(
    String uriString, {
    String source = 'shortcut',
  }) async {
    final uri = Uri.tryParse(uriString);
    if (uri == null) {
      return executeCommand(uriString, source: source);
    }

    // `subscriptionmanager://dashboard` gibi widget bağlantılarını destekle
    if (uri.host == 'dashboard' && uri.queryParameters.isEmpty) {
      return executePayload({
        'action': 'open',
        'screen': 'dashboard',
        'source': source,
      });
    }

    final payload = <String, dynamic>{
      ...uri.queryParameters,
      'source': uri.queryParameters['source'] ?? source,
    };
    if ((payload['listen'] == '1' || payload['listen'] == 'true')) {
      final listened = await listenAndExecute();
      if (listened != null) return listened;
    }
    return executePayload(payload);
  }

  // ---------- Ana Komut Yürütücü ----------

  Future<AssistantExecutionResult> executeCommand(
    String commandText, {
    String source = 'in_app',
    bool speakReply = false,
  }) {
    return executePayload(
      {'query': commandText, 'source': source},
      speakReply: speakReply,
    );
  }

  Future<AssistantExecutionResult> executePayload(
    Map<String, dynamic> payload, {
    bool speakReply = false,
  }) async {
    final source = (payload['source'] as String?)?.trim().isNotEmpty == true
        ? (payload['source'] as String).trim()
        : 'assistant';
    final rawLabel = (payload['query'] ??
            payload['command'] ??
            payload['text'] ??
            payload['q'] ??
            payload['action'] ??
            '')
        .toString()
        .trim();

    if (!(await isEnabled())) {
      final disabledRes = AssistantExecutionResult(
        success: false,
        action: AssistantActionType.unknown,
        title: 'Sesli Asistan Devre Dışı',
        spokenResponse:
            'Sesli asistan entegrasyonu uygulama ayarlarından kapatılmış.',
        source: source,
        executedAt: DateTime.now(),
      );
      _emitResult(disabledRes);
      return disabledRes;
    }

    // PIN kilidi kontrolü: Dış asistandan (Siri / Google Assistant) geldiğinde
    // `assistant_bypass_pin` açıksa (varsayılan) kilidi otomatik atlar.
    final pinEnabled = await PinLockService.isEnabled();
    final bypassPin = await isBypassPinEnabled();
    var didBypassPin = false;
    if (pinEnabled && source != 'in_app' && source != 'in_app_voice') {
      if (!bypassPin) {
        final lockedRes = AssistantExecutionResult(
          success: false,
          action: AssistantActionType.unknown,
          title: 'PIN Kilidi Etkin',
          spokenResponse:
              'İşlemi tamamlamak için lütfen Abonelik Yöneticisi PIN kilidini açın veya ayarlardan Asistan PIN Atlama yetkisini etkinleştirin.',
          source: source,
          requiresPinUnlock: true,
          executedAt: DateTime.now(),
        );
        await _appendHistory(
          command: rawLabel,
          response: lockedRes.spokenResponse,
          source: source,
          success: false,
        );
        _emitResult(lockedRes);
        return lockedRes;
      }
      didBypassPin = true;
      onPinBypassRequested?.call();
    }

    final parsed = AssistantCommandParser.parsePayload(payload);
    final fullAccess = await isFullAccessEnabled();

    // Tam yetki kapatılmışsa yıkıcı eylemleri engelle (varsayılan: Tam Yetki AÇIK)
    if (!fullAccess && _isMutatingAction(parsed.action)) {
      final restrictedRes = AssistantExecutionResult(
        success: false,
        action: parsed.action,
        title: 'Tam Yetki Gerekli',
        spokenResponse:
            'Bu değişiklik için Sesli Asistan Tam Yetki Modu açık olmalıdır. Ayarlar > Sesli Asistanlar bölümünden açabilirsiniz.',
        source: source,
        executedAt: DateTime.now(),
      );
      await _appendHistory(
        command: rawLabel.isEmpty ? parsed.rawInput : rawLabel,
        response: restrictedRes.spokenResponse,
        source: source,
        success: false,
      );
      _emitResult(restrictedRes);
      return restrictedRes;
    }

    final result = await _dispatchParsedCommand(
      parsed,
      source: source,
      bypassedPin: didBypassPin,
    );

    if (result.dataChanged) {
      unawaited(WidgetService.updateUpcoming());
      unawaited(NotificationService.syncAllScheduledAlerts());
      unawaited(syncNativeShortcutsAndEntities());
    }

    await _appendHistory(
      command: rawLabel.isEmpty ? parsed.rawInput : rawLabel,
      response: result.spokenResponse,
      source: source,
      success: result.success,
    );

    if (speakReply || source == 'google_assistant' || source == 'shortcut') {
      unawaited(speak(result.spokenResponse));
    }

    _emitResult(result);
    return result;
  }

  void _emitResult(AssistantExecutionResult result) {
    revision.value++;
    if (!_resultController.isClosed) {
      _resultController.add(result);
    }
    if (result.navigateTo != null) {
      onNavigationRequested?.call(result);
    }
  }

  static bool _isMutatingAction(AssistantActionType action) {
    switch (action) {
      case AssistantActionType.deleteSubscription:
      case AssistantActionType.deleteCancelledSubscriptions:
      case AssistantActionType.deleteAllData:
      case AssistantActionType.cancelSubscription:
      case AssistantActionType.reactivateSubscription:
      case AssistantActionType.addSubscription:
      case AssistantActionType.updateSubscription:
      case AssistantActionType.recordPayment:
      case AssistantActionType.deleteLastPayment:
      case AssistantActionType.setBudget:
      case AssistantActionType.setDisplayCurrency:
      case AssistantActionType.setExchangeRate:
      case AssistantActionType.setTheme:
      case AssistantActionType.setNotifications:
        return true;
      default:
        return false;
    }
  }

  // ---------- Eylem Yürütücüleri ----------

  Future<AssistantExecutionResult> _dispatchParsedCommand(
    ParsedAssistantCommand cmd, {
    required String source,
    required bool bypassedPin,
  }) async {
    final db = AppDatabase.instance;
    final prefs = await SharedPreferences.getInstance();
    final displayCurrency = prefs.getString('display_currency') ?? 'TRY';
    final fmt = NumberFormat.currency(symbol: '', decimalDigits: 2);

    switch (cmd.action) {
      case AssistantActionType.deleteSubscription:
        final all = await db.getSubscriptions();
        final match =
            AssistantCommandParser.findBestSubscriptionMatch(all, cmd.targetName);
        if (match == null) {
          return _fail(
            cmd.action,
            source,
            'Abonelik Bulunamadı',
            cmd.targetName == null || cmd.targetName!.isEmpty
                ? 'Silinecek aboneliğin adını belirtmediniz. Örneğin "YouTube aboneliğini sil" diyebilirsiniz.'
                : '"${cmd.targetName}" adında bir abonelik bulunamadı.',
          );
        }
        await db.deleteSubscription(match.id!);
        final newTotal =
            await db.getMonthlyTotal(displayCurrency: displayCurrency);
        final sym = CurrencyConverter.symbols[displayCurrency] ?? '';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Abonelik Silindi',
          spokenResponse:
              '${match.name} aboneliği silindi. Güncel aylık toplam gideriniz $sym${fmt.format(newTotal)} $displayCurrency.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.deleteCancelledSubscriptions:
        final all = await db.getSubscriptions();
        final cancelled = all.where((s) => s.isCancelled).toList();
        if (cancelled.isEmpty) {
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'İptal Edilmiş Kayıt Yok',
            spokenResponse: 'Silinecek iptal edilmiş abonelik bulunmuyor.',
            source: source,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        for (final s in cancelled) {
          await db.deleteSubscription(s.id!);
        }
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'İptal Edilenler Silindi',
          spokenResponse:
              'İptal edilmiş ${cancelled.length} abonelik kalıcı olarak silindi.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.deleteAllData:
        final all = await db.getSubscriptions();
        if (all.isEmpty) {
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'Liste Zaten Boş',
            spokenResponse: 'Silinecek kayıtlı abonelik bulunmuyor.',
            source: source,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        await db.deleteAllData();
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Tüm Veriler Sıfırlandı',
          spokenResponse:
              'Toplam ${all.length} abonelik ve ilişkili tüm geçmiş kayıtları silindi.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.cancelSubscription:
        final all = await db.getSubscriptions();
        final match = AssistantCommandParser.findBestSubscriptionMatch(
          all,
          cmd.targetName,
          preferActive: true,
        );
        if (match == null) {
          return _fail(
            cmd.action,
            source,
            'Abonelik Bulunamadı',
            cmd.targetName == null
                ? 'İptal edilecek aboneliğin adını söyleyin.'
                : '"${cmd.targetName}" adında bir abonelik bulunamadı.',
          );
        }
        if (match.isCancelled) {
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'Zaten İptal Edilmiş',
            spokenResponse: '${match.name} aboneliği zaten iptal edilmiş durumda.',
            source: source,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        await db.cancelSubscription(match.id!);
        final newTotal =
            await db.getMonthlyTotal(displayCurrency: displayCurrency);
        final sym = CurrencyConverter.symbols[displayCurrency] ?? '';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Abonelik İptal Edildi',
          spokenResponse:
              '${match.name} aboneliği iptal edildi ve hatırlatmaları durduruldu. Yeni aylık gideriniz $sym${fmt.format(newTotal)} $displayCurrency.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.reactivateSubscription:
        final all = await db.getSubscriptions();
        final match = AssistantCommandParser.findBestSubscriptionMatch(
          all,
          cmd.targetName,
          preferActive: false,
        );
        if (match == null) {
          return _fail(
            cmd.action,
            source,
            'Abonelik Bulunamadı',
            cmd.targetName == null
                ? 'Yeniden aktifleştirilecek aboneliğin adını söyleyin.'
                : '"${cmd.targetName}" adında bir abonelik bulunamadı.',
          );
        }
        if (!match.isCancelled) {
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'Zaten Aktif',
            spokenResponse: '${match.name} aboneliği zaten aktif durumda.',
            source: source,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        await db.reactivateSubscription(match.id!);
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Abonelik Yeniden Aktif',
          spokenResponse: '${match.name} aboneliği yeniden aktifleştirildi.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.addSubscription:
        final rawName = cmd.targetName;
        if (rawName == null || rawName.trim().isEmpty) {
          return _fail(
            cmd.action,
            source,
            'Abonelik Adı Gerekli',
            'Eklenecek aboneliğin adını söyleyin. Örneğin: "Aylık 150 TL Exxen aboneliği ekle" veya "YouTube aboneliği ekle".',
          );
        }
        final template = AssistantCommandParser.findMatchingTemplate(rawName);
        final resolvedName = template?.name ?? rawName;
        final resolvedPrice = cmd.price ?? template?.defaultPrice;
        if (resolvedPrice == null || resolvedPrice <= 0) {
          return AssistantExecutionResult(
            success: false,
            action: cmd.action,
            title: 'Fiyat Bilgisi Gerekli',
            spokenResponse:
                '$resolvedName için ücret belirtilmedi. Örneğin "Aylık 120 TL $resolvedName ekle" diyebilirsiniz.',
            source: source,
            bypassedPin: bypassedPin,
            navigateTo: AssistantTargetScreen.addSubscription,
            initialDraftName: resolvedName,
            executedAt: DateTime.now(),
          );
        }
        final resolvedCurrency =
            cmd.currency ?? template?.currency ?? displayCurrency;
        final resolvedCycle =
            cmd.billingCycle ?? template?.billingCycle ?? 'monthly';
        final resolvedCategory =
            cmd.category ?? template?.category ?? 'other';
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final trialEnd = cmd.trialDays != null && cmd.trialDays! > 0
            ? today.add(Duration(days: cmd.trialDays!))
            : null;

        final newSub = Subscription(
          name: resolvedName,
          price: resolvedPrice,
          currency: resolvedCurrency,
          billingCycle: resolvedCycle,
          startDate: today,
          category: resolvedCategory,
          trialEndDate: trialEnd,
          reminderDays: cmd.reminderDays ?? Subscription.defaultReminderDays,
          splitCount: cmd.splitCount ?? 1,
        );
        final id = await db.insertSubscription(newSub);
        final sym = CurrencyConverter.symbols[resolvedCurrency] ?? '';
        final cycleLabel =
            Subscription.cycleLabelFor(resolvedCycle).toLowerCase();
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Abonelik Eklendi',
          spokenResponse:
              '$resolvedName aboneliği $cycleLabel $sym${fmt.format(resolvedPrice)} $resolvedCurrency olarak eklendi.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          subscriptionId: id,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.updateSubscription:
        final all = await db.getSubscriptions();
        final match =
            AssistantCommandParser.findBestSubscriptionMatch(all, cmd.targetName);
        if (match == null) {
          return _fail(
            cmd.action,
            source,
            'Abonelik Bulunamadı',
            cmd.targetName == null
                ? 'Güncellenecek aboneliğin adını belirtin.'
                : '"${cmd.targetName}" adında bir abonelik bulunamadı.',
          );
        }
        final updated = match.copyWith(
          name: (cmd.newName != null && cmd.newName!.isNotEmpty)
              ? cmd.newName!
              : match.name,
          price: (cmd.price != null && cmd.price! > 0) ? cmd.price! : match.price,
          currency: cmd.currency ?? match.currency,
          billingCycle: cmd.billingCycle ?? match.billingCycle,
          category: cmd.category ?? match.category,
          reminderDays: cmd.reminderDays ?? match.reminderDays,
          splitCount: cmd.splitCount ?? match.splitCount,
        );
        await db.updateSubscription(updated);
        final sym = CurrencyConverter.symbols[updated.currency] ?? '';
        final cycleLabel = updated.cycleLabel.toLowerCase();
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Abonelik Güncellendi',
          spokenResponse:
              '${updated.name} aboneliği $cycleLabel $sym${fmt.format(updated.price)} ${updated.currency} olarak güncellendi.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          subscriptionId: updated.id,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.recordPayment:
        final all = await db.getSubscriptions();
        final match =
            AssistantCommandParser.findBestSubscriptionMatch(all, cmd.targetName);
        if (match == null) {
          return _fail(
            cmd.action,
            source,
            'Abonelik Bulunamadı',
            cmd.targetName == null
                ? 'Ödemesi kaydedilecek aboneliğin adını söyleyin.'
                : '"${cmd.targetName}" adında bir abonelik bulunamadı.',
          );
        }
        final amount =
            (cmd.price != null && cmd.price! > 0) ? cmd.price! : match.price;
        final currency = cmd.currency ?? match.currency;
        await db.insertPayment(Payment(
          subscriptionId: match.id!,
          amount: amount,
          currency: currency,
          paidAt: DateTime.now(),
          note: 'Sesli asistan ile kaydedildi',
        ));
        final sym = CurrencyConverter.symbols[currency] ?? '';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Ödeme Kaydedildi',
          spokenResponse:
              '${match.name} için $sym${fmt.format(amount)} $currency ödeme geçmişe kaydedildi.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          subscriptionId: match.id,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.deleteLastPayment:
        final all = await db.getSubscriptions();
        final match =
            AssistantCommandParser.findBestSubscriptionMatch(all, cmd.targetName);
        if (match == null) {
          return _fail(
            cmd.action,
            source,
            'Abonelik Bulunamadı',
            'Son ödemesi silinecek aboneliğin adını belirtin.',
          );
        }
        final payments = await db.getPaymentsForSubscription(match.id!);
        if (payments.isEmpty) {
          return _fail(
            cmd.action,
            source,
            'Ödeme Kaydı Yok',
            '${match.name} için silinecek ödeme kaydı bulunamadı.',
          );
        }
        await db.deletePayment(payments.first.id!);
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Son Ödeme Silindi',
          spokenResponse: '${match.name} aboneliğinin son ödeme kaydı silindi.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.queryMonthlySummary:
        final active = await db.getActiveSubscriptions();
        final total =
            await db.getMonthlyTotal(displayCurrency: displayCurrency);
        final sym = CurrencyConverter.symbols[displayCurrency] ?? '';
        final budget = prefs.getDouble('monthly_budget') ?? 0;
        var budgetInfo = '';
        if (budget > 0) {
          if (total > budget) {
            budgetInfo =
                ' Dikkat: Aylık bütçeniz $sym${fmt.format(total - budget)} $displayCurrency aşılmış.';
          } else {
            budgetInfo =
                ' Bütçenizden geriye $sym${fmt.format(budget - total)} $displayCurrency kalıyor.';
          }
        }
        final response = active.isEmpty
            ? 'Şu anda aktif aboneliğiniz bulunmuyor.'
            : '${active.length} aktif aboneliğiniz var. Aylık toplam gideriniz $sym${fmt.format(total)} $displayCurrency.$budgetInfo';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Aylık Gider Özeti',
          spokenResponse: response,
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.queryYearlySummary:
        final active = await db.getActiveSubscriptions();
        final monthly =
            await db.getMonthlyTotal(displayCurrency: displayCurrency);
        final yearly = monthly * 12;
        final projections = AnalyticsService.computeMonthlyProjection(
          activeSubscriptions: active,
          displayCurrency: displayCurrency,
        );
        MonthlyProjection? peak;
        for (final p in projections) {
          if (peak == null || p.amount > peak.amount) peak = p;
        }
        final sym = CurrencyConverter.symbols[displayCurrency] ?? '';
        final peakText = (peak != null && peak.amount > 0)
            ? ' En yoğun ödeme ayı ${peak.month}. ay ($sym${fmt.format(peak.amount)} $displayCurrency).'
            : '';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Yıllık Maliyet Özeti',
          spokenResponse: active.isEmpty
              ? 'Aktif aboneliğiniz bulunmadığı için yıllık gideriniz sıfır.'
              : 'Yıllık toplam abonelik maliyetiniz yaklaşık $sym${fmt.format(yearly)} $displayCurrency.$peakText',
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.queryUpcomingRenewals:
        final days = cmd.withinDays ?? 7;
        final upcoming = await db.getUpcomingRenewals(days);
        if (upcoming.isEmpty) {
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'Yaklaşan Ödeme Yok',
            spokenResponse: days == 0
                ? 'Bugün yenilenecek aktif aboneliğiniz yok.'
                : 'Önümüzdeki $days gün içinde yenilenecek aboneliğiniz yok.',
            source: source,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        final items = upcoming.take(5).map((s) {
          final sym = CurrencyConverter.symbols[s.currency] ?? '';
          final when = s.daysUntilRenewal == 0
              ? 'bugün'
              : s.daysUntilRenewal == 1
                  ? 'yarın'
                  : '${s.daysUntilRenewal} gün sonra';
          return '${s.name} ($when, $sym${fmt.format(s.price)})';
        }).join(', ');
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Yaklaşan Yenilemeler',
          spokenResponse:
              'Önümüzdeki $days gün içinde ${upcoming.length} yenileme var: $items.',
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.queryMostExpensive:
        final active = await db.getActiveSubscriptions();
        if (active.isEmpty) {
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'Aktif Abonelik Yok',
            spokenResponse: 'Henüz aktif bir aboneliğiniz bulunmuyor.',
            source: source,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        final sorted = [...active]..sort((a, b) {
            final pa = CurrencyConverter.convert(
              a.monthlyEquivalent,
              a.currency,
              displayCurrency,
            );
            final pb = CurrencyConverter.convert(
              b.monthlyEquivalent,
              b.currency,
              displayCurrency,
            );
            return pb.compareTo(pa);
          });
        final top = sorted.first;
        final topMonthly = CurrencyConverter.convert(
          top.monthlyEquivalent,
          top.currency,
          displayCurrency,
        );
        final sym = CurrencyConverter.symbols[displayCurrency] ?? '';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'En Pahalı Abonelik',
          spokenResponse:
              'En yüksek maliyetli aboneliğiniz aylık $sym${fmt.format(topMonthly)} $displayCurrency eşdeğeri ile ${top.name}.',
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.queryPriceIncreases:
        final active = await db.getActiveSubscriptions();
        final history = await db.getAllPriceHistory();
        final increases = AnalyticsService.computePriceIncreases(
          activeSubscriptions: active,
          allPriceHistory: history,
          displayCurrency: displayCurrency,
        );
        if (increases.isEmpty) {
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'Zam Kaydı Yok',
            spokenResponse:
                'Aktif abonelikleriniz arasında fiyat artışı tespit edilmedi.',
            source: source,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        final summary = increases
            .take(4)
            .map((a) =>
                '${a.subscription.name} yüzde ${a.percentChange.toStringAsFixed(0)}')
            .join(', ');
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Zam Alan Abonelikler',
          spokenResponse:
              '${increases.length} aboneliğinizde zam tespit edildi: $summary.',
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.querySubscriptionDetail:
        final all = await db.getSubscriptions();
        final match =
            AssistantCommandParser.findBestSubscriptionMatch(all, cmd.targetName);
        if (match == null) {
          return _fail(
            cmd.action,
            source,
            'Abonelik Bulunamadı',
            cmd.targetName == null
                ? 'Sorgulanacak aboneliğin adını belirtin.'
                : '"${cmd.targetName}" adında bir abonelik bulunamadı.',
          );
        }
        final sym = CurrencyConverter.symbols[match.currency] ?? '';
        final cycleLabel = match.cycleLabel.toLowerCase();
        final dateStr = DateFormat('dd.MM.yyyy').format(match.nextRenewalDate);
        final statusText = match.isCancelled
            ? 'Şu anda iptal edilmiş durumda.'
            : 'Bir sonraki yenileme tarihi $dateStr (${match.daysUntilRenewal} gün sonra).';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: match.name,
          spokenResponse:
              '${match.name}: $cycleLabel $sym${fmt.format(match.price)} ${match.currency}. $statusText',
          source: source,
          bypassedPin: bypassedPin,
          subscriptionId: match.id,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.listSubscriptions:
        final all = await db.getSubscriptions();
        final filter = cmd.filterStatus ?? 'active';
        final list = filter == 'cancelled'
            ? all.where((s) => s.isCancelled).toList()
            : filter == 'all'
                ? all
                : all.where((s) => !s.isCancelled).toList();
        if (list.isEmpty) {
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'Abonelik Listesi Boş',
            spokenResponse: filter == 'cancelled'
                ? 'İptal edilmiş aboneliğiniz yok.'
                : 'Kayıtlı aktif aboneliğiniz bulunmuyor.',
            source: source,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        final names = list.map((s) => s.name).join(', ');
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Abonelik Listesi (${list.length})',
          spokenResponse: 'Toplam ${list.length} abonelik: $names.',
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.setBudget:
        final amount = cmd.price ?? 0;
        final targetCategory = cmd.category;
        if (targetCategory != null) {
          await CategoryBudgetService.setLimit(
            targetCategory,
            amount < 0 ? 0 : amount,
          );
          final catLabel = CategoryCatalog.byKey(targetCategory).label;
          final curr = cmd.currency ?? displayCurrency;
          final sym = CurrencyConverter.symbols[curr] ?? '';
          return AssistantExecutionResult(
            success: true,
            action: cmd.action,
            title: 'Kategori Bütçesi Güncellendi',
            spokenResponse: amount <= 0
                ? '$catLabel kategorisi bütçe sınırı kaldırıldı.'
                : '$catLabel kategorisi aylık bütçesi $sym${fmt.format(amount)} $curr olarak ayarlandı.',
            source: source,
            dataChanged: true,
            bypassedPin: bypassedPin,
            executedAt: DateTime.now(),
          );
        }
        await prefs.setDouble('monthly_budget', amount < 0 ? 0 : amount);
        if (cmd.currency != null) {
          await prefs.setString('display_currency', cmd.currency!);
        }
        final curr = cmd.currency ?? displayCurrency;
        final sym = CurrencyConverter.symbols[curr] ?? '';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Bütçe Güncellendi',
          spokenResponse: amount <= 0
              ? 'Aylık bütçe sınırı kaldırıldı.'
              : 'Aylık bütçeniz $sym${fmt.format(amount)} $curr olarak ayarlandı.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.setDisplayCurrency:
        final curr = cmd.currency;
        if (curr == null ||
            !CurrencyConverter.supportedCurrencies.contains(curr)) {
          return _fail(
            cmd.action,
            source,
            'Geçersiz Para Birimi',
            'Desteklenen para birimleri: TRY, USD, EUR, GBP ve CHF.',
          );
        }
        await prefs.setString('display_currency', curr);
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Para Birimi Değiştirildi',
          spokenResponse: 'Görüntüleme para birimi $curr olarak ayarlandı.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.setExchangeRate:
        final rate = cmd.price;
        final target = cmd.currency ?? 'USD';
        if (rate == null || rate <= 0) {
          return _fail(
            cmd.action,
            source,
            'Geçersiz Kur',
            'Geçerli bir döviz kuru belirtin.',
          );
        }
        if (target == 'EUR' || target == 'GBP' || target == 'CHF') {
          await CurrencyConverter.saveRate(target, rate);
        } else {
          await CurrencyConverter.saveRate('TRY', rate);
        }
        final targetLabel = target == 'EUR'
            ? 'Euro'
            : target == 'GBP'
                ? 'İngiliz Sterlini'
                : target == 'CHF'
                    ? 'İsviçre Frangı'
                    : 'Türk Lirası';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Döviz Kuru Güncellendi',
          spokenResponse:
              '1 Dolar eşittir ${rate.toStringAsFixed(2)} $targetLabel olarak güncellendi.',
          source: source,
          dataChanged: true,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.setTheme:
        final modeStr = cmd.themeMode ?? 'system';
        final mode = modeStr == 'dark'
            ? ThemeMode.dark
            : modeStr == 'light'
                ? ThemeMode.light
                : ThemeMode.system;
        await ThemeController.instance.setMode(mode);
        final modeLabel = mode == ThemeMode.dark
            ? 'karanlık tema'
            : mode == ThemeMode.light
                ? 'açık tema'
                : 'sistem teması';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Tema Değiştirildi',
          spokenResponse: 'Uygulama görünümü $modeLabel olarak ayarlandı.',
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.setNotifications:
        final enable = cmd.notificationsEnabled ?? true;
        await prefs.setBool('notifications_enabled', enable);
        if (cmd.alertHour != null &&
            cmd.alertHour! >= 0 &&
            cmd.alertHour! <= 23) {
          await prefs.setInt('alert_hour', cmd.alertHour!);
        }
        if (enable) {
          unawaited(NotificationService.syncAllScheduledAlerts());
        } else {
          unawaited(NotificationService.cancelAllScheduledAlerts());
        }
        final hourText = cmd.alertHour != null
            ? ' Bildirim saati ${cmd.alertHour!.toString().padLeft(2, '0')}:00 olarak güncellendi.'
            : '';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Bildirim Ayarı Güncellendi',
          spokenResponse: enable
              ? 'Yenileme bildirimleri etkinleştirildi.$hourText'
              : 'Yenileme bildirimleri kapatıldı.',
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.exportData:
        final format = cmd.exportFormat ?? 'json';
        try {
          if (format == 'csv') {
            unawaited(ExportService.exportCsvAndShare());
          } else if (format == 'ics') {
            unawaited(ExportService.exportIcsAndShare());
          } else {
            unawaited(ExportService.exportBackupAndShare());
          }
        } catch (_) {
          // Paylaşım penceresi açılamazsa sessizce geç.
        }
        final label = format == 'csv'
            ? 'CSV'
            : format == 'ics'
                ? 'Takvim (.ics)'
                : 'JSON tam yedek';
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: 'Dışa Aktarma Başlatıldı',
          spokenResponse: '$label paylaşım menüsü açılıyor.',
          source: source,
          bypassedPin: bypassedPin,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.navigateScreen:
        final screen = cmd.targetScreen ?? AssistantTargetScreen.dashboard;
        int? subId;
        var screenLabel = 'Ana ekran';
        switch (screen) {
          case AssistantTargetScreen.dashboard:
            screenLabel = 'Ana ekran';
            break;
          case AssistantTargetScreen.addSubscription:
            screenLabel = 'Abonelik ekleme ekranı';
            break;
          case AssistantTargetScreen.calendar:
            screenLabel = 'Yenileme takvimi';
            break;
          case AssistantTargetScreen.insights:
            screenLabel = 'İstatistikler ve zam analizi';
            break;
          case AssistantTargetScreen.settings:
            screenLabel = 'Ayarlar';
            break;
          case AssistantTargetScreen.voiceAssistant:
            screenLabel = 'Sesli Asistan merkezi';
            break;
          case AssistantTargetScreen.subscriptionDetail:
            final all = await db.getSubscriptions();
            final match = AssistantCommandParser.findBestSubscriptionMatch(
              all,
              cmd.targetName,
            );
            if (match == null) {
              return _fail(
                cmd.action,
                source,
                'Abonelik Bulunamadı',
                '"${cmd.targetName ?? ''}" adında bir abonelik bulunamadı.',
              );
            }
            subId = match.id;
            screenLabel = '${match.name} detay ekranı';
            break;
        }
        return AssistantExecutionResult(
          success: true,
          action: cmd.action,
          title: screenLabel,
          spokenResponse: '$screenLabel açılıyor.',
          source: source,
          bypassedPin: bypassedPin,
          navigateTo: screen,
          subscriptionId: subId,
          executedAt: DateTime.now(),
        );

      case AssistantActionType.unknown:
        return _fail(
          cmd.action,
          source,
          'Komut Anlaşılamadı',
          'Komut anlaşılamadı. "YouTube aboneliğini sil", "Aylık 150 TL Exxen ekle", "Netflix aboneliğini iptal et" veya "Aylık giderim ne kadar?" gibi komutlar verebilirsiniz.',
        );
    }
  }

  AssistantExecutionResult _fail(
    AssistantActionType action,
    String source,
    String title,
    String message,
  ) {
    return AssistantExecutionResult(
      success: false,
      action: action,
      title: title,
      spokenResponse: message,
      source: source,
      executedAt: DateTime.now(),
    );
  }
}
