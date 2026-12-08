import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_manager/models/subscription.dart';

void main() {
  group('Subscription.monthlyEquivalent', () {
    test('aylık abonelikte fiyat aynen aylık baza indirgenir', () {
      final s = _subscription(price: 100, billingCycle: 'monthly');
      expect(s.monthlyEquivalent, 100);
    });

    test('yıllık abonelik fiyatı 12\'ye bölünür', () {
      final s = _subscription(price: 1200, billingCycle: 'yearly');
      expect(s.monthlyEquivalent, 100);
    });

    test('yearlyEquivalent yıllık baza indirgenir', () {
      final s = _subscription(price: 50, billingCycle: 'monthly');
      expect(s.yearlyEquivalent, 600);
    });
  });

  group('Subscription.nextRenewalDate', () {
    test('aylık döngüde bugünden sonraki ilk aynı gün', () {
      final start = DateTime(2026, 1, 15);
      final s = _subscription(startDate: start, billingCycle: 'monthly');

      final now = DateTime.now();
      final todayOnly = DateTime(now.year, now.month, now.day);
      var expected = DateTime(now.year, now.month, 15);
      if (expected.isBefore(todayOnly)) {
        expected = DateTime(now.year, now.month + 1, 15);
      }
      expect(s.nextRenewalDate, expected);
    });

    test('yıllık döngüde bir sonraki yılın aynı günü', () {
      final start = DateTime(2025, 3, 10);
      final s = _subscription(startDate: start, billingCycle: 'yearly');
      final next = s.nextRenewalDate;
      expect(next.month, 3);
      expect(next.day, 10);
      expect(next.isBefore(DateTime.now()), isFalse);
    });

    test('ay sonu taşması olmadan 31 Ocak -> 28/29 Şubat sabitlenir', () {
      final s = _subscription(
        startDate: DateTime(2025, 1, 31),
        billingCycle: 'monthly',
      );
      expect(
        s.nextRenewalDateFrom(DateTime(2025, 2, 1)),
        DateTime(2025, 2, 28),
      );
      // Artık yılda 29 Şubat
      expect(
        s.nextRenewalDateFrom(DateTime(2028, 2, 1)),
        DateTime(2028, 2, 29),
      );
    });
  });

  group('Subscription.daysUntilRenewal', () {
    test('başlangıç bugünse kalan gün 0 olur', () {
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      final s = _subscription(startDate: start, billingCycle: 'monthly');
      expect(s.daysUntilRenewal, 0);
    });
  });

  group('Subscription durum ve deneme', () {
    test('varsayılan durum aktif', () {
      expect(_subscription().isCancelled, isFalse);
    });

    test('cancelled durumu isCancelled döndürür', () {
      final s = _subscription(status: Subscription.cancelled);
      expect(s.isCancelled, isTrue);
    });

    test('deneme bitiş tarihi gelecekteyse isOnTrial true', () {
      final now = DateTime.now();
      final end = DateTime(now.year, now.month, now.day + 1);
      final s = _subscription(trialEndDate: end);
      expect(s.isOnTrial, isTrue);
    });

    test('deneme bitiş tarihi geçmişse isOnTrial false', () {
      final now = DateTime.now();
      final end = DateTime(now.year, now.month, now.day - 1);
      final s = _subscription(trialEndDate: end);
      expect(s.isOnTrial, isFalse);
    });

    test('daysUntilTrialEnd bitişe kalan günü verir', () {
      final now = DateTime.now();
      final end = DateTime(now.year, now.month, now.day + 3);
      final s = _subscription(trialEndDate: end);
      expect(s.daysUntilTrialEnd, 3);
    });
  });

  group('Subscription.toMap / fromMap', () {
    test('alanlar yuvarlak yolculukta korunur', () {
      final original = Subscription(
        id: 7,
        name: 'Netflix',
        price: 199.9,
        currency: 'TRY',
        billingCycle: 'monthly',
        startDate: DateTime(2025, 1, 15),
        status: Subscription.cancelled,
        category: 'video',
        trialEndDate: DateTime(2025, 2, 15),
        reminderDays: 7,
      );
      final restored = Subscription.fromMap(original.toMap());
      expect(restored.id, 7);
      expect(restored.name, 'Netflix');
      expect(restored.price, 199.9);
      expect(restored.currency, 'TRY');
      expect(restored.billingCycle, 'monthly');
      expect(restored.status, Subscription.cancelled);
      expect(restored.category, 'video');
      expect(restored.trialEndDate, DateTime(2025, 2, 15));
      expect(restored.reminderDays, 7);
    });

    test('eksik alanlar varsayılanlara döner', () {
      final restored = Subscription.fromMap({
        'id': 1,
        'name': 'Spotify',
        'price': 59.99,
        'currency': 'TRY',
        'billing_cycle': 'monthly',
        'start_date': DateTime(2026, 1, 1).toIso8601String(),
      });
      expect(restored.status, Subscription.active);
      expect(restored.category, 'other');
      expect(restored.reminderDays, Subscription.defaultReminderDays);
      expect(restored.trialEndDate, isNull);
      expect(restored.splitCount, 1);
      expect(restored.customCycleDays, isNull);
      expect(restored.paymentMethod, isNull);
      expect(restored.notes, isNull);
      expect(restored.cancelUrl, isNull);
      expect(restored.reviewIntervalDays, isNull);
      expect(restored.lastReviewedAt, isNull);
    });

    test('esnek döngüler, ortak paylaşım ve yeni meta alanlar korunur', () {
      final sub = Subscription(
        id: 11,
        name: 'Netflix Aile',
        price: 400,
        currency: 'TRY',
        billingCycle: 'custom',
        customCycleDays: 15,
        splitCount: 4,
        paymentMethod: 'Enpara •••• 1234',
        notes: 'Aile hesabı',
        cancelUrl: 'https://netflix.com/cancel',
        reviewIntervalDays: 60,
        lastReviewedAt: DateTime(2026, 2, 1),
        startDate: DateTime(2026, 1, 1),
      );
      final restored = Subscription.fromMap(sub.toMap());
      expect(restored.billingCycle, 'custom');
      expect(restored.customCycleDays, 15);
      expect(restored.splitCount, 4);
      expect(restored.effectivePrice, closeTo(100, 0.001));
      expect(restored.isShared, isTrue);
      expect(restored.paymentMethod, 'Enpara •••• 1234');
      expect(restored.notes, 'Aile hesabı');
      expect(restored.cancelUrl, 'https://netflix.com/cancel');
      expect(restored.reviewIntervalDays, 60);
      expect(restored.lastReviewedAt, DateTime(2026, 2, 1));
    });
  });

  group('Esnek fatura döngüleri ve ortak paylaşım', () {
    test('haftalık, 3 aylık, 6 aylık ve özel gün döngüsü nextRenewalDateFrom', () {
      final weekly = Subscription(
        name: 'Haftalık',
        price: 70,
        currency: 'TRY',
        billingCycle: 'weekly',
        startDate: DateTime(2026, 1, 1),
      );
      expect(
        weekly.nextRenewalDateFrom(DateTime(2026, 1, 10)),
        DateTime(2026, 1, 15),
      );

      final quarterly = Subscription(
        name: '3 Aylık',
        price: 300,
        currency: 'TRY',
        billingCycle: 'quarterly',
        startDate: DateTime(2026, 1, 31),
      );
      expect(
        quarterly.nextRenewalDateFrom(DateTime(2026, 2, 1)),
        DateTime(2026, 4, 30),
      );

      final semiannual = Subscription(
        name: '6 Aylık',
        price: 600,
        currency: 'TRY',
        billingCycle: 'semiannual',
        startDate: DateTime(2026, 1, 15),
      );
      expect(
        semiannual.nextRenewalDateFrom(DateTime(2026, 3, 1)),
        DateTime(2026, 7, 15),
      );

      final custom = Subscription(
        name: '10 Günde Bir',
        price: 100,
        currency: 'TRY',
        billingCycle: 'custom',
        customCycleDays: 10,
        startDate: DateTime(2026, 1, 1),
      );
      expect(
        custom.nextRenewalDateFrom(DateTime(2026, 1, 15)),
        DateTime(2026, 1, 21),
      );
    });

    test('occurrencesInMonth ay içindeki tüm yenilemeleri döndürür', () {
      final weekly = Subscription(
        name: 'Haftalık',
        price: 50,
        currency: 'TRY',
        billingCycle: 'weekly',
        startDate: DateTime(2026, 3, 1),
      );
      final marchDates = weekly.occurrencesInMonth(2026, 3);
      expect(marchDates, [
        DateTime(2026, 3, 1),
        DateTime(2026, 3, 8),
        DateTime(2026, 3, 15),
        DateTime(2026, 3, 22),
        DateTime(2026, 3, 29),
      ]);
    });

    test('ortak paylaşım (splitCount) ve aylık eşdeğer hesapları doğru bölünür', () {
      final sharedMonthly = Subscription(
        name: 'YouTube Aile',
        price: 400,
        currency: 'TRY',
        billingCycle: 'monthly',
        splitCount: 4,
        startDate: DateTime(2026, 1, 1),
      );
      expect(sharedMonthly.effectivePrice, closeTo(100, 0.001));
      expect(sharedMonthly.monthlyEquivalent, closeTo(100, 0.001));

      final quarterly = Subscription(
        name: 'Quarterly',
        price: 300,
        currency: 'TRY',
        billingCycle: 'quarterly',
        startDate: DateTime(2026, 1, 1),
      );
      expect(quarterly.monthlyEquivalent, closeTo(100, 0.001));

      final weekly = Subscription(
        name: 'Weekly',
        price: 120,
        currency: 'TRY',
        billingCycle: 'weekly',
        startDate: DateTime(2026, 1, 1),
      );
      expect(weekly.monthlyEquivalent, closeTo(520, 0.001));
    });

    test('needsUsageReviewFrom inceleme aralığını kontrol eder', () {
      final sub = Subscription(
        name: 'Gym',
        price: 500,
        currency: 'TRY',
        billingCycle: 'monthly',
        reviewIntervalDays: 30,
        startDate: DateTime(2026, 1, 1),
      );
      expect(sub.needsUsageReviewFrom(DateTime(2026, 1, 20)), isFalse);
      expect(sub.needsUsageReviewFrom(DateTime(2026, 2, 1)), isTrue);
      final reviewed = sub.copyWith(lastReviewedAt: DateTime(2026, 2, 1));
      expect(reviewed.needsUsageReviewFrom(DateTime(2026, 2, 15)), isFalse);
    });
  });
}

Subscription _subscription({
  double price = 100,
  String billingCycle = 'monthly',
  DateTime? startDate,
  DateTime? trialEndDate,
  String status = Subscription.active,
}) {
  return Subscription(
    name: 'Test Aboneliği',
    price: price,
    currency: 'TRY',
    billingCycle: billingCycle,
    startDate: startDate ?? DateTime(2026, 1, 1),
    trialEndDate: trialEndDate,
    status: status,
  );
}
