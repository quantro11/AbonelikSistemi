import 'package:shared_preferences/shared_preferences.dart';

/// Abonelik modeli: her bir düzenli aboneliği temsil eder.
///
/// İlk ödeme tarihi (`startDate`), fatura döngüsü (haftalık, aylık, 3 aylık,
/// 6 aylık, yıllık veya özel gün aralığı), ortak paylaşım sayısı ve isteğe
/// bağlı kart/not/iptal/inceleme meta verileri saklanır; bir sonraki yenileme
/// tarihi ve aylık eşdeğer kişisel pay buradan türetilir.
class Subscription {
  /// Durum değerleri: 'active' (devam eden) veya 'cancelled' (iptal edilmiş).
  static const String active = 'active';
  static const String cancelled = 'cancelled';

  static const List<String> supportedCycles = [
    'weekly',
    'monthly',
    'quarterly',
    'semiannual',
    'yearly',
    'custom',
  ];

  /// Varsayılan hatırlatma günü: yenilemeden kaç gün önce uyarılmalı.
  static const int defaultReminderDays = 3;

  final int? id;
  final String name;
  final double price;
  final String currency; // TRY | USD | EUR | GBP | CHF
  final String billingCycle; // weekly | monthly | quarterly | semiannual | yearly | custom
  final DateTime startDate; // ilk ödeme tarihi
  final DateTime? lastNotifiedDate; // son bildirim gönderilen gün
  final String status; // active | cancelled
  final String category; // kategori anahtarı (bkz. CategoryCatalog)
  final DateTime? trialEndDate; // deneme süresinin bittiği gün (varsa)
  final int reminderDays; // yenilemeden kaç gün önce uyarı (1/3/7)
  final int? customCycleDays; // 'custom' döngüde gün aralığı
  final int splitCount; // ortak/aile paylaşımı kişi sayısı (>= 1)
  final String? paymentMethod; // kart / ödeme yöntemi etiketi
  final String? notes; // serbest not
  final String? cancelUrl; // hızlı iptal / yönetim adresi
  final int? reviewIntervalDays; // kullanım kontrolü aralığı (gün)
  final DateTime? lastReviewedAt; // son kullanım onayı tarihi

  const Subscription({
    this.id,
    required this.name,
    required this.price,
    required this.currency,
    required this.billingCycle,
    required this.startDate,
    this.lastNotifiedDate,
    this.status = active,
    this.category = 'other',
    this.trialEndDate,
    this.reminderDays = defaultReminderDays,
    this.customCycleDays,
    this.splitCount = 1,
    this.paymentMethod,
    this.notes,
    this.cancelUrl,
    this.reviewIntervalDays,
    this.lastReviewedAt,
  });

  bool get isCancelled => status == cancelled;

  static String normalizeCycle(String? raw) {
    final normalized = (raw ?? 'monthly').trim().toLowerCase();
    return supportedCycles.contains(normalized) ? normalized : 'monthly';
  }

  static String cycleLabelFor(String cycle, [int? customCycleDays]) {
    switch (cycle) {
      case 'weekly':
        return 'Haftalık';
      case 'quarterly':
        return '3 Aylık';
      case 'semiannual':
        return '6 Aylık';
      case 'yearly':
        return 'Yıllık';
      case 'custom':
        final days =
            (customCycleDays != null && customCycleDays > 0) ? customCycleDays : 30;
        return 'Her $days günde';
      default:
        return 'Aylık';
    }
  }

  String get cycleLabel => cycleLabelFor(billingCycle, customCycleDays);

  int get effectiveSplitCount => splitCount < 1 ? 1 : splitCount;

  bool get isShared => effectiveSplitCount > 1;

  /// Ortak aboneliklerde kullanıcının kendi payına düşen fatura tutarı.
  double get effectivePrice => price / effectiveSplitCount;

  int get effectiveCustomCycleDays =>
      (customCycleDays != null && customCycleDays! > 0) ? customCycleDays! : 30;

  bool get isDayBasedCycle =>
      billingCycle == 'weekly' || billingCycle == 'custom';

  int get _cycleDays => billingCycle == 'weekly' ? 7 : effectiveCustomCycleDays;

  int get _monthStep {
    switch (billingCycle) {
      case 'quarterly':
        return 3;
      case 'semiannual':
        return 6;
      case 'yearly':
        return 12;
      default:
        return 1;
    }
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static int _calendarDayDiff(DateTime from, DateTime to) {
    final fromUtc = DateTime.utc(from.year, from.month, from.day);
    final toUtc = DateTime.utc(to.year, to.month, to.day);
    return toUtc.difference(fromUtc).inDays;
  }

  /// Hedef ayın gün sayısını aşan günleri (örn. 31 Ocak -> 28/29 Şubat)
  /// taşma yapmadan ayın son gününe sabitler.
  static DateTime clampedDate(int year, int month, int day) {
    final firstOfTarget = DateTime(year, month, 1);
    final lastDayOfMonth =
        DateTime(firstOfTarget.year, firstOfTarget.month + 1, 0).day;
    final clampedDay = day > lastDayOfMonth ? lastDayOfMonth : day;
    return DateTime(firstOfTarget.year, firstOfTarget.month, clampedDay);
  }

  /// Bugün ya da bugünden sonra gerçekleşecek bir sonraki yenileme tarihi.
  DateTime get nextRenewalDate => nextRenewalDateFrom(DateTime.now());

  /// [reference] tarihine göre bir sonraki yenileme tarihi (test edilebilir).
  DateTime nextRenewalDateFrom(DateTime reference) {
    final today = _dateOnly(reference);
    final start = _dateOnly(startDate);

    if (isDayBasedCycle) {
      final step = _cycleDays;
      final diffDays = _calendarDayDiff(start, today);
      if (diffDays <= 0) return start;
      final periods = (diffDays + step - 1) ~/ step;
      return DateTime(start.year, start.month, start.day + periods * step);
    }

    final monthStep = _monthStep;
    final monthsDiff = (today.year - start.year) * 12 + (today.month - start.month);
    var periods = monthsDiff <= 0 ? 0 : (monthsDiff ~/ monthStep);
    var next = clampedDate(
      start.year,
      start.month + periods * monthStep,
      start.day,
    );
    while (next.isBefore(today)) {
      periods++;
      next = clampedDate(
        start.year,
        start.month + periods * monthStep,
        start.day,
      );
    }
    return next;
  }

  /// Verilen [year]/[month] içindeki yenileme tarihlerini döndürür.
  /// [minDate] verilirse bu tarihten önceki günler hariç tutulur.
  List<DateTime> occurrencesInMonth(
    int year,
    int month, {
    DateTime? minDate,
  }) {
    final firstOfMonth = DateTime(year, month, 1);
    final lastDay = DateTime(year, month + 1, 0);
    final minOnly = minDate == null ? null : _dateOnly(minDate);
    final floor = (minOnly != null && minOnly.isAfter(firstOfMonth))
        ? minOnly
        : firstOfMonth;
    if (floor.isAfter(lastDay)) return const [];

    if (isDayBasedCycle) {
      final step = _cycleDays;
      final dates = <DateTime>[];
      var current = nextRenewalDateFrom(floor);
      while (!current.isAfter(lastDay)) {
        dates.add(current);
        current = DateTime(current.year, current.month, current.day + step);
      }
      return dates;
    }

    final candidate = nextRenewalDateFrom(firstOfMonth);
    if (!candidate.isBefore(floor) && !candidate.isAfter(lastDay)) {
      return [candidate];
    }
    return const [];
  }

  /// Yenilemeye kalan gün sayısı (0 = bugün).
  int get daysUntilRenewal =>
      _calendarDayDiff(DateTime.now(), nextRenewalDate);

  /// Aylık baza indirgenmiş kişisel maliyet.
  double get monthlyEquivalent {
    final share = effectivePrice;
    switch (billingCycle) {
      case 'weekly':
        return share * (52.0 / 12.0);
      case 'quarterly':
        return share / 3.0;
      case 'semiannual':
        return share / 6.0;
      case 'yearly':
        return share / 12.0;
      case 'custom':
        return share * (365.0 / 12.0 / effectiveCustomCycleDays);
      default:
        return share;
    }
  }

  /// Yıllık baza indirgenmiş kişisel maliyet.
  double get yearlyEquivalent => monthlyEquivalent * 12.0;

  /// Aktif bir deneme süresi var mı? (trialEndDate bugün veya ileride)
  bool get isOnTrial {
    final end = trialEndDate;
    if (end == null) return false;
    return !_dateOnly(end).isBefore(_dateOnly(DateTime.now()));
  }

  /// Deneme süresinin bitmesine kalan gün sayısı (negatifse çoktan bitmiş).
  int get daysUntilTrialEnd {
    final end = trialEndDate;
    if (end == null) return 0;
    return _dateOnly(end).difference(_dateOnly(DateTime.now())).inDays;
  }

  /// Kullanım/iptal kontrol zamanının gelip gelmediğini döndürür.
  bool needsUsageReviewFrom(DateTime reference) {
    final interval = reviewIntervalDays;
    if (isCancelled || interval == null || interval <= 0) return false;
    final anchor = lastReviewedAt ?? startDate;
    return _calendarDayDiff(anchor, reference) >= interval;
  }

  bool get needsUsageReview => needsUsageReviewFrom(DateTime.now());

  Subscription copyWith({
    int? id,
    String? name,
    double? price,
    String? currency,
    String? billingCycle,
    DateTime? startDate,
    DateTime? lastNotifiedDate,
    bool clearLastNotifiedDate = false,
    String? status,
    String? category,
    DateTime? trialEndDate,
    bool clearTrialEndDate = false,
    int? reminderDays,
    int? customCycleDays,
    bool clearCustomCycleDays = false,
    int? splitCount,
    String? paymentMethod,
    bool clearPaymentMethod = false,
    String? notes,
    bool clearNotes = false,
    String? cancelUrl,
    bool clearCancelUrl = false,
    int? reviewIntervalDays,
    bool clearReviewIntervalDays = false,
    DateTime? lastReviewedAt,
    bool clearLastReviewedAt = false,
  }) {
    return Subscription(
      id: id ?? this.id,
      name: name ?? this.name,
      price: price ?? this.price,
      currency: currency ?? this.currency,
      billingCycle: billingCycle ?? this.billingCycle,
      startDate: startDate ?? this.startDate,
      lastNotifiedDate: clearLastNotifiedDate
          ? null
          : (lastNotifiedDate ?? this.lastNotifiedDate),
      status: status ?? this.status,
      category: category ?? this.category,
      trialEndDate:
          clearTrialEndDate ? null : (trialEndDate ?? this.trialEndDate),
      reminderDays: reminderDays ?? this.reminderDays,
      customCycleDays: clearCustomCycleDays
          ? null
          : (customCycleDays ?? this.customCycleDays),
      splitCount: splitCount ?? this.splitCount,
      paymentMethod:
          clearPaymentMethod ? null : (paymentMethod ?? this.paymentMethod),
      notes: clearNotes ? null : (notes ?? this.notes),
      cancelUrl: clearCancelUrl ? null : (cancelUrl ?? this.cancelUrl),
      reviewIntervalDays: clearReviewIntervalDays
          ? null
          : (reviewIntervalDays ?? this.reviewIntervalDays),
      lastReviewedAt:
          clearLastReviewedAt ? null : (lastReviewedAt ?? this.lastReviewedAt),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'price': price,
        'currency': currency,
        'billing_cycle': billingCycle,
        'start_date': startDate.toIso8601String(),
        'last_notified_date': lastNotifiedDate?.toIso8601String(),
        'status': status,
        'category': category,
        'trial_end_date': trialEndDate?.toIso8601String(),
        'reminder_days': reminderDays,
        'custom_cycle_days': customCycleDays,
        'split_count': effectiveSplitCount,
        'payment_method': _nullIfBlank(paymentMethod),
        'notes': _nullIfBlank(notes),
        'cancel_url': _nullIfBlank(cancelUrl),
        'review_interval_days': reviewIntervalDays,
        'last_reviewed_at': lastReviewedAt?.toIso8601String(),
      };

  static String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  factory Subscription.fromMap(Map<String, dynamic> map) {
    final rawSplit = (map['split_count'] as num?)?.toInt() ?? 1;
    final rawCycleDays = (map['custom_cycle_days'] as num?)?.toInt();
    final rawReviewDays = (map['review_interval_days'] as num?)?.toInt();
    return Subscription(
      id: (map['id'] as num?)?.toInt(),
      name: map['name'] as String,
      price: (map['price'] as num).toDouble(),
      currency: map['currency'] as String,
      billingCycle: normalizeCycle(map['billing_cycle'] as String?),
      startDate: DateTime.parse(map['start_date'] as String),
      lastNotifiedDate: map['last_notified_date'] == null
          ? null
          : DateTime.tryParse(map['last_notified_date'] as String),
      status: (map['status'] as String?) ?? active,
      category: (map['category'] as String?) ?? 'other',
      trialEndDate: map['trial_end_date'] == null
          ? null
          : DateTime.tryParse(map['trial_end_date'] as String),
      reminderDays:
          (map['reminder_days'] as num?)?.toInt() ?? defaultReminderDays,
      customCycleDays:
          (rawCycleDays != null && rawCycleDays > 0) ? rawCycleDays : null,
      splitCount: rawSplit < 1 ? 1 : rawSplit,
      paymentMethod: _nullIfBlank(map['payment_method'] as String?),
      notes: _nullIfBlank(map['notes'] as String?),
      cancelUrl: _nullIfBlank(map['cancel_url'] as String?),
      reviewIntervalDays:
          (rawReviewDays != null && rawReviewDays > 0) ? rawReviewDays : null,
      lastReviewedAt: map['last_reviewed_at'] == null
          ? null
          : DateTime.tryParse(map['last_reviewed_at'] as String),
    );
  }
}

/// Uygulama tamamen çevrimdışı çalıştığı için döviz çevrimi dahili bir
/// tabloyla yapılır. Kullanıcı Ayarlar > Döviz Kurları bölümünden
/// (1 USD = ? TRY / EUR / GBP / CHF) oranları elle güncelleyebilir; burada saklanır.
class CurrencyConverter {
  static const List<String> supportedCurrencies = [
    'TRY',
    'USD',
    'EUR',
    'GBP',
    'CHF',
  ];

  static const Map<String, String> symbols = {
    'TRY': '₺',
    'USD': r'$',
    'EUR': '€',
    'GBP': '£',
    'CHF': 'CHF',
  };

  /// Varsayılan oranlar: 1 birim döviz = kaç USD.
  /// TRY 0.029 -> 1 USD ≈ 34.48 TRY; EUR 1.09 -> 1 EUR = 1.09 USD.
  /// GBP 1.27 -> 1 GBP = 1.27 USD; CHF 1.13 -> 1 CHF = 1.13 USD.
  static const Map<String, double> _defaultToUsd = {
    'TRY': 0.029,
    'USD': 1.0,
    'EUR': 1.09,
    'GBP': 1.27,
    'CHF': 1.13,
  };

  static const String _prefUsdToTry = 'fx_usd_try';
  static const String _prefUsdToEur = 'fx_usd_eur';
  static const String _prefUsdToGbp = 'fx_usd_gbp';
  static const String _prefUsdToChf = 'fx_usd_chf';

  static Map<String, double> _toUsd = Map.of(_defaultToUsd);

  /// SharedPreferences'tan kaydedilmiş kullanıcı kurunu okur.
  /// Kayıt yoksa varsayılan oranlar kullanılır.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final usdToTry = _safeDouble(prefs, _prefUsdToTry);
    final usdToEur = _safeDouble(prefs, _prefUsdToEur);
    final usdToGbp = _safeDouble(prefs, _prefUsdToGbp);
    final usdToChf = _safeDouble(prefs, _prefUsdToChf);
    _toUsd = Map.of(_defaultToUsd);
    if (usdToTry != null && usdToTry > 0) _toUsd['TRY'] = 1 / usdToTry;
    if (usdToEur != null && usdToEur > 0) _toUsd['EUR'] = 1 / usdToEur;
    if (usdToGbp != null && usdToGbp > 0) _toUsd['GBP'] = 1 / usdToGbp;
    if (usdToChf != null && usdToChf > 0) _toUsd['CHF'] = 1 / usdToChf;
  }

  /// Bozuk/uyumsuz bir değer saklanmışsa çevrimi çökertmeden yoksay.
  static double? _safeDouble(SharedPreferences prefs, String key) {
    try {
      final value = prefs.getDouble(key);
      return (value == null || !value.isFinite) ? null : value;
    } catch (_) {
      return null;
    }
  }

  /// Kullanıcının girdiği kurları kaydeder:
  /// [usdToTry] -> 1 USD kaç TRY; [usdToEur] -> 1 USD kaç EUR;
  /// opsiyonel [usdToGbp] ve [usdToChf] de saklanır.
  static Future<void> saveRates({
    required double usdToTry,
    required double usdToEur,
    double? usdToGbp,
    double? usdToChf,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_prefUsdToTry, usdToTry);
    await prefs.setDouble(_prefUsdToEur, usdToEur);
    if (usdToGbp != null && usdToGbp > 0) {
      await prefs.setDouble(_prefUsdToGbp, usdToGbp);
    }
    if (usdToChf != null && usdToChf > 0) {
      await prefs.setDouble(_prefUsdToChf, usdToChf);
    }
    await load();
  }

  /// Tek bir para biriminin 1 USD karşılığını günceller (`TRY`, `EUR`, `GBP`, `CHF`).
  static Future<void> saveRate(String currency, double usdToCurrency) async {
    if (usdToCurrency <= 0 || !usdToCurrency.isFinite) return;
    final prefs = await SharedPreferences.getInstance();
    switch (currency.toUpperCase()) {
      case 'TRY':
        await prefs.setDouble(_prefUsdToTry, usdToCurrency);
        break;
      case 'EUR':
        await prefs.setDouble(_prefUsdToEur, usdToCurrency);
        break;
      case 'GBP':
        await prefs.setDouble(_prefUsdToGbp, usdToCurrency);
        break;
      case 'CHF':
        await prefs.setDouble(_prefUsdToChf, usdToCurrency);
        break;
      default:
        return;
    }
    await load();
  }

  static double rateFromUsd(String currency) {
    final toUsd = _toUsd[currency.toUpperCase()];
    if (toUsd == null || toUsd <= 0) return 1.0;
    return 1 / toUsd;
  }

  static double get usdToTryRate => 1 / _toUsd['TRY']!;
  static double get usdToEurRate => 1 / _toUsd['EUR']!;
  static double get usdToGbpRate => 1 / _toUsd['GBP']!;
  static double get usdToChfRate => 1 / _toUsd['CHF']!;

  static double convert(double amount, String from, String to) {
    if (from == to) return amount;
    final usd = amount * (_toUsd[from] ?? 1.0);
    return usd / (_toUsd[to] ?? 1.0);
  }
}
