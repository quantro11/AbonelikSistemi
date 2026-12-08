import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/categories.dart';
import '../models/subscription.dart';
import '../services/analytics_service.dart';
import '../services/category_budget_service.dart';
import '../services/notification_service.dart';
import '../services/voice_assistant_service.dart';
import '../services/widget_service.dart';
import '../widgets/empty_state.dart';
import 'add_subscription_screen.dart';
import 'bank_import_screen.dart';
import 'calendar_screen.dart';
import 'insights_screen.dart';
import 'settings_screen.dart';
import 'subscription_detail_screen.dart';
import 'voice_assistant_screen.dart';

/// Ana ekran: aylık toplam gider + yaklaşan ödemeler + kategori filtreleri.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

enum _SortOrder { renewal, priceDesc, nameAsc }

class _DashboardScreenState extends State<DashboardScreen> {
  final NumberFormat _amountFormat =
      NumberFormat.currency(symbol: '', decimalDigits: 2);
  final TextEditingController _searchController = TextEditingController();

  List<Subscription> _subscriptions = const [];
  Map<String, double> _totalsByCurrency = const {};
  double _monthlyTotal = 0;
  String _displayCurrency = 'TRY';
  String? _categoryFilter;
  String? _paymentMethodFilter;
  String _searchQuery = '';
  _SortOrder _sortOrder = _SortOrder.renewal;
  double _monthlyBudget = 0;
  bool _notificationsDisabled = false;
  bool _loading = true;
  int? _selectedId;
  List<String> _availablePaymentMethods = const [];
  List<CategoryBudgetStatus> _exceededCategoryBudgets = const [];
  List<Subscription> _dueTodayPayments = const [];
  List<Subscription> _reviewDueSubs = const [];
  StreamSubscription<AssistantExecutionResult>? _assistantSub;

  @override
  void initState() {
    super.initState();
    _loadData();
    _assistantSub = VoiceAssistantService.instance.results.listen((res) {
      _loadData();
      if (!mounted || res.source == 'in_app') return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(res.spokenResponse)),
      );
    });
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _maybeShowWelcome());
  }

  @override
  void dispose() {
    _assistantSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  /// İlk açılışta bir kez gösterilen kısa tanıtım penceresi.
  Future<void> _maybeShowWelcome() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('welcome_seen') ?? false) return;
    await prefs.setBool('welcome_seen', true);
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.subscriptions_outlined, size: 40),
        title: const Text('Abonelik Yöneticisine Hoş Geldiniz'),
        content: const Text(
          'Tüm aboneliklerinizi tek yerden takip edin:\n'
          '• Tek dokunuşla popüler servis şablonları\n'
          '• Yenileme ve deneme süresi hatırlatmaları\n'
          '• Aylık bütçe ilerlemesi ve aşım uyarısı\n'
          '• Fiyat geçmişi, zam analizi ve 12 aylık projeksiyon\n'
          '• 4 haneli yerel PIN uygulama kilidi\n'
          '• Yenileme takvimi ve ana ekran widget\'ı\n'
          '• JSON yedekleme, CSV ve takvim aktarımı\n\n'
          'Uygulama tamamen çevrimdışı çalışır; verileriniz '
          'cihazınızda kalır.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Başlayalım'),
          ),
        ],
      ),
    );
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final currency = prefs.getString('display_currency') ?? 'TRY';

    final subscriptions = await AppDatabase.instance.getSubscriptions()
      ..sort((a, b) {
        if (a.isCancelled != b.isCancelled) return a.isCancelled ? 1 : -1;
        return a.nextRenewalDate.compareTo(b.nextRenewalDate);
      });
    final totals =
        await AppDatabase.instance.getMonthlyTotalByCurrency();
    final total =
        await AppDatabase.instance.getMonthlyTotal(displayCurrency: currency);
    final payments = await AppDatabase.instance.getAllPayments();
    final budgets = await CategoryBudgetService.loadAll();
    final activeSubs = subscriptions.where((s) => !s.isCancelled).toList();
    final exceededCatBudgets = AnalyticsService.computeCategoryBudgets(
      activeSubscriptions: activeSubs,
      budgetsByCategory: budgets,
      displayCurrency: currency,
    ).where((b) => b.isExceeded).toList();

    final now = DateTime.now();
    bool sameDay(DateTime a, DateTime b) =>
        a.year == b.year && a.month == b.month && a.day == b.day;
    final paidTodaySubIds = {
      for (final p in payments)
        if (sameDay(p.paidAt, now)) p.subscriptionId,
    };
    final dueToday = activeSubs
        .where(
          (s) =>
              s.id != null &&
              s.daysUntilRenewal == 0 &&
              !paidTodaySubIds.contains(s.id),
        )
        .toList();
    final reviewDue = activeSubs.where((s) => s.needsUsageReview).toList();
    final paymentMethods = subscriptions
        .map((s) => s.paymentMethod?.trim() ?? '')
        .where((m) => m.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final notificationsEnabled = prefs.getBool('notifications_enabled') ?? true;
    var notificationsDisabled = false;
    if (notificationsEnabled) {
      try {
        notificationsDisabled =
            !(await NotificationService.notificationsPermissionGranted());
      } catch (_) {
        // İzin durumu sorgulanamazsa banner gösterilmez.
      }
    }

    if (!mounted) return;
    setState(() {
      _displayCurrency = currency;
      _subscriptions = subscriptions;
      _totalsByCurrency = totals;
      _monthlyTotal = total;
      _monthlyBudget = prefs.getDouble('monthly_budget') ?? 0;
      _exceededCategoryBudgets = exceededCatBudgets;
      _dueTodayPayments = dueToday;
      _reviewDueSubs = reviewDue;
      _availablePaymentMethods = paymentMethods;
      if (_paymentMethodFilter != null &&
          !paymentMethods.contains(_paymentMethodFilter)) {
        _paymentMethodFilter = null;
      }
      if (_selectedId != null &&
          !subscriptions.any((s) => s.id == _selectedId)) {
        _selectedId = null;
      }
      _selectedId ??= subscriptions.isEmpty ? null : subscriptions.first.id;
      _notificationsDisabled = notificationsDisabled;
      _loading = false;
    });

    // Ana ekran widget'ını, dinamik asistan kısayollarını ve yerel bildirimleri tazele.
    unawaited(WidgetService.updateUpcoming());
    unawaited(NotificationService.syncAllScheduledAlerts());
    unawaited(VoiceAssistantService.instance.syncNativeShortcutsAndEntities());
  }

  List<Subscription> get _filtered {
    final query = _searchQuery.trim().toLowerCase();
    final list = _subscriptions.where((s) {
      final inCategory =
          _categoryFilter == null || s.category == _categoryFilter;
      if (!inCategory) return false;
      final inCard = _paymentMethodFilter == null ||
          (s.paymentMethod?.trim() ?? '') == _paymentMethodFilter;
      if (!inCard) return false;
      if (query.isEmpty) return true;
      return s.name.toLowerCase().contains(query) ||
          s.category.toLowerCase().contains(query) ||
          s.currency.toLowerCase().contains(query) ||
          (s.paymentMethod?.toLowerCase().contains(query) ?? false) ||
          (s.notes?.toLowerCase().contains(query) ?? false);
    }).toList();

    list.sort((a, b) {
      if (a.isCancelled != b.isCancelled) return a.isCancelled ? 1 : -1;
      switch (_sortOrder) {
        case _SortOrder.renewal:
          return a.nextRenewalDate.compareTo(b.nextRenewalDate);
        case _SortOrder.priceDesc:
          final pa = CurrencyConverter.convert(
            a.monthlyEquivalent,
            a.currency,
            _displayCurrency,
          );
          final pb = CurrencyConverter.convert(
            b.monthlyEquivalent,
            b.currency,
            _displayCurrency,
          );
          return pb.compareTo(pa);
        case _SortOrder.nameAsc:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    });
    return list;
  }

  Future<void> _openAddScreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const AddSubscriptionScreen()),
    );
    _loadData();
  }

  Future<void> _editSubscription(Subscription s) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddSubscriptionScreen(subscription: s),
      ),
    );
    _loadData();
  }

  Future<void> _openDetail(Subscription s) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SubscriptionDetailScreen(subscription: s),
      ),
    );
    _loadData();
  }

  Future<void> _openInsights() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const InsightsScreen()),
    );
    _loadData();
  }

  Future<void> _openCalendar() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CalendarScreen()),
    );
    _loadData();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const SettingsScreen()),
    );
    _loadData();
  }

  Future<void> _openVoiceAssistant() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const VoiceAssistantScreen()),
    );
    _loadData();
  }

  Future<void> _openBankImport() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const BankImportScreen()),
    );
    _loadData();
  }

  Future<bool> _confirmDialog(
    String title,
    String content,
    String confirmLabel,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _cancelSubscription(Subscription s) async {
    final confirmed = await _confirmDialog(
      'Aboneliği İptal Et',
      '"${s.name}" aboneliği iptal edilsin mi? Yenileme uyarıları artık gönderilmez.',
      'İptal Et',
    );
    if (confirmed) {
      await AppDatabase.instance.cancelSubscription(s.id!);
      HapticFeedback.mediumImpact();
      await _loadData();
    }
  }

  Future<void> _reactivateSubscription(Subscription s) async {
    await AppDatabase.instance.reactivateSubscription(s.id!);
    HapticFeedback.mediumImpact();
    await _loadData();
  }

  Future<void> _deleteSubscription(Subscription s) async {
    final confirmed = await _confirmDialog(
      'Aboneliği Sil',
      '"${s.name}" aboneliği silinsin mi?',
      'Sil',
    );
    if (confirmed) {
      await AppDatabase.instance.deleteSubscription(s.id!);
      HapticFeedback.mediumImpact();
      await _loadData();
    }
  }

  Future<void> _confirmDuePayment(Subscription s) async {
    await AppDatabase.instance.confirmRenewalPayment(s);
    HapticFeedback.lightImpact();
    await _loadData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${s.name} yenileme ödemesi onaylandı.')),
    );
  }

  Future<void> _confirmStillUsing(Subscription s) async {
    await AppDatabase.instance.markSubscriptionReviewed(s.id!);
    HapticFeedback.lightImpact();
    await _loadData();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${s.name} kullanım kontrolü güncellendi.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Abonelik Yöneticisi'),
        actions: [
          IconButton(
            icon: const Icon(Icons.mic_none_outlined),
            tooltip: 'Siri & Google Asistan',
            onPressed: _openVoiceAssistant,
          ),
          IconButton(
            icon: const Icon(Icons.calendar_month_outlined),
            tooltip: 'Takvim',
            onPressed: _openCalendar,
          ),
          IconButton(
            icon: const Icon(Icons.bar_chart_outlined),
            tooltip: 'İstatistikler',
            onPressed: _openInsights,
          ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Ayarlar',
            onPressed: _openSettings,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, constraints) {
                final isTablet = constraints.maxWidth >= 720;
                final listPane = RefreshIndicator(
                  onRefresh: _loadData,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildTotalCard(),
                      if (_isOverBudget) ...[
                        const SizedBox(height: 12),
                        _buildBudgetWarning(),
                      ],
                      if (_exceededCategoryBudgets.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _buildCategoryBudgetWarning(),
                      ],
                      if (_dueTodayPayments.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _buildDueTodayBanner(),
                      ],
                      if (_reviewDueSubs.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _buildUsageReviewBanner(),
                      ],
                      if (_notificationsDisabled) ...[
                        const SizedBox(height: 12),
                        _buildPermissionBanner(),
                      ],
                      const SizedBox(height: 20),
                      _buildSearchField(),
                      const SizedBox(height: 12),
                      _buildFilterChips(),
                      if (_availablePaymentMethods.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        _buildPaymentMethodChips(),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Abonelikler',
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (_categoryFilter != null ||
                                  _paymentMethodFilter != null)
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _categoryFilter = null;
                                      _paymentMethodFilter = null;
                                    });
                                  },
                                  child: const Text('Filtreyi Kaldır'),
                                ),
                              IconButton(
                                tooltip: 'Banka Ekstresinden İçe Aktar',
                                icon: const Icon(Icons.upload_file_outlined),
                                onPressed: _openBankImport,
                              ),
                              PopupMenuButton<_SortOrder>(
                                tooltip: 'Sırala',
                                initialValue: _sortOrder,
                                icon: const Icon(Icons.sort),
                                onSelected: (value) {
                                  setState(() => _sortOrder = value);
                                },
                                itemBuilder: (context) => const [
                                  PopupMenuItem(
                                    value: _SortOrder.renewal,
                                    child: Text('Yaklaşan yenileme'),
                                  ),
                                  PopupMenuItem(
                                    value: _SortOrder.priceDesc,
                                    child: Text('En yüksek fiyat'),
                                  ),
                                  PopupMenuItem(
                                    value: _SortOrder.nameAsc,
                                    child: Text('İsme göre (A-Z)'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_filtered.isEmpty)
                        _buildEmptyState()
                      else
                        ..._filtered.map(
                          (s) => _buildSubscriptionTile(s, isTablet: isTablet),
                        ),
                      const SizedBox(height: 72),
                    ],
                  ),
                );

                if (!isTablet) return listPane;

                final filtered = _filtered;
                Subscription? selected;
                if (_selectedId != null) {
                  for (final s in filtered) {
                    if (s.id == _selectedId) {
                      selected = s;
                      break;
                    }
                  }
                }
                selected ??= filtered.isEmpty ? null : filtered.first;

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 400, child: listPane),
                    const VerticalDivider(width: 1),
                    Expanded(
                      child: selected == null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  'Detaylarını incelemek için soldan bir abonelik seçin.',
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                              ),
                            )
                          : KeyedSubtree(
                              key: ValueKey('detail_${selected.id}'),
                              child: SubscriptionDetailScreen(
                                subscription: selected,
                                embedded: true,
                                onDataChanged: _loadData,
                              ),
                            ),
                    ),
                  ],
                );
              },
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openAddScreen,
        icon: const Icon(Icons.add),
        label: const Text('Abonelik Ekle'),
      ),
    );
  }

  bool get _isOverBudget =>
      _monthlyBudget > 0 && _monthlyTotal > _monthlyBudget;

  Widget _buildBudgetWarning() {
    final symbol = CurrencyConverter.symbols[_displayCurrency] ?? '';
    final over = _monthlyTotal - _monthlyBudget;
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Aylık bütçe aşıldı: '
                '$symbol${_amountFormat.format(over)} $_displayCurrency '
                'bütçenin üzerinde.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionBanner() {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.notifications_off_outlined,
              color: colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Bildirim izni kapalı. Yenileme hatırlatmalarını '
                'almak için izin verin.',
                style: TextStyle(
                  color: colorScheme.onSecondaryContainer,
                  fontSize: 13,
                ),
              ),
            ),
            TextButton(
              onPressed: () async {
                await NotificationService.requestNotificationPermission();
                await _loadData();
              },
              child: const Text('İzin Ver'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _searchQuery = value),
      decoration: InputDecoration(
        hintText: 'Abonelik ara...',
        prefixIcon: const Icon(Icons.search),
        isDense: true,
        filled: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        suffixIcon: _searchQuery.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () {
                  _searchController.clear();
                  setState(() => _searchQuery = '');
                },
              ),
      ),
    );
  }

  Widget _buildTotalCard() {
    final symbol = CurrencyConverter.symbols[_displayCurrency] ?? '';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF3949AB), Color(0xFF1E88E5)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Aylık Toplam Gider',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$symbol${_amountFormat.format(_monthlyTotal)} $_displayCurrency',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 44,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (_monthlyBudget > 0) ...[
            const SizedBox(height: 16),
            _buildBudgetProgress(),
          ],
          if (_totalsByCurrency.length > 1) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _totalsByCurrency.entries.map((entry) {
                final sym = CurrencyConverter.symbols[entry.key] ?? '';
                return Chip(
                  backgroundColor: Colors.white24,
                  label: Text(
                    '$sym${_amountFormat.format(entry.value)} ${entry.key}',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBudgetProgress() {
    final symbol = CurrencyConverter.symbols[_displayCurrency] ?? '';
    final ratio = _monthlyTotal / _monthlyBudget;
    final clamped = ratio.clamp(0.0, 1.0);
    final Color color;
    if (ratio > 1) {
      color = Colors.redAccent;
    } else if (ratio > 0.8) {
      color = Colors.amberAccent;
    } else {
      color = Colors.lightGreenAccent;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Aylık bütçe',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '$symbol${_amountFormat.format(_monthlyTotal)} / '
                '$symbol${_amountFormat.format(_monthlyBudget)} $_displayCurrency',
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: clamped,
            minHeight: 8,
            backgroundColor: Colors.white24,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterChips() {
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: const Text('Tümü'),
              selected: _categoryFilter == null,
              onSelected: (_) => setState(() => _categoryFilter = null),
            ),
          ),
          for (final category in CategoryCatalog.all)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar: Icon(
                  category.icon,
                  size: 18,
                  color: category.color,
                ),
                label: Text(category.label),
                selected: _categoryFilter == category.key,
                onSelected: (_) {
                  setState(() {
                    _categoryFilter =
                        _categoryFilter == category.key ? null : category.key;
                  });
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCategoryBudgetWarning() {
    final first = _exceededCategoryBudgets.first;
    final cat = CategoryCatalog.byKey(first.categoryKey);
    final symbol = CurrencyConverter.symbols[_displayCurrency] ?? '';
    final over = first.spentDisplay - first.limitDisplay;
    final more = _exceededCategoryBudgets.length - 1;
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(cat.icon, color: Theme.of(context).colorScheme.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${cat.label} bütçesi $symbol${_amountFormat.format(over)} '
                '$_displayCurrency aşıldı${more > 0 ? ' (+$more kategori)' : ''}.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
            TextButton(
              onPressed: _openInsights,
              child: const Text('İncele'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDueTodayBanner() {
    final s = _dueTodayPayments.first;
    final symbol = CurrencyConverter.symbols[s.currency] ?? '';
    return Material(
      color: Theme.of(context).colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.check_circle_outline,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Bugün yenileme günü: ${s.name} ($symbol${s.effectivePrice.toStringAsFixed(2)} ${s.currency}). '
                'Ödeme gerçekleşti mi?',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            TextButton(
              onPressed: () => _confirmDuePayment(s),
              child: const Text('Ödendi'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUsageReviewBanner() {
    final s = _reviewDueSubs.first;
    return Material(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.question_answer_outlined,
              color: Theme.of(context).colorScheme.onTertiaryContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '${s.name} aboneliğini hâlâ kullanıyor musunuz?',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onTertiaryContainer,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            TextButton(
              onPressed: () => _confirmStillUsing(s),
              child: const Text('Evet'),
            ),
            TextButton(
              onPressed: () => _cancelSubscription(s),
              child: const Text('İptal Et'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentMethodChips() {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              avatar: const Icon(Icons.credit_card_outlined, size: 16),
              label: const Text('Tüm Kartlar'),
              selected: _paymentMethodFilter == null,
              onSelected: (_) => setState(() => _paymentMethodFilter = null),
            ),
          ),
          for (final card in _availablePaymentMethods)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                avatar: const Icon(Icons.credit_card, size: 16),
                label: Text(card),
                selected: _paymentMethodFilter == card,
                onSelected: (_) => setState(() {
                  _paymentMethodFilter =
                      _paymentMethodFilter == card ? null : card;
                }),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSubscriptionTile(Subscription s, {bool isTablet = false}) {
    final symbol = CurrencyConverter.symbols[s.currency] ?? '';
    final isCancelled = s.isCancelled;
    final category = CategoryCatalog.byKey(s.category);
    final isOnTrial = s.isOnTrial;
    final selectedOnTablet = isTablet && _selectedId == s.id;

    final String label;
    final Color color;
    if (isCancelled) {
      label = 'İptal Edildi';
      color = Colors.grey.shade600;
    } else if (isOnTrial) {
      label = 'Deneme';
      color = Colors.teal.shade700;
    } else {
      final days = s.daysUntilRenewal;
      if (days == 0) {
        label = 'Bugün';
        color = Colors.red.shade700;
      } else if (days == 1) {
        label = 'Yarın';
        color = Colors.orange.shade700;
      } else {
        label = '$days gün sonra';
        color = Colors.blueGrey;
      }
    }

    final shareNote = s.isShared ? ' (1/${s.effectiveSplitCount})' : '';
    final cardNote =
        s.paymentMethod != null ? '  •  ${s.paymentMethod}' : '';
    final String subtitle;
    if (isOnTrial) {
      subtitle = 'Deneme ${DateFormat('dd.MM').format(s.trialEndDate!)} bitiyor'
          '  •  $symbol${s.effectivePrice.toStringAsFixed(2)} ${s.currency}$shareNote$cardNote';
    } else {
      subtitle =
          '${DateFormat('dd.MM.yyyy').format(s.nextRenewalDate)}  •  '
          '$symbol${s.effectivePrice.toStringAsFixed(2)} ${s.currency}$shareNote$cardNote';
    }

    return Card(
      color: selectedOnTablet
          ? Theme.of(context).colorScheme.secondaryContainer
          : null,
      child: ListTile(
        selected: selectedOnTablet,
        onTap: isTablet
            ? () => setState(() => _selectedId = s.id)
            : () => _openDetail(s),
        leading: CircleAvatar(
          backgroundColor: category.color.withValues(alpha: 0.15),
          child: Icon(category.icon, color: category.color),
        ),
        title: Text(
          s.name,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            decoration: isCancelled ? TextDecoration.lineThrough : null,
            color: isCancelled ? Colors.grey.shade600 : null,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: isCancelled
              ? TextStyle(color: Colors.grey.shade500)
              : null,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(
              label: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              backgroundColor: color.withValues(alpha: 0.1),
              side: BorderSide.none,
              visualDensity: VisualDensity.compact,
            ),
            PopupMenuButton<String>(
              tooltip: 'İşlemler',
              onSelected: (value) {
                switch (value) {
                  case 'edit':
                    _editSubscription(s);
                    break;
                  case 'cancel':
                    _cancelSubscription(s);
                    break;
                  case 'reactivate':
                    _reactivateSubscription(s);
                    break;
                  case 'delete':
                    _deleteSubscription(s);
                    break;
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: Text('Düzenle'),
                ),
                if (!isCancelled)
                  const PopupMenuItem(
                    value: 'cancel',
                    child: Text('İptal Et'),
                  ),
                if (isCancelled)
                  const PopupMenuItem(
                    value: 'reactivate',
                    child: Text('İptali Geri Al'),
                  ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Sil'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final isEmpty = _subscriptions.isEmpty;
    return isEmpty
        ? EmptyState(
            icon: Icons.subscriptions_outlined,
            title: 'Henüz abonelik yok.',
            description: 'Aşağıdaki butona basarak ilk aboneliğinizi ekleyin.',
            actionLabel: 'Abonelik Ekle',
            onAction: _openAddScreen,
          )
        : const EmptyState(
            icon: Icons.search_off,
            title: 'Sonuç bulunamadı.',
            description: 'Filtreyi veya arama terimini değiştirebilirsiniz.',
          );
  }
}
