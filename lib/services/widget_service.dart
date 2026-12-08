import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/subscription.dart';

/// Ana ekran widget'ı (Android App Widget) için köprü.
///
/// Aylık toplam özeti ve yaklaşan 5 yenilemeyi biçimlendirip widget'ın
/// SharedPreferences'ine yazar ve widget'ı günceller.
class WidgetService {
  /// Android'deki AppWidgetProvider sınıf adı.
  static const String _androidName = 'SubscriptionWidgetProvider';

  /// Widget'a dokunulunca uygulamayı açan adres (varsayılan ana ekran).
  static const String launchUri = 'subscriptionmanager://dashboard';

  /// Ana ekran widget'ını aylık özet + yaklaşan yenilemelerle günceller.
  /// Widget kurulmamışsa veya platform desteklemiyorsa sessizce atlar.
  static Future<void> updateUpcoming() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final displayCurrency = prefs.getString('display_currency') ?? 'TRY';
      final displaySymbol = CurrencyConverter.symbols[displayCurrency] ?? '';
      final active = await AppDatabase.instance.getActiveSubscriptions();
      final monthlyTotal = await AppDatabase.instance.getMonthlyTotal(
        displayCurrency: displayCurrency,
      );
      final summaryText =
          '${active.length} aktif • Aylık $displaySymbol${monthlyTotal.toStringAsFixed(0)} $displayCurrency';

      final upcoming = await AppDatabase.instance.getUpcomingRenewals(30);
      final buffer = StringBuffer();
      if (upcoming.isEmpty) {
        buffer.write('Sonraki 30 günde yenileme yok.');
      } else {
        for (final s in upcoming.take(5)) {
          final symbol = CurrencyConverter.symbols[s.currency] ?? '';
          final when = s.daysUntilRenewal == 0
              ? 'Bugün'
              : s.daysUntilRenewal == 1
                  ? 'Yarın'
                  : '${s.daysUntilRenewal} gün';
          final share = s.isShared ? ' (1/${s.effectiveSplitCount})' : '';
          buffer.writeln(
            '• ${s.name}: $when ($symbol${s.effectivePrice.toStringAsFixed(0)}$share)',
          );
        }
        if (upcoming.length > 5) {
          buffer.write('+${upcoming.length - 5} abonelik daha');
        }
      }

      await HomeWidget.saveWidgetData<String>('widget_summary', summaryText);
      await HomeWidget.saveWidgetData<String>(
        'widget_text',
        buffer.toString().trimRight(),
      );
      await HomeWidget.updateWidget(
        name: _androidName,
        androidName: _androidName,
        iOSName: _androidName,
      );
    } catch (_) {
      // Widget güncellenemezse uygulama akışı bozulmasın.
    }
  }
}
