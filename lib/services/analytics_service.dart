import '../models/price_history.dart';
import '../models/subscription.dart';

/// Fiyat artışı (zam) özeti.
class PriceIncreaseAlert {
  final Subscription subscription;
  final double initialPrice;
  final double currentPrice;
  final double percentChange;
  final double extraYearlyCostDisplay;

  const PriceIncreaseAlert({
    required this.subscription,
    required this.initialPrice,
    required this.currentPrice,
    required this.percentChange,
    required this.extraYearlyCostDisplay,
  });
}

/// Gelecek bir ay için tahmini nakit akışı.
class MonthlyProjection {
  final int year;
  final int month;
  final double amount;
  final int renewalCount;

  const MonthlyProjection({
    required this.year,
    required this.month,
    required this.amount,
    required this.renewalCount,
  });
}

/// Kategori bazlı aylık bütçe durumu özeti.
class CategoryBudgetStatus {
  final String categoryKey;
  final double spentDisplay;
  final double limitDisplay;

  const CategoryBudgetStatus({
    required this.categoryKey,
    required this.spentDisplay,
    required this.limitDisplay,
  });

  double get ratio => limitDisplay <= 0 ? 0 : spentDisplay / limitDisplay;
  bool get isExceeded => limitDisplay > 0 && spentDisplay > limitDisplay;
}

/// Saf finansal analiz fonksiyonları (zam tespiti, kategori bütçeleri ve 12 aylık nakit projeksiyonu).
class AnalyticsService {
  static double _cyclesPerYear(Subscription s) {
    switch (s.billingCycle) {
      case 'weekly':
        return 52.0;
      case 'quarterly':
        return 4.0;
      case 'semiannual':
        return 2.0;
      case 'yearly':
        return 1.0;
      case 'custom':
        return 365.0 / s.effectiveCustomCycleDays;
      default:
        return 12.0;
    }
  }

  /// Aktif abonelikler içinde ilk kayda göre fiyatı artanları tespit eder
  /// ve yüzde artışa göre büyükten küçüğe sıralar.
  static List<PriceIncreaseAlert> computePriceIncreases({
    required List<Subscription> activeSubscriptions,
    required List<PriceHistory> allPriceHistory,
    required String displayCurrency,
  }) {
    final bySub = <int, List<PriceHistory>>{};
    for (final entry in allPriceHistory) {
      bySub.putIfAbsent(entry.subscriptionId, () => []).add(entry);
    }

    final alerts = <PriceIncreaseAlert>[];
    for (final s in activeSubscriptions) {
      final id = s.id;
      if (id == null) continue;
      final entries = bySub[id];
      if (entries == null || entries.length < 2) continue;

      final sorted = [...entries]
        ..sort((a, b) => a.changedAt.compareTo(b.changedAt));
      final first = sorted.first;
      final latest = sorted.last;

      final initialInCurrent = CurrencyConverter.convert(
        first.price,
        first.currency,
        s.currency,
      );
      if (initialInCurrent <= 0) continue;

      final currentPrice = CurrencyConverter.convert(
        latest.price,
        latest.currency,
        s.currency,
      );
      final diff = currentPrice - initialInCurrent;
      if (diff <= 0.009) continue;

      final percent = (diff / initialInCurrent) * 100;
      final personalDiff = diff / s.effectiveSplitCount;
      final yearlyDiffOriginal = personalDiff * _cyclesPerYear(s);
      final extraYearlyDisplay = CurrencyConverter.convert(
        yearlyDiffOriginal,
        s.currency,
        displayCurrency,
      );

      alerts.add(PriceIncreaseAlert(
        subscription: s,
        initialPrice: initialInCurrent,
        currentPrice: currentPrice,
        percentChange: percent,
        extraYearlyCostDisplay: extraYearlyDisplay,
      ));
    }

    alerts.sort((a, b) => b.percentChange.compareTo(a.percentChange));
    return alerts;
  }

  /// Tanımlı kategori bütçe limitlerini aktif harcamalarla karşılaştırır.
  static List<CategoryBudgetStatus> computeCategoryBudgets({
    required List<Subscription> activeSubscriptions,
    required Map<String, double> budgetsByCategory,
    required String displayCurrency,
  }) {
    if (budgetsByCategory.isEmpty) return const [];
    final spentByCat = <String, double>{};
    for (final s in activeSubscriptions) {
      if (s.isCancelled) continue;
      final monthly = CurrencyConverter.convert(
        s.monthlyEquivalent,
        s.currency,
        displayCurrency,
      );
      spentByCat[s.category] = (spentByCat[s.category] ?? 0) + monthly;
    }

    final statuses = <CategoryBudgetStatus>[];
    budgetsByCategory.forEach((key, limit) {
      if (limit <= 0 || !limit.isFinite) return;
      statuses.add(CategoryBudgetStatus(
        categoryKey: key,
        spentDisplay: spentByCat[key] ?? 0,
        limitDisplay: limit,
      ));
    });
    statuses.sort((a, b) => b.ratio.compareTo(a.ratio));
    return statuses;
  }

  /// Önümüzdeki [months] ay için (bu ay dahil) gerçek nakit çıkış
  /// projeksiyonunu hesaplar. Her döngü kendi gerçek yenileme aylarında
  /// kişisel pay tutarıyla yansır.
  static List<MonthlyProjection> computeMonthlyProjection({
    required List<Subscription> activeSubscriptions,
    required String displayCurrency,
    int months = 12,
    DateTime? now,
  }) {
    final reference = now ?? DateTime.now();
    final startMonth = DateTime(reference.year, reference.month);
    final result = <MonthlyProjection>[];

    for (var i = 0; i < months; i++) {
      final monthStart = DateTime(startMonth.year, startMonth.month + i);
      var total = 0.0;
      var count = 0;

      for (final s in activeSubscriptions) {
        if (s.isCancelled) continue;
        final occurrences =
            s.occurrencesInMonth(monthStart.year, monthStart.month);
        if (occurrences.isEmpty) continue;
        final singleOccurrenceDisplay = CurrencyConverter.convert(
          s.effectivePrice,
          s.currency,
          displayCurrency,
        );
        total += singleOccurrenceDisplay * occurrences.length;
        count += occurrences.length;
      }

      result.add(MonthlyProjection(
        year: monthStart.year,
        month: monthStart.month,
        amount: total,
        renewalCount: count,
      ));
    }

    return result;
  }
}
