import '../models/categories.dart';
import '../models/popular_templates.dart';
import '../models/subscription.dart';

/// Sesli asistanın (Siri, Google Assistant, Uygulama İçi Ses ve PWA)
/// tam yetkiyle yürütebildiği tüm eylem türleri.
enum AssistantActionType {
  deleteSubscription,
  deleteCancelledSubscriptions,
  deleteAllData,
  cancelSubscription,
  reactivateSubscription,
  addSubscription,
  updateSubscription,
  recordPayment,
  deleteLastPayment,
  queryMonthlySummary,
  queryYearlySummary,
  queryUpcomingRenewals,
  queryMostExpensive,
  queryPriceIncreases,
  querySubscriptionDetail,
  listSubscriptions,
  setBudget,
  setDisplayCurrency,
  setExchangeRate,
  setTheme,
  setNotifications,
  exportData,
  navigateScreen,
  unknown,
}

/// Asistan tarafından açılabilen uygulama ekranları.
enum AssistantTargetScreen {
  dashboard,
  addSubscription,
  calendar,
  insights,
  settings,
  voiceAssistant,
  subscriptionDetail,
}

/// Doğal dil veya yapılandırılmış parametrelerden çözümlenen komut.
class ParsedAssistantCommand {
  final AssistantActionType action;
  final String rawInput;
  final String? targetName;
  final String? newName;
  final double? price;
  final String? currency;
  final String? billingCycle;
  final String? category;
  final int? reminderDays;
  final int? trialDays;
  final int? withinDays;
  final String? filterStatus; // 'active' | 'cancelled' | 'all'
  final String? themeMode; // 'dark' | 'light' | 'system'
  final bool? notificationsEnabled;
  final int? alertHour;
  final String? exportFormat; // 'json' | 'csv' | 'ics'
  final AssistantTargetScreen? targetScreen;
  final int? splitCount;
  final String? paymentMethod;

  const ParsedAssistantCommand({
    required this.action,
    required this.rawInput,
    this.targetName,
    this.newName,
    this.price,
    this.currency,
    this.billingCycle,
    this.category,
    this.reminderDays,
    this.trialDays,
    this.withinDays,
    this.filterStatus,
    this.themeMode,
    this.notificationsEnabled,
    this.alertHour,
    this.exportFormat,
    this.targetScreen,
    this.splitCount,
    this.paymentMethod,
  });
}

/// Türkçe ve İngilizce doğal dil sesli komut çözümleyici + bulanık (fuzzy)
/// abonelik eşleştirici. Saf Dart ile yazılmıştır; platform bağımlılığı yoktur.
class AssistantCommandParser {
  AssistantCommandParser._();

  /// Popüler servislerin konuşma dilindeki takma adları ve fonetik karşılıkları.
  static const Map<String, List<String>> _brandAliases = {
    'youtube premium': [
      'youtube',
      'youtube premium',
      'yt premium',
      'yt',
      'yutup',
      'yutub',
      'youtube music',
    ],
    'netflix': ['netflix', 'netfliks', 'netfiliks'],
    'spotify': ['spotify', 'spotifay', 'spotifi'],
    'amazon prime': ['amazon prime', 'prime video', 'amazon', 'prime'],
    'disney+': ['disney+', 'disney plus', 'disney', 'dizni', 'dizni plus'],
    'apple music': ['apple music', 'apple muzik', 'apple müzik'],
    'icloud+': ['icloud+', 'icloud', 'icloud plus', 'ayklavd', 'i cloud'],
    'google one': ['google one', 'google 1', 'google depolama', 'google drive'],
    'chatgpt plus': [
      'chatgpt plus',
      'chatgpt',
      'chat gpt',
      'openai',
      'cet cipiti',
    ],
    'claude pro': ['claude pro', 'claude', 'anthropic'],
    'github copilot': ['github copilot', 'copilot', 'git hub copilot'],
    'microsoft 365': ['microsoft 365', 'office 365', 'microsoft office', 'office'],
    'xbox game pass': ['xbox game pass', 'game pass', 'gamepass', 'xbox'],
    'playstation plus': [
      'playstation plus',
      'ps plus',
      'ps+',
      'playstation',
      'psn',
    ],
    'spor salonu': ['spor salonu', 'gym', 'fitness salonu', 'macfit'],
    'domain / sunucu': ['domain / sunucu', 'domain', 'sunucu', 'hosting', 'vps'],
  };

  /// Türkiye'de sık kullanılan ek dijital servis şablonları (sesle hızlı ekleme).
  static const List<SubscriptionTemplate> _extendedVoiceTemplates = [
    SubscriptionTemplate(
      name: 'YouTube Music',
      defaultPrice: 59.99,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'music',
    ),
    SubscriptionTemplate(
      name: 'Exxen',
      defaultPrice: 169.00,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'video',
    ),
    SubscriptionTemplate(
      name: 'BluTV',
      defaultPrice: 139.90,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'video',
    ),
    SubscriptionTemplate(
      name: 'TOD',
      defaultPrice: 179.00,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'video',
    ),
    SubscriptionTemplate(
      name: 'GAİN',
      defaultPrice: 149.00,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'video',
    ),
    SubscriptionTemplate(
      name: 'MUBI',
      defaultPrice: 169.00,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'video',
    ),
    SubscriptionTemplate(
      name: 'Hepsiburada Premium',
      defaultPrice: 39.90,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'other',
    ),
    SubscriptionTemplate(
      name: 'Discord Nitro',
      defaultPrice: 104.99,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'software',
    ),
    SubscriptionTemplate(
      name: 'Telegram Premium',
      defaultPrice: 139.99,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'software',
    ),
    SubscriptionTemplate(
      name: 'Canva Pro',
      defaultPrice: 199.99,
      currency: 'TRY',
      billingCycle: 'monthly',
      category: 'software',
    ),
  ];

  /// Türkçe büyük/küçük harf kurallarını bozmadan (`İ` -> `i`, `I` -> `ı`)
  /// küçük harfe çevirir.
  static String normalizeTr(String input) {
    return input
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .replaceAll('i\u0307', 'i')
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Karşılaştırma ve ses tanıma sapmaları için Türkçe karakterleri ASCII'ye
  /// indirger.
  static String foldAscii(String input) {
    return normalizeTr(input)
        .replaceAll('ı', 'i')
        .replaceAll('ş', 's')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c')
        .replaceAll('â', 'a')
        .replaceAll('î', 'i')
        .replaceAll('û', 'u');
  }

  /// Yapılandırılmış (Siri AppIntent / Google Assistant Deep Link) parametreleri
  /// veya doğrudan doğal dil metnini tek bir [ParsedAssistantCommand] nesnesine
  /// dönüştürür.
  static ParsedAssistantCommand parsePayload(Map<String, dynamic> payload) {
    final explicitAction = (payload['action'] as String?)?.trim();
    final query = (payload['query'] ??
            payload['command'] ??
            payload['text'] ??
            payload['q'] ??
            '')
        .toString()
        .trim();

    if (explicitAction != null && explicitAction.isNotEmpty) {
      final mapped = _parseStructured(explicitAction, payload, query);
      if (mapped.action != AssistantActionType.unknown) {
        return mapped;
      }
    }

    if (query.isNotEmpty) {
      return parse(query);
    }

    final feature = (payload['feature'] as String?)?.trim();
    if (feature != null && feature.isNotEmpty) {
      return parse(feature);
    }

    return ParsedAssistantCommand(
      action: AssistantActionType.unknown,
      rawInput: payload.toString(),
    );
  }

  static ParsedAssistantCommand _parseStructured(
    String actionRaw,
    Map<String, dynamic> payload,
    String fallbackQuery,
  ) {
    final act = foldAscii(actionRaw).replaceAll('-', '_');
    final name = _cleanTargetName(
      (payload['name'] ??
              payload['subscription'] ??
              payload['subscriptionName'] ??
              payload['target'] ??
              '')
          .toString(),
    );
    final newName = _cleanTargetName((payload['newName'] ?? '').toString());
    final price = _parseDouble(payload['price'] ?? payload['amount']);
    final currency = _parseCurrencyToken((payload['currency'] ?? '').toString());
    final cycle = _parseCycleToken(
      (payload['billingCycle'] ?? payload['cycle'] ?? '').toString(),
    );
    final category = _parseCategoryToken((payload['category'] ?? '').toString());
    final reminderDays = _parseInt(payload['reminderDays']);
    final trialDays = _parseInt(payload['trialDays']);
    final withinDays = _parseInt(payload['withinDays'] ?? payload['days']);

    switch (act) {
      case 'delete':
      case 'delete_subscription':
      case 'remove':
        if (name == null || name.isEmpty) {
          return fallbackQuery.isNotEmpty
              ? parse(fallbackQuery)
              : ParsedAssistantCommand(
                  action: AssistantActionType.deleteSubscription,
                  rawInput: actionRaw,
                );
        }
        return ParsedAssistantCommand(
          action: AssistantActionType.deleteSubscription,
          rawInput: fallbackQuery.isEmpty ? '$actionRaw:$name' : fallbackQuery,
          targetName: name,
        );
      case 'delete_cancelled':
      case 'clear_cancelled':
        return ParsedAssistantCommand(
          action: AssistantActionType.deleteCancelledSubscriptions,
          rawInput: actionRaw,
        );
      case 'delete_all':
      case 'reset_all':
        return ParsedAssistantCommand(
          action: AssistantActionType.deleteAllData,
          rawInput: actionRaw,
        );
      case 'cancel':
      case 'cancel_subscription':
      case 'pause':
        return ParsedAssistantCommand(
          action: AssistantActionType.cancelSubscription,
          rawInput: fallbackQuery.isEmpty ? '$actionRaw:$name' : fallbackQuery,
          targetName: name,
        );
      case 'reactivate':
      case 'reactivate_subscription':
      case 'resume':
        return ParsedAssistantCommand(
          action: AssistantActionType.reactivateSubscription,
          rawInput: fallbackQuery.isEmpty ? '$actionRaw:$name' : fallbackQuery,
          targetName: name,
        );
      case 'add':
      case 'create':
      case 'add_subscription':
        if ((name == null || name.isEmpty) && fallbackQuery.isNotEmpty) {
          return parse(fallbackQuery);
        }
        return ParsedAssistantCommand(
          action: AssistantActionType.addSubscription,
          rawInput: fallbackQuery.isEmpty ? '$actionRaw:$name' : fallbackQuery,
          targetName: name,
          price: price,
          currency: currency,
          billingCycle: cycle,
          category: category,
          reminderDays: reminderDays,
          trialDays: trialDays,
        );
      case 'update':
      case 'update_price':
      case 'update_subscription':
        return ParsedAssistantCommand(
          action: AssistantActionType.updateSubscription,
          rawInput: fallbackQuery.isEmpty ? '$actionRaw:$name' : fallbackQuery,
          targetName: name,
          newName: newName,
          price: price,
          currency: currency,
          billingCycle: cycle,
          category: category,
          reminderDays: reminderDays,
        );
      case 'pay':
      case 'record_payment':
        return ParsedAssistantCommand(
          action: AssistantActionType.recordPayment,
          rawInput: fallbackQuery.isEmpty ? '$actionRaw:$name' : fallbackQuery,
          targetName: name,
          price: price,
          currency: currency,
        );
      case 'delete_last_payment':
      case 'undo_payment':
        return ParsedAssistantCommand(
          action: AssistantActionType.deleteLastPayment,
          rawInput: fallbackQuery.isEmpty ? '$actionRaw:$name' : fallbackQuery,
          targetName: name,
        );
      case 'summary':
      case 'monthly_summary':
      case 'monthly_total':
        return ParsedAssistantCommand(
          action: AssistantActionType.queryMonthlySummary,
          rawInput: actionRaw,
        );
      case 'yearly_summary':
      case 'projection':
        return ParsedAssistantCommand(
          action: AssistantActionType.queryYearlySummary,
          rawInput: actionRaw,
        );
      case 'upcoming':
      case 'upcoming_renewals':
        return ParsedAssistantCommand(
          action: AssistantActionType.queryUpcomingRenewals,
          rawInput: actionRaw,
          withinDays: withinDays ?? 7,
        );
      case 'most_expensive':
        return ParsedAssistantCommand(
          action: AssistantActionType.queryMostExpensive,
          rawInput: actionRaw,
        );
      case 'price_increases':
      case 'zam_analizi':
        return ParsedAssistantCommand(
          action: AssistantActionType.queryPriceIncreases,
          rawInput: actionRaw,
        );
      case 'detail':
      case 'status':
      case 'subscription_detail':
        return ParsedAssistantCommand(
          action: AssistantActionType.querySubscriptionDetail,
          rawInput: fallbackQuery.isEmpty ? '$actionRaw:$name' : fallbackQuery,
          targetName: name,
        );
      case 'list':
      case 'list_subscriptions':
        return ParsedAssistantCommand(
          action: AssistantActionType.listSubscriptions,
          rawInput: actionRaw,
          filterStatus: (payload['status'] as String?) ?? 'active',
        );
      case 'set_budget':
      case 'budget':
        return ParsedAssistantCommand(
          action: AssistantActionType.setBudget,
          rawInput: actionRaw,
          price: price ?? 0,
          currency: currency,
        );
      case 'set_currency':
        return ParsedAssistantCommand(
          action: AssistantActionType.setDisplayCurrency,
          rawInput: actionRaw,
          currency: currency,
        );
      case 'set_fx':
      case 'set_exchange_rate':
        return ParsedAssistantCommand(
          action: AssistantActionType.setExchangeRate,
          rawInput: actionRaw,
          price: price,
          currency: currency,
        );
      case 'set_theme':
      case 'theme':
        return ParsedAssistantCommand(
          action: AssistantActionType.setTheme,
          rawInput: actionRaw,
          themeMode: _parseThemeToken((payload['mode'] ?? '').toString()),
        );
      case 'set_notifications':
        return ParsedAssistantCommand(
          action: AssistantActionType.setNotifications,
          rawInput: actionRaw,
          notificationsEnabled: _parseBool(payload['enabled']),
          alertHour: _parseInt(payload['alertHour']),
        );
      case 'export':
        return ParsedAssistantCommand(
          action: AssistantActionType.exportData,
          rawInput: actionRaw,
          exportFormat:
              (payload['format'] as String?)?.toLowerCase().trim() ?? 'json',
        );
      case 'open':
      case 'navigate':
        return ParsedAssistantCommand(
          action: AssistantActionType.navigateScreen,
          rawInput: actionRaw,
          targetScreen: _parseScreenToken(
            (payload['screen'] ?? payload['feature'] ?? '').toString(),
          ),
          targetName: name,
        );
      default:
        return const ParsedAssistantCommand(
          action: AssistantActionType.unknown,
          rawInput: '',
        );
    }
  }

  /// Doğal dil sesli komutunu çözümler.
  ///
  /// Örnek:
  /// - `"Hey Siri Abonelik Yöneticisinde YouTube aboneliğini sil"`
  /// - `"Ok Google Abonelik Yöneticisi'nde aylık 150 TL Exxen aboneliği ekle"`
  /// - `"Netflix aboneliğini iptal et"`
  /// - `"YouTube fiyatını 120 TL yap"`
  /// - `"Aylık toplam giderim ne kadar?"`
  static ParsedAssistantCommand parse(String rawInput) {
    final cleaned = _stripWakeAndAppPhrases(rawInput);
    final norm = normalizeTr(cleaned);
    final ascii = foldAscii(cleaned);

    if (ascii.isEmpty) {
      return ParsedAssistantCommand(
        action: AssistantActionType.unknown,
        rawInput: rawInput,
      );
    }

    // 1) Toplu silme / sıfırlama komutları
    if (RegExp(
      r'\b(iptal edilen|iptal edilmis|pasif)\s+(?:tum\s+)?(?:abonelikleri|uyelikleri|olanlari)\s+(sil|kaldir|temizle)\b',
    ).hasMatch(ascii)) {
      return ParsedAssistantCommand(
        action: AssistantActionType.deleteCancelledSubscriptions,
        rawInput: rawInput,
      );
    }

    if (RegExp(
      r'\b(tum|butun|hepsini)\s+(abonelikleri|aboneliklerimi|verileri|kayitlari)\s+(sil|sifirla|temizle|kaldir)\b',
    ).hasMatch(ascii) ||
        RegExp(r'\bdelete\s+all\s+(subscriptions|data)\b').hasMatch(ascii)) {
      return ParsedAssistantCommand(
        action: AssistantActionType.deleteAllData,
        rawInput: rawInput,
      );
    }

    // 2) Ayarlar: Tema (karanlık / açık / sistem)
    if (RegExp(r'\b(karanlik|koyu|gece|dark)\s*(mod\w*|tema\w*)\b')
            .hasMatch(ascii) ||
        RegExp(r'\b(acik|aydinlik|gunduz|light)\s*(mod\w*|tema\w*)\b')
            .hasMatch(ascii) ||
        RegExp(r'\bsistem\s+tema\w*\b').hasMatch(ascii)) {
      String mode = 'system';
      if (RegExp(r'\b(karanlik|koyu|gece|dark)\b').hasMatch(ascii)) {
        mode = RegExp(r'\b(kapat|cik|iptal)\b').hasMatch(ascii)
            ? 'light'
            : 'dark';
      } else if (RegExp(r'\b(acik|aydinlik|gunduz|light)\b').hasMatch(ascii)) {
        mode = 'light';
      }
      return ParsedAssistantCommand(
        action: AssistantActionType.setTheme,
        rawInput: rawInput,
        themeMode: mode,
      );
    }

    // 3) Ayarlar: Genel veya kategori bazlı bütçe belirleme / kaldırma
    if (ascii.contains('butce')) {
      final budgetCategory = _extractCategory(norm);
      final amount = _extractPrice(norm);
      if (RegExp(r'\b(kaldir|sifirla|iptal|kapat|sil)\b').hasMatch(ascii)) {
        return ParsedAssistantCommand(
          action: AssistantActionType.setBudget,
          rawInput: rawInput,
          price: 0,
          category: budgetCategory,
        );
      }
      if (amount != null) {
        return ParsedAssistantCommand(
          action: AssistantActionType.setBudget,
          rawInput: rawInput,
          price: amount,
          currency: _extractCurrency(norm),
          category: budgetCategory,
        );
      }
    }

    // 4) Ayarlar: Döviz kuru güncelleme
    if (RegExp(
      r'\b(dolar|usd|euro|avro|eur|sterlin|pound|gbp|frank|chf)\s+kuru\w*\b',
    ).hasMatch(ascii)) {
      final rate = _extractPrice(norm);
      if (rate != null && rate > 0) {
        String targetCurrency = 'USD';
        if (RegExp(r'\b(euro|avro|eur)\b').hasMatch(ascii)) {
          targetCurrency = 'EUR';
        } else if (RegExp(r'\b(sterlin|pound|gbp)\b').hasMatch(ascii)) {
          targetCurrency = 'GBP';
        } else if (RegExp(r'\b(frank|chf)\b').hasMatch(ascii)) {
          targetCurrency = 'CHF';
        }
        return ParsedAssistantCommand(
          action: AssistantActionType.setExchangeRate,
          rawInput: rawInput,
          price: rate,
          currency: targetCurrency,
        );
      }
    }

    // 5) Ayarlar: Görüntüleme para birimi
    if (RegExp(
          r'\b(para\s+birimi\w*|goruntuleme\s+birimi\w*|ana\s+para\s+birimi\w*)\b',
        ).hasMatch(ascii) ||
        RegExp(
          r'\b(tl|try|turk\s+lirasi|dolar|usd|euro|avro|eur|sterlin|pound|gbp|frank|chf)\s+olarak\s+goster\b',
        ).hasMatch(ascii)) {
      final curr = _extractCurrency(norm);
      if (curr != null) {
        return ParsedAssistantCommand(
          action: AssistantActionType.setDisplayCurrency,
          rawInput: rawInput,
          currency: curr,
        );
      }
    }

    // 6) Ayarlar: Bildirimler ve bildirim saati
    if (RegExp(r'\bbildirim\s+saati\w*\b').hasMatch(ascii)) {
      final hourMatch = RegExp(r'\b([01]?\d|2[0-3])(?::00)?\b').firstMatch(ascii);
      if (hourMatch != null) {
        return ParsedAssistantCommand(
          action: AssistantActionType.setNotifications,
          rawInput: rawInput,
          notificationsEnabled: true,
          alertHour: int.tryParse(hourMatch.group(1)!),
        );
      }
    }
    if (RegExp(r'\bbildirimleri\s+(ac|etkinlestir|aktif\s+et|kapat|durdur|devre\s+disi)\b')
        .hasMatch(ascii)) {
      final enable =
          !RegExp(r'\b(kapat|durdur|devre\s+disi)\b').hasMatch(ascii);
      return ParsedAssistantCommand(
        action: AssistantActionType.setNotifications,
        rawInput: rawInput,
        notificationsEnabled: enable,
      );
    }

    // 7) Veri Dışa Aktarma (JSON / CSV / ICS)
    if (RegExp(
      r'\b(yedek\s+al|yedekle|json\s+yedeg\w*|json\s+disa\s+aktar|csv\s+disa\s+aktar|csv\s+indir|takvime\s+aktar|ics\s+aktar)\b',
    ).hasMatch(ascii)) {
      var format = 'json';
      if (ascii.contains('csv')) {
        format = 'csv';
      } else if (ascii.contains('takvim') || ascii.contains('ics')) {
        format = 'ics';
      }
      return ParsedAssistantCommand(
        action: AssistantActionType.exportData,
        rawInput: rawInput,
        exportFormat: format,
      );
    }

    // 8) Ödeme geçmişi işlemleri (son ödemeyi sil / ödeme kaydet)
    if (RegExp(
      r'\bson\s+odeme\w*\s+(sil|kaldir|geri\s+al)\b',
    ).hasMatch(ascii)) {
      final target = _extractTargetName(
        norm,
        removePatterns: [
          r'\bson\s+[oö]deme\w*',
          r'\b(sil|kaldır|kaldir|geri\s+al)\b',
          r'\biçin\b',
          r'\bicin\b',
        ],
      );
      return ParsedAssistantCommand(
        action: AssistantActionType.deleteLastPayment,
        rawInput: rawInput,
        targetName: target,
      );
    }

    if (RegExp(
          r'\b(odeme\w*\s+(kaydet|ekle|yapildi|isle)|odendi\s+olarak\s+isaretle|faturasini\s+odedim)\b',
        ).hasMatch(ascii) ||
        RegExp(r'\brecord\s+payment\b').hasMatch(ascii)) {
      final price = _extractPrice(norm);
      final currency = _extractCurrency(norm);
      final target = _extractTargetName(
        norm,
        removePatterns: [
          r'\b[oö]deme\w*',
          r'\b(kaydet|ekle|yapıldı|yapildi|işle|isle|[oö]dendi|olarak|işaretle|isaretle|faturasını|faturasini|[oö]dedim)\b',
          r'\brecord\s+payment\b',
          r'\bfor\b',
          r'\biçin\b',
          r'\bicin\b',
        ],
        stripNumbersAndCurrency: true,
      );
      return ParsedAssistantCommand(
        action: AssistantActionType.recordPayment,
        rawInput: rawInput,
        targetName: target,
        price: price,
        currency: currency,
      );
    }

    // 9) Finansal sorgular ve özetler
    if (RegExp(
      r'\b(zam\s+gelen|zamlanan|fiyati\s+artan|zam\s+analizi)\b',
    ).hasMatch(ascii)) {
      return ParsedAssistantCommand(
        action: AssistantActionType.queryPriceIncreases,
        rawInput: rawInput,
      );
    }

    if (RegExp(
      r'\b(en\s+pahali|en\s+yuksek\s+ucretli|en\s+cok\s+para\s+giden|most\s+expensive)\b',
    ).hasMatch(ascii)) {
      return ParsedAssistantCommand(
        action: AssistantActionType.queryMostExpensive,
        rawInput: rawInput,
      );
    }

    if (RegExp(
      r'\b(yaklasan|siradaki|bu\s+hafta|onumuzdeki|yakin\s+zamanda)\b.*\b(odeme\w*|yenileme\w*|fatura\w*|abonelik\w*|ne\s+var|hangileri)\b',
    ).hasMatch(ascii) ||
        RegExp(r'\b(upcoming\s+renewals|next\s+payment)\b').hasMatch(ascii)) {
      var days = 7;
      if (ascii.contains('bugun')) {
        days = 0;
      } else if (ascii.contains('yarin')) {
        days = 1;
      } else if (ascii.contains('bu ay') || ascii.contains('30 gun')) {
        days = 30;
      } else {
        final m = RegExp(r'(\d+)\s*gun').firstMatch(ascii);
        if (m != null) days = int.tryParse(m.group(1)!) ?? 7;
      }
      return ParsedAssistantCommand(
        action: AssistantActionType.queryUpcomingRenewals,
        rawInput: rawInput,
        withinDays: days,
      );
    }

    if (RegExp(
      r'\b(yillik|senelik|yilda|12\s+aylik)\b.*\b(toplam|gider\w*|harcama\w*|maliyet\w*|projeksiyon\w*|ne\s+kadar|kac\s+lira|kac\s+para)\b',
    ).hasMatch(ascii) ||
        ascii.contains('12 aylik projeksiyon') ||
        ascii.contains('yearly total')) {
      return ParsedAssistantCommand(
        action: AssistantActionType.queryYearlySummary,
        rawInput: rawInput,
      );
    }

    if (RegExp(
          r'\b(aylik|ayda|bu\s+ay|toplam)\b.*\b(gider\w*|harcama\w*|tutar\w*|maliyet\w*|ucret\w*|odeme\w*|ne\s+kadar|kac\s+para|kac\s+tl|kac\s+lira)\b',
        ).hasMatch(ascii) ||
        RegExp(
          r'\b(ozet\s+ver|finansal\s+ozet|durum\s+nedir|ayda\s+ne\s+kadar\s+oduyorum|monthly\s+total|total\s+spending)\b',
        ).hasMatch(ascii)) {
      return ParsedAssistantCommand(
        action: AssistantActionType.queryMonthlySummary,
        rawInput: rawInput,
      );
    }

    if (RegExp(
      r'\b(aboneliklerimi|abonelikleri|aktif\s+abonelikleri|iptal\s+edilen\s+abonelikleri|uyeliklerimi)\s*(listele|say|soyle|goster|oku)\b',
    ).hasMatch(ascii) ||
        RegExp(
          r'\b(hangi\s+aboneliklerim\s+var|kac\s+(?:tane\s+)?aboneligim\s+var|list\s+subscriptions)\b',
        ).hasMatch(ascii)) {
      var filter = 'active';
      if (ascii.contains('iptal')) {
        filter = 'cancelled';
      } else if (ascii.contains('tum') || ascii.contains('hepsi')) {
        filter = 'all';
      }
      return ParsedAssistantCommand(
        action: AssistantActionType.listSubscriptions,
        rawInput: rawInput,
        filterStatus: filter,
      );
    }

    // 10) Yeniden aktifleştirme (iptali geri al — "iptal et" kontrolünden ÖNCE gelmeli!)
    if (RegExp(
          r'\b(iptalini\s+geri\s+al|yeniden\s+aktif\s+et|tekrar\s+aktif\s+et|aktiflestir|aktif\s+et|yeniden\s+baslat|devam\s+ettir)\b',
        ).hasMatch(ascii) ||
        RegExp(r'\b(reactivate|resume)\b').hasMatch(ascii)) {
      final target = _extractTargetName(
        norm,
        removePatterns: [
          r'\biptalini\s+geri\s+al\b',
          r'\byeniden\s+aktif\s+et\b',
          r'\btekrar\s+aktif\s+et\b',
          r'\baktifleştir\w*',
          r'\baktiflestir\w*',
          r'\baktif\s+et\b',
          r'\byeniden\s+başlat\w*',
          r'\byeniden\s+baslat\w*',
          r'\bdevam\s+ettir\b',
          r'\breactivate\b',
          r'\bresume\b',
        ],
      );
      return ParsedAssistantCommand(
        action: AssistantActionType.reactivateSubscription,
        rawInput: rawInput,
        targetName: target,
      );
    }

    // 11) Abonelik İptal Etme / Durdurma
    if (RegExp(
          r'\b(iptal\s+et|iptal\s+eyle|durdur|askiya\s+al|dondur|pasife\s+al|sonlandir)\b',
        ).hasMatch(ascii) ||
        RegExp(r'\bcancel\b').hasMatch(ascii)) {
      final target = _extractTargetName(
        norm,
        removePatterns: [
          r'\biptal\s+et\b',
          r'\biptal\s+eyle\b',
          r'\bdurdur\b',
          r'\baskıya\s+al\b',
          r'\baskiya\s+al\b',
          r'\bdondur\b',
          r'\bpasife\s+al\b',
          r'\bsonlandır\b',
          r'\bsonlandir\b',
          r'\bcancel\b',
        ],
      );
      return ParsedAssistantCommand(
        action: AssistantActionType.cancelSubscription,
        rawInput: rawInput,
        targetName: target,
      );
    }

    // 12) Abonelik Silme / Kaldırma ("youtube aboneliğini sil")
    if (RegExp(r'\b(sil|siliver|kaldir|yok\s+et|cikar)\b').hasMatch(ascii) ||
        RegExp(r'\b(delete|remove)\b').hasMatch(ascii)) {
      final target = _extractTargetName(
        norm,
        removePatterns: [
          r'\bsiliver\b',
          r'\bsil\b',
          r'\bkaldır\b',
          r'\bkaldir\b',
          r'\byok\s+et\b',
          r'\bçıkar\b',
          r'\bcikar\b',
          r'\bdelete\b',
          r'\bremove\b',
        ],
      );
      return ParsedAssistantCommand(
        action: AssistantActionType.deleteSubscription,
        rawInput: rawInput,
        targetName: target,
      );
    }

    // 13) Abonelik Güncelleme (fiyat, döngü, hatırlatma günü, ad değiştirme)
    final renameMatch = RegExp(
      r'^(.+?)\s+(?:adını|adini|ismini)\s+(.+?)\s+(?:olarak\s+)?(?:değiştir|degistir|yap|güncelle|guncelle)$',
    ).firstMatch(norm);
    if (renameMatch != null) {
      return ParsedAssistantCommand(
        action: AssistantActionType.updateSubscription,
        rawInput: rawInput,
        targetName: _cleanTargetName(renameMatch.group(1)!),
        newName: _cleanTargetName(renameMatch.group(2)!),
      );
    }

    if (RegExp(
          r'\b(fiyatini|ucretini|tutarini|hatirlatmasini|hatirlatma\s+gununu|kategorisini|dongusunu)\b',
        ).hasMatch(ascii) ||
        (RegExp(r'\b(guncelle|degistir|revize\s+et)\b').hasMatch(ascii)) ||
        (RegExp(r'\b(yap)\b').hasMatch(ascii) &&
            (_extractPrice(norm) != null ||
                _extractBillingCycle(norm) != null))) {
      final price = _extractPrice(norm);
      final currency = _extractCurrency(norm);
      final cycle = _extractBillingCycle(norm);
      final category = _extractCategory(norm);
      final splitCount = _extractSplitCount(norm);
      int? reminderDays;
      final remMatch =
          RegExp(r'hatirlatma\w*\s+(\d+)\s*gun').firstMatch(ascii) ??
              RegExp(r'(\d+)\s*gun\s+once\s+hatirlat').firstMatch(ascii);
      if (remMatch != null) {
        reminderDays = int.tryParse(remMatch.group(1)!);
      }

      final target = _extractTargetName(
        norm,
        removePatterns: [
          r'\bfiyatını\b',
          r'\bfiyatini\b',
          r'\bfiyatı\b',
          r'\bfiyati\b',
          r'\bücretini\b',
          r'\bucretini\b',
          r'\btutarını\b',
          r'\btutarini\b',
          r'\bhatırlatma\s+gününü\b',
          r'\bhatirlatma\s+gununu\b',
          r'\bhatırlatmasını\b',
          r'\bhatirlatmasini\b',
          r'\bkategorisini\b',
          r'\bdöngüsünü\b',
          r'\bdongusunu\b',
          r'\bolarak\b',
          r'\bgüncelle\b',
          r'\bguncelle\b',
          r'\bdeğiştir\b',
          r'\bdegistir\b',
          r'\brevize\s+et\b',
          r'\byap\b',
          r'\bhaftalık\b',
          r'\bhaftalik\b',
          r'\b3\s*aylık\b',
          r'\b3\s*aylik\b',
          r'\b6\s*aylık\b',
          r'\b6\s*aylik\b',
          r'\baylık\b',
          r'\baylik\b',
          r'\byıllık\b',
          r'\byillik\b',
          r'\bsenelik\b',
          r'\d+\s*ki[şs]ilik',
          r'\d+\s*ortak',
          r'\d+\s*gün(?:\s*önce)?',
          r'\d+\s*gun(?:\s*once)?',
        ],
        stripNumbersAndCurrency: true,
      );

      if (target != null && target.isNotEmpty) {
        return ParsedAssistantCommand(
          action: AssistantActionType.updateSubscription,
          rawInput: rawInput,
          targetName: target,
          price: price,
          currency: currency,
          billingCycle: cycle,
          category: category,
          reminderDays: reminderDays,
          splitCount: splitCount,
        );
      }
    }

    // 14) Abonelik Ekleme / Oluşturma
    if (RegExp(
          r'\b(ekle|olustur|kaydet|tanimla|baslat|abone\s+oldum)\b',
        ).hasMatch(ascii) ||
        RegExp(r'\b(add|create)\b').hasMatch(ascii)) {
      if (RegExp(
        r'^(yeni\s+)?abonelik\s+ekle(\s+ekranini\s+ac)?$',
      ).hasMatch(ascii)) {
        return ParsedAssistantCommand(
          action: AssistantActionType.navigateScreen,
          rawInput: rawInput,
          targetScreen: AssistantTargetScreen.addSubscription,
        );
      }

      int? trialDays;
      final trialMatch = RegExp(
        r'(\d+)\s*gun\s*deneme(?:li|\s*sureli)?',
      ).firstMatch(ascii);
      if (trialMatch != null) {
        trialDays = int.tryParse(trialMatch.group(1)!);
      }

      int? reminderDays;
      final remMatch = RegExp(
        r'(\d+)\s*gun\s*once\s*(?:hatirlat|uyar)',
      ).firstMatch(ascii);
      if (remMatch != null) {
        reminderDays = int.tryParse(remMatch.group(1)!);
      }

      final splitCount = _extractSplitCount(norm);

      // Deneme/hatırlatma/ortak paylaşım sayılarını temizledikten sonra fiyatı çek
      final normWithoutDays = norm
          .replaceAll(
            RegExp(r'\d+\s*g[üu]n\s*deneme(?:li|\s*s[üu]reli)?'),
            ' ',
          )
          .replaceAll(
            RegExp(r'\d+\s*g[üu]n\s*[öo]nce\s*(?:hat[ıi]rlat\w*|uyar\w*)'),
            ' ',
          )
          .replaceAll(
            RegExp(r'\b\d+\s*(?:ki[şs]ilik|ortak|ki[şs]i)\b'),
            ' ',
          )
          .replaceAll(
            RegExp(r'\b(?:3|6|üç|altı|alti)\s*ayl[ıi]k\b'),
            ' ',
          );

      final price = _extractPrice(normWithoutDays);
      final currency = _extractCurrency(normWithoutDays);
      final cycle = _extractBillingCycle(norm);
      final category = _extractCategory(normWithoutDays);

      final target = _extractTargetName(
        normWithoutDays,
        removePatterns: [
          r'\byeni\b',
          r'\bekle\b',
          r'\boluştur\b',
          r'\bolustur\b',
          r'\bkaydet\b',
          r'\btanımla\b',
          r'\btanimla\b',
          r'\bbaşlat\b',
          r'\bbaslat\b',
          r'\babone\s+oldum\b',
          r'\badd\b',
          r'\bcreate\b',
          r'\bhaftalık\b',
          r'\bhaftalik\b',
          r'\bçeyrek\b',
          r'\bceyrek\b',
          r'\baylık\b',
          r'\baylik\b',
          r'\byıllık\b',
          r'\byillik\b',
          r'\bsenelik\b',
          r'\bweekly\b',
          r'\bquarterly\b',
          r'\bsemiannual\b',
          r'\bmonthly\b',
          r'\byearly\b',
          r'\bvideo\b',
          r'\bmüzik\b',
          r'\bmuzik\b',
          r'\bbulut\b',
          r'\boyun\b',
          r'\bfitness\b',
          r'\byazılım\b',
          r'\byazilim\b',
        ],
        stripNumbersAndCurrency: true,
      );

      return ParsedAssistantCommand(
        action: AssistantActionType.addSubscription,
        rawInput: rawInput,
        targetName: target,
        price: price,
        currency: currency,
        billingCycle: cycle,
        category: category,
        reminderDays: reminderDays,
        trialDays: trialDays,
        splitCount: splitCount,
      );
    }

    // 15) Ekran Açma / Gezinme
    if (RegExp(r'\b(ac|goster|git)\b').hasMatch(ascii) ||
        RegExp(r'\bopen\b').hasMatch(ascii)) {
      if (RegExp(r'\b(istatistik\w*|analiz\w*|grafik\w*|rapor\w*|insights)\b')
          .hasMatch(ascii)) {
        return ParsedAssistantCommand(
          action: AssistantActionType.navigateScreen,
          rawInput: rawInput,
          targetScreen: AssistantTargetScreen.insights,
        );
      }
      if (RegExp(r'\b(takvim\w*|calendar)\b').hasMatch(ascii)) {
        return ParsedAssistantCommand(
          action: AssistantActionType.navigateScreen,
          rawInput: rawInput,
          targetScreen: AssistantTargetScreen.calendar,
        );
      }
      if (RegExp(r'\b(asistan\w*|siri\w*|sesli\s+komut\w*)\b')
          .hasMatch(ascii)) {
        return ParsedAssistantCommand(
          action: AssistantActionType.navigateScreen,
          rawInput: rawInput,
          targetScreen: AssistantTargetScreen.voiceAssistant,
        );
      }
      if (RegExp(r'\b(ayar\w*|settings)\b').hasMatch(ascii)) {
        return ParsedAssistantCommand(
          action: AssistantActionType.navigateScreen,
          rawInput: rawInput,
          targetScreen: AssistantTargetScreen.settings,
        );
      }
      if (RegExp(r'\b(ana\s+ekran\w*|ana\s+sayfa\w*|dashboard)\b')
          .hasMatch(ascii)) {
        return ParsedAssistantCommand(
          action: AssistantActionType.navigateScreen,
          rawInput: rawInput,
          targetScreen: AssistantTargetScreen.dashboard,
        );
      }
      final detailTarget = _extractTargetName(
        norm,
        removePatterns: [
          r'\bdetayını\b',
          r'\bdetayini\b',
          r'\bdetayı\b',
          r'\bdetayi\b',
          r'\bsayfasını\b',
          r'\bsayfasini\b',
          r'\baç\b',
          r'\bac\b',
          r'\bgöster\b',
          r'\bgoster\b',
          r'\bopen\b',
        ],
      );
      if (detailTarget != null && detailTarget.isNotEmpty) {
        return ParsedAssistantCommand(
          action: AssistantActionType.navigateScreen,
          rawInput: rawInput,
          targetScreen: AssistantTargetScreen.subscriptionDetail,
          targetName: detailTarget,
        );
      }
    }

    // 16) Tekil Abonelik Sorgulama ("YouTube ne kadar?", "Netflix ne zaman yenileniyor?")
    if (RegExp(
      r'\b(ne\s+kadar|kac\s+lira|kac\s+tl|kac\s+para|ne\s+zaman\s+yenilen\w*|yenileme\s+tarihi|detay\w*|durumu\s+nedir|bilgi\s+ver)\b',
    ).hasMatch(ascii)) {
      final target = _extractTargetName(
        norm,
        removePatterns: [
          r'\bne\s+kadar\b',
          r'\bkaç\s+(?:lira|tl|para|dolar|euro)\b',
          r'\bkac\s+(?:lira|tl|para|dolar|euro)\b',
          r'\bne\s+zaman\s+yenilen\w*',
          r'\byenileme\s+tarihi(?:\s+ne\s+zaman)?\b',
          r'\bdetay\w*',
          r'\bdurumu(?:\s+nedir)?\b',
          r'\bhakkında\s+bilgi(?:\s+ver)?\b',
          r'\bbilgi\s+ver\b',
        ],
      );
      if (target != null && target.isNotEmpty) {
        return ParsedAssistantCommand(
          action: AssistantActionType.querySubscriptionDetail,
          rawInput: rawInput,
          targetName: target,
        );
      }
    }

    return ParsedAssistantCommand(
      action: AssistantActionType.unknown,
      rawInput: rawInput,
    );
  }

  /// Mevcut abonelik listesi içinde konuşulan [spokenName] değerine en iyi
  /// uyan aboneliği bulur (birebir, Türkçe hal eki soyulmuş, marka takma adı,
  /// ön-ek/kelime eşleşmesi ve Levenshtein yakınlığı sıralamasıyla).
  static Subscription? findBestSubscriptionMatch(
    List<Subscription> subscriptions,
    String? spokenName, {
    bool? preferActive,
  }) {
    if (spokenName == null || spokenName.trim().isEmpty || subscriptions.isEmpty) {
      return null;
    }

    final queryAscii = foldAscii(_stripPossessiveAndCaseSuffixes(spokenName));
    final rawAscii = foldAscii(spokenName);
    if (queryAscii.isEmpty) return null;

    // Marka takma adı kanonikleştirmesi (örn. "youtube" -> "youtube premium")
    final canonicalAliases = <String>{queryAscii, rawAscii};
    _brandAliases.forEach((canonical, aliases) {
      if (aliases.any((a) => foldAscii(a) == queryAscii || foldAscii(a) == rawAscii)) {
        canonicalAliases.add(foldAscii(canonical));
        for (final a in aliases) {
          canonicalAliases.add(foldAscii(a));
        }
      }
    });

    Subscription? best;
    var bestScore = 0;

    for (final sub in subscriptions) {
      final subAscii = foldAscii(sub.name);
      final subStem = foldAscii(_stripPossessiveAndCaseSuffixes(sub.name));
      var score = 0;

      if (subAscii == rawAscii || subAscii == queryAscii) {
        score = 100;
      } else if (subStem == queryAscii) {
        score = 96;
      } else if (_matchesTurkishInflectedForm(subAscii, rawAscii)) {
        score = 95;
      } else if (canonicalAliases.contains(subAscii)) {
        score = 93;
      } else if (subAscii.startsWith('$queryAscii ') ||
          queryAscii.startsWith('$subAscii ')) {
        score = 90;
      } else if (subAscii.split(' ').contains(queryAscii) &&
          queryAscii.length >= 2) {
        score = 87;
      } else if (subAscii.contains(queryAscii) && queryAscii.length >= 3) {
        score = 82;
      } else if (queryAscii.contains(subAscii) && subAscii.length >= 3) {
        score = 80;
      } else if (subAscii.length >= 4 && queryAscii.length >= 4) {
        final dist = _levenshtein(subAscii, queryAscii);
        final maxDist = subAscii.length >= 7 ? 2 : 1;
        if (dist <= maxDist) {
          score = 75 - dist * 5;
        }
      }

      if (score > 0 && preferActive != null) {
        if (preferActive && !sub.isCancelled) score += 2;
        if (!preferActive && sub.isCancelled) score += 2;
      }

      if (score > bestScore) {
        bestScore = score;
        best = sub;
      }
    }

    return bestScore >= 70 ? best : null;
  }

  /// Konuşulan servis adına karşılık gelen hazır şablonu bulur (varsa).
  static SubscriptionTemplate? findMatchingTemplate(String? spokenName) {
    if (spokenName == null || spokenName.trim().isEmpty) return null;
    final queryAscii = foldAscii(_stripPossessiveAndCaseSuffixes(spokenName));
    final allTemplates = [...PopularTemplates.all, ..._extendedVoiceTemplates];

    String? canonicalTarget;
    _brandAliases.forEach((canonical, aliases) {
      if (aliases.any((a) => foldAscii(a) == queryAscii)) {
        canonicalTarget = foldAscii(canonical);
      }
    });

    for (final t in allTemplates) {
      final tAscii = foldAscii(t.name);
      if (tAscii == queryAscii || (canonicalTarget != null && tAscii == canonicalTarget)) {
        return t;
      }
    }

    for (final t in allTemplates) {
      final tAscii = foldAscii(t.name);
      if (tAscii.startsWith('$queryAscii ') ||
          (queryAscii.length >= 4 && tAscii.contains(queryAscii))) {
        return t;
      }
    }
    return null;
  }

  // ---------- İç Yardımcılar ----------

  static const String _trWordClass = r'[a-z0-9çğıöşüâîû]';
  static const String _trBoundary =
      r'(?:(?<![a-z0-9çğıöşüâîû])(?=[a-z0-9çğıöşüâîû])|(?<=[a-z0-9çğıöşüâîû])(?![a-z0-9çğıöşüâîû]))';

  /// Dart RegExp'in ASCII-only `\b` ve `\w` davranışını Türkçe harfleri
  /// (`ç, ğ, ı, ö, ş, ü, â, î, û`) kapsayacak şekilde uyarlar.
  static RegExp _trRegExp(String pattern) {
    final adapted = pattern
        .replaceAll(r'\b', _trBoundary)
        .replaceAll(r'\w', _trWordClass);
    return RegExp(adapted);
  }

  static String _stripWakeAndAppPhrases(String raw) {
    var s = normalizeTr(raw);
    // Noktalama temizliği (ondalık ayırıcı ve + işareti korunur)
    s = s.replaceAll(RegExp(r'[?!";:()]'), ' ');

    // Asistan uyandırma kelimeleri
    s = s.replaceAll(
      RegExp(
        r'^\s*(hey\s+siri|siri|hey\s+google|ok\s+google|okay\s+google|google\s+asistan|google\s+assistant)[,\s]*',
      ),
      '',
    );

    const appSuffixPattern =
        r"(?:'?(?:n?d[ea](?:ki(?:n[ıiuü])?)?|n?d[ea]n|y?l[ea]|n?[ıiuü]n|[ıi])"
        r"|\s+uygulamas[ıi](?:'?(?:n?d[ea](?:ki(?:n[ıiuü])?)?|n?d[ea]n)|(?:\s+i[çc]inde(?:ki)?))?"
        r"|\s+i[çc]inde(?:ki)?)?";

    // Uygulama adı kalıpları ("abonelik yöneticisinde", "Abonelik Yöneticisi'nde", "yöneicisinde", vb.)
    s = s.replaceAll(
      RegExp(
        r'(?<![a-z0-9çğıöşüâîû])abonelik\s+y[oö]ne?t?icisi'
        '$appSuffixPattern'
        r'(?![a-z0-9çğıöşüâîû])',
      ),
      ' ',
    );
    s = s.replaceAll(
      RegExp(
        r'(?<![a-z0-9çğıöşüâîû])abonelik\s+sistemi'
        '$appSuffixPattern'
        r'(?![a-z0-9çğıöşüâîû])',
      ),
      ' ',
    );
    s = s.replaceAll(
      RegExp(
        r'\b(?:in|on|using|with|from)\s+subscription\s+manager\b',
      ),
      ' ',
    );
    s = s.replaceAll(_trRegExp(r'\blütfen\b|\blutfen\b|\bplease\b'), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String? _extractTargetName(
    String normalizedInput, {
    required List<String> removePatterns,
    bool stripNumbersAndCurrency = false,
  }) {
    var s = normalizedInput;
    for (final pattern in removePatterns) {
      s = s.replaceAll(_trRegExp(pattern), ' ');
    }
    if (stripNumbersAndCurrency) {
      s = s.replaceAll(
        RegExp(
          r'(?:₺|\$|€)?\s*\d+(?:[.,]\d+)?\s*(?:(?:tl|try|türk\s+lirası|turk\s+lirasi|lira|dolar|usd|dollar|euro|avro|eur)(?![a-z0-9çğıöşüâîû])|₺|\$|€)?',
        ),
        ' ',
      );
      s = s.replaceAll(
        _trRegExp(r'\b(tl|try|lira|dolar|usd|euro|avro|eur)\b'),
        ' ',
      );
    }
    // "aboneliğini", "aboneliğimi", "aboneliği", "üyeliğini" gibi genel ekleri soy
    s = s.replaceAll(
      _trRegExp(
        r'\b(aboneliğini|aboneligini|aboneliğimi|aboneligimi|aboneliği|aboneligi|abonelik|üyeliğini|uyeligini|üyeliğimi|uyeligimi|üyeliği|uyeligi|üyelik|uyelik|paketini|planını|planini|subscription)\b',
      ),
      ' ',
    );
    return _cleanTargetName(s);
  }

  static String? _cleanTargetName(String raw) {
    var s = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (s.isEmpty) return null;
    // Kesme işareti ile gelen Türkçe çekim eklerini soy ("Netflix'i" -> "Netflix")
    s = s.replaceAll(
      RegExp(r"['’](?:y?[ıiuü]|n?[ıiuü]|y?[ae]|[dt][ae]n|[dt][ae]|n?[ıiuü]n)$"),
      '',
    );
    s = s.replaceAll(RegExp(r'^[\s,.\-]+|[\s,.\-]+$'), '').trim();
    if (s.isEmpty) return null;
    return _prettifyBrandOrTitle(s);
  }

  static String _stripPossessiveAndCaseSuffixes(String input) {
    var s = normalizeTr(input);
    s = s.replaceAll(
      RegExp(r"['’](?:y?[ıiuü]|n?[ıiuü]|y?[ae]|[dt][ae]n|[dt][ae]|n?[ıiuü]n)$"),
      '',
    );
    return s.trim();
  }

  /// Kesme işareti olmadan bitişik yazılan Türkçe hal eklerini yakalar:
  /// örn. `netflixi` -> `netflix`, `youtubeu` -> `youtube`, `spotifyi` -> `spotify`.
  static bool _matchesTurkishInflectedForm(String subAscii, String spokenAscii) {
    if (!spokenAscii.startsWith(subAscii)) return false;
    final suffix = spokenAscii.substring(subAscii.length);
    const validSuffixes = {
      'i',
      'u',
      'yi',
      'yu',
      'ni',
      'nu',
      'a',
      'e',
      'ya',
      'ye',
      'dan',
      'den',
      'tan',
      'ten',
      'in',
      'un',
      'nin',
      'nun',
    };
    return validSuffixes.contains(suffix);
  }

  static String _prettifyBrandOrTitle(String input) {
    final tpl = findMatchingTemplate(input);
    if (tpl != null) {
      // Kullanıcı tam şablon adını veya bilinen kısaltmayı söylediyse şablon adını koru
      final inAscii = foldAscii(input);
      final tplAscii = foldAscii(tpl.name);
      if (inAscii == tplAscii || _brandAliases[tplAscii]?.contains(inAscii) == true) {
        return tpl.name;
      }
    }
    return input
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }

  static double? _extractPrice(String text) {
    // Önce para birimi ile yan yana duran sayıyı yakala (örn. "149,90 TL", "$20")
    final withCurrency = RegExp(
      r'(?:(₺|\$|€|£)\s*(\d+(?:[.,]\d+)?)|(\d+(?:[.,]\d+)?)\s*(?:(?:tl|try|türk\s+lirası|turk\s+lirasi|lira|dolar|usd|dollar|euro|avro|eur|sterlin|pound|gbp|frank|frang[ıi]|chf)(?![a-z0-9çğıöşüâîû])|₺|\$|€|£))',
    ).firstMatch(text);
    if (withCurrency != null) {
      final numStr = withCurrency.group(2) ?? withCurrency.group(3);
      return _parseDouble(numStr);
    }

    // "12 ay" veya "365" marka numarası ("Microsoft 365", "Google 1") ile karışmasın
    final cleanedBrands = text
        .replaceAll(RegExp(r'\bmicrosoft\s+365\b'), 'microsoft')
        .replaceAll(RegExp(r'\boffice\s+365\b'), 'office')
        .replaceAll(RegExp(r'\bgoogle\s+1\b'), 'google one')
        .replaceAll(_trRegExp(r'\b12\s+ayl[ıi]k\b'), 'yıllık');

    final anyNum = RegExp(r'\b(\d+(?:[.,]\d+)?)\b').firstMatch(cleanedBrands);
    if (anyNum != null) {
      return _parseDouble(anyNum.group(1));
    }
    return null;
  }

  static String? _extractCurrency(String text) {
    final ascii = foldAscii(text);
    if (text.contains('£') ||
        RegExp(r'\b(sterlin\w*|pound\w*|gbp|stg)\b').hasMatch(ascii)) {
      return 'GBP';
    }
    if (RegExp(r'\b(frank\w*|frang\w*|chf)\b').hasMatch(ascii)) {
      return 'CHF';
    }
    if (text.contains(r'$') ||
        RegExp(r'\b(dolar\w*|usd|dollar\w*)\b').hasMatch(ascii)) {
      return 'USD';
    }
    if (text.contains('€') ||
        RegExp(r'\b(euro\w*|avro\w*|eur)\b').hasMatch(ascii)) {
      return 'EUR';
    }
    if (text.contains('₺') ||
        RegExp(r'\b(tl|try|lira\w*|turk\s+lirasi)\b').hasMatch(ascii)) {
      return 'TRY';
    }
    return null;
  }

  static int? _extractSplitCount(String text) {
    final ascii = foldAscii(text);
    final match = RegExp(r'\b(\d+)\s*(?:kisilik|ortak|kisi)\b').firstMatch(ascii) ??
        RegExp(r'\bsplit\s*(\d+)\b').firstMatch(ascii);
    if (match == null) return null;
    final val = int.tryParse(match.group(1)!);
    return (val != null && val >= 2 && val <= 50) ? val : null;
  }

  static String? _extractBillingCycle(String text) {
    final ascii = foldAscii(text);
    if (RegExp(r'\b(yillik|senelik|yilda\s+bir|yearly|annual)\b')
        .hasMatch(ascii)) {
      return 'yearly';
    }
    if (RegExp(r'\b(6\s*aylik|alti\s*aylik|semiannual)\b').hasMatch(ascii)) {
      return 'semiannual';
    }
    if (RegExp(r'\b(3\s*aylik|uc\s*aylik|ceyrek\s*yillik|quarterly)\b')
        .hasMatch(ascii)) {
      return 'quarterly';
    }
    if (RegExp(r'\b(haftalik|haftada\s+bir|her\s+hafta|weekly)\b')
        .hasMatch(ascii)) {
      return 'weekly';
    }
    if (RegExp(r'\b(aylik|ayda\s+bir|her\s+ay|monthly)\b').hasMatch(ascii)) {
      return 'monthly';
    }
    return null;
  }

  static String? _extractCategory(String text) {
    final ascii = foldAscii(text);
    for (final custom in CategoryCatalog.custom) {
      final labelAscii = foldAscii(custom.label);
      if (labelAscii.isNotEmpty && ascii.contains(labelAscii)) {
        return custom.key;
      }
    }
    if (RegExp(r'\b(muzik|music)\b').hasMatch(ascii)) return 'music';
    if (RegExp(r'\b(video|dizi|film|streaming|sinema)\b').hasMatch(ascii)) {
      return 'video';
    }
    if (RegExp(r'\b(bulut|depolama|cloud)\b').hasMatch(ascii)) return 'cloud';
    if (RegExp(r'\b(oyun|game|gaming)\b').hasMatch(ascii)) return 'games';
    if (RegExp(r'\b(fitness|spor)\b').hasMatch(ascii)) return 'fitness';
    if (RegExp(r'\b(yazilim|uygulama|saas|software|yapay\s+zeka)\b')
        .hasMatch(ascii)) {
      return 'software';
    }
    return null;
  }

  static double? _parseDouble(Object? raw) {
    if (raw == null) return null;
    if (raw is num) return raw.toDouble();
    final s = raw.toString().trim().replaceAll(',', '.');
    return double.tryParse(s);
  }

  static int? _parseInt(Object? raw) {
    if (raw == null) return null;
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw.toString().trim());
  }

  static bool? _parseBool(Object? raw) {
    if (raw == null) return null;
    if (raw is bool) return raw;
    final s = foldAscii(raw.toString());
    if (s == 'true' || s == '1' || s == 'ac' || s == 'on') return true;
    if (s == 'false' || s == '0' || s == 'kapat' || s == 'off') return false;
    return null;
  }

  static String? _parseCurrencyToken(String raw) {
    if (raw.trim().isEmpty) return null;
    return _extractCurrency(raw) ??
        (CurrencyConverter.supportedCurrencies.contains(raw.toUpperCase())
            ? raw.toUpperCase()
            : null);
  }

  static String? _parseCycleToken(String raw) {
    if (raw.trim().isEmpty) return null;
    final a = foldAscii(raw);
    if (a == 'yearly' || a == 'yillik' || a == 'senelik') return 'yearly';
    if (a == 'semiannual' || a == '6 aylik' || a == 'alti aylik') {
      return 'semiannual';
    }
    if (a == 'quarterly' || a == '3 aylik' || a == 'uc aylik') {
      return 'quarterly';
    }
    if (a == 'weekly' || a == 'haftalik') return 'weekly';
    if (a == 'monthly' || a == 'aylik') return 'monthly';
    if (a == 'custom') return 'custom';
    return null;
  }

  static String? _parseCategoryToken(String raw) {
    if (raw.trim().isEmpty) return null;
    final found = CategoryCatalog.findByLabelOrKey(raw);
    if (found != null) return found.key;
    return _extractCategory(raw);
  }

  static String? _parseThemeToken(String raw) {
    final a = foldAscii(raw);
    if (a.contains('dark') || a.contains('karanlik') || a.contains('koyu')) {
      return 'dark';
    }
    if (a.contains('light') || a.contains('acik')) return 'light';
    if (a.contains('system') || a.contains('sistem')) return 'system';
    return null;
  }

  static AssistantTargetScreen _parseScreenToken(String raw) {
    final a = foldAscii(raw);
    if (a.contains('insight') ||
        a.contains('istatistik') ||
        a.contains('analiz') ||
        a.contains('zam')) {
      return AssistantTargetScreen.insights;
    }
    if (a.contains('calendar') || a.contains('takvim')) {
      return AssistantTargetScreen.calendar;
    }
    if (a.contains('setting') || a.contains('ayar')) {
      return AssistantTargetScreen.settings;
    }
    if (a.contains('add') || a.contains('ekle')) {
      return AssistantTargetScreen.addSubscription;
    }
    if (a.contains('assistant') ||
        a.contains('asistan') ||
        a.contains('siri') ||
        a.contains('voice')) {
      return AssistantTargetScreen.voiceAssistant;
    }
    if (a.contains('detail') || a.contains('detay')) {
      return AssistantTargetScreen.subscriptionDetail;
    }
    return AssistantTargetScreen.dashboard;
  }

  static int _levenshtein(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;

    var prev = List<int>.generate(b.length + 1, (i) => i);
    var curr = List<int>.filled(b.length + 1, 0);

    for (var i = 0; i < a.length; i++) {
      curr[0] = i + 1;
      for (var j = 0; j < b.length; j++) {
        final cost = a.codeUnitAt(i) == b.codeUnitAt(j) ? 0 : 1;
        final deletion = prev[j + 1] + 1;
        final insertion = curr[j] + 1;
        final substitution = prev[j] + cost;
        var minVal = deletion < insertion ? deletion : insertion;
        if (substitution < minVal) minVal = substitution;
        curr[j + 1] = minVal;
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return prev[b.length];
  }
}
