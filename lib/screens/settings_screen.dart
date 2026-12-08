import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_info.dart';
import '../models/categories.dart';
import '../models/subscription.dart';
import '../services/biometric_auth_service.dart';
import '../services/category_budget_service.dart';
import '../services/export_service.dart';
import '../services/notification_service.dart';
import '../services/pin_lock_service.dart';
import '../services/voice_assistant_service.dart';
import '../services/widget_service.dart';
import '../theme/theme_controller.dart';
import '../widgets/category_budget_dialog.dart';
import '../widgets/custom_category_dialog.dart';
import 'bank_import_screen.dart';
import 'pin_lock_screen.dart';
import 'voice_assistant_screen.dart';

/// Ayarlar: tema, para birimi, bütçe, bildirimler ve veri yönetimi.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _currency = 'TRY';
  bool _notificationsEnabled = true;
  int _alertHour = 9;
  ThemeMode _themeMode = ThemeMode.system;
  double _monthlyBudget = 0;
  int _categoryBudgetCount = 0;
  bool _pinEnabled = false;
  bool _biometricSupported = false;
  bool _biometricEnabled = false;
  bool _assistantEnabled = true;
  bool _assistantFullAccess = true;
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final pinEnabled = await PinLockService.isEnabled();
    final bioSupported = await BiometricAuthService.isSupported();
    final bioEnabled = await BiometricAuthService.isEnabled();
    final catBudgets = await CategoryBudgetService.loadAll();
    final assistantEnabled = await VoiceAssistantService.instance.isEnabled();
    final assistantFullAccess =
        await VoiceAssistantService.instance.isFullAccessEnabled();
    if (!mounted) return;
    setState(() {
      _currency = prefs.getString('display_currency') ?? 'TRY';
      _notificationsEnabled =
          prefs.getBool('notifications_enabled') ?? true;
      _alertHour = prefs.getInt('alert_hour') ?? 9;
      _themeMode = ThemeController.instance.value;
      _monthlyBudget = prefs.getDouble('monthly_budget') ?? 0;
      _categoryBudgetCount = catBudgets.length;
      _pinEnabled = pinEnabled;
      _biometricSupported = bioSupported;
      _biometricEnabled = bioEnabled;
      _assistantEnabled = assistantEnabled;
      _assistantFullAccess = assistantFullAccess;
      _loading = false;
    });
  }

  Future<void> _toggleBiometrics(bool enable) async {
    if (enable) {
      final ok = await BiometricAuthService.authenticate(
        reason: 'Biyometrik kilit açmayı etkinleştirmek için doğrulayın',
      );
      if (!ok || !mounted) return;
    }
    await BiometricAuthService.setEnabled(enable);
    if (!mounted) return;
    setState(() => _biometricEnabled = enable);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enable
              ? 'Parmak izi / yüz tanıma kilidi etkinleştirildi.'
              : 'Biyometrik kilit açma kapatıldı.',
        ),
      ),
    );
  }

  Future<void> _togglePinLock(bool enable) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PinLockScreen(
          mode: enable ? PinLockMode.setup : PinLockMode.disable,
        ),
      ),
    );
    if (changed != true || !mounted) return;
    final enabled = await PinLockService.isEnabled();
    final bioEnabled = await BiometricAuthService.isEnabled();
    if (!mounted) return;
    setState(() {
      _pinEnabled = enabled;
      _biometricEnabled = bioEnabled;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enabled
              ? '4 haneli PIN kilidi etkinleştirildi.'
              : 'PIN kilidi kaldırıldı.',
        ),
      ),
    );
  }

  Future<void> _changePin() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const PinLockScreen(mode: PinLockMode.setup),
      ),
    );
    if (changed != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PIN kodu güncellendi.')),
    );
  }

  Future<void> _setCurrency(String currency) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('display_currency', currency);
    if (mounted) setState(() => _currency = currency);
  }

  Future<void> _setNotificationsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('notifications_enabled', enabled);
    if (mounted) setState(() => _notificationsEnabled = enabled);

    if (enabled) {
      await NotificationService.syncAllScheduledAlerts();
    } else {
      await NotificationService.cancelAllScheduledAlerts();
    }
  }

  Future<void> _setAlertHour(int hour) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('alert_hour', hour);
    if (mounted) setState(() => _alertHour = hour);
    await NotificationService.syncAllScheduledAlerts();
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    await ThemeController.instance.setMode(mode);
    if (mounted) setState(() => _themeMode = mode);
  }

  Future<void> _runExport(Future<void> Function() action) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Dışa aktarma başarısız: $error')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<String?> _askPasswordDialog({
    required String title,
    required String subtitle,
    bool confirmPassword = false,
  }) async {
    final passController = TextEditingController();
    final confirmController = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                subtitle,
                style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: passController,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Parola',
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  if (v == null || v.length < 4) {
                    return 'En az 4 karakterli parola girin';
                  }
                  return null;
                },
              ),
              if (confirmPassword) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: confirmController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Parola (Tekrar)',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    if (v != passController.text) {
                      return 'Parolalar eşleşmiyor';
                    }
                    return null;
                  },
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(context).pop(true);
            },
            child: const Text('Devam Et'),
          ),
        ],
      ),
    );
    final pass = passController.text;
    passController.dispose();
    confirmController.dispose();
    if (accepted != true) return null;
    return pass;
  }

  Future<void> _exportEncryptedBackup() async {
    if (_exporting) return;
    final password = await _askPasswordDialog(
      title: 'Şifreli Yedek (.json.enc)',
      subtitle:
          'Yedeğiniz AES-256-GCM + PBKDF2 ile şifrelenir. Parolayı unutmayın.',
      confirmPassword: true,
    );
    if (password == null || !mounted) return;
    await _runExport(() => ExportService.exportEncryptedBackupAndShare(password));
  }

  Future<void> _restoreBackup() async {
    if (_exporting) return;
    final messenger = ScaffoldMessenger.of(context);
    String? rawContent;
    BackupData? data;
    setState(() => _exporting = true);
    try {
      rawContent = await ExportService.pickRawBackupContent();
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Dosya okunamadı: $error')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
    if (rawContent == null || !mounted) return;

    try {
      var jsonPayload = rawContent;
      if (ExportService.isEncryptedBackupPayload(rawContent)) {
        final password = await _askPasswordDialog(
          title: 'Şifreli Yedeği Çöz',
          subtitle: 'Bu .json.enc dosyasını açmak için parolanızı girin.',
        );
        if (password == null || !mounted) return;
        jsonPayload = await ExportService.decryptBackupJson(
          rawContent,
          password,
        );
      }
      data = ExportService.parseBackupJson(jsonPayload);
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Yedek çözülemedi: $error')),
      );
      return;
    }
    if (!mounted) return;

    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Yedeği Geri Yükle'),
        content: Text(
          'Yedekte ${data!.subscriptions.length} abonelik, '
          '${data.payments.length} ödeme'
          '${data.priceHistory.isNotEmpty ? ' ve ${data.priceHistory.length} fiyat geçmişi kaydı' : ''} var.\n\n'
          'Değiştir: mevcut tüm veriler silinir, yedektekiler yüklenir.\n'
          'Birleştir: mevcut veriler korunur, yedektekiler eklenir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('merge'),
            child: const Text('Birleştir'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop('replace'),
            child: const Text('Değiştir'),
          ),
        ],
      ),
    );
    if (choice == null) return;

    setState(() => _exporting = true);
    try {
      await ExportService.restoreBackupData(data, replace: choice == 'replace');
      unawaited(WidgetService.updateUpcoming());
      unawaited(NotificationService.syncAllScheduledAlerts());
      HapticFeedback.mediumImpact();
      messenger.showSnackBar(
        const SnackBar(content: Text('Yedek başarıyla geri yüklendi.')),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Geri yükleme başarısız: $error')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _editFxRates() async {
    final tryController = TextEditingController(
      text: CurrencyConverter.usdToTryRate.toStringAsFixed(2),
    );
    final eurController = TextEditingController(
      text: CurrencyConverter.usdToEurRate.toStringAsFixed(2),
    );
    final gbpController = TextEditingController(
      text: CurrencyConverter.usdToGbpRate.toStringAsFixed(2),
    );
    final chfController = TextEditingController(
      text: CurrencyConverter.usdToChfRate.toStringAsFixed(2),
    );
    final formKey = GlobalKey<FormState>();

    String? validateRate(String? value) {
      final parsed = double.tryParse((value ?? '').trim().replaceAll(',', '.'));
      if (parsed == null || parsed <= 0) {
        return 'Geçerli bir kur girin';
      }
      return null;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Döviz Kurları'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: tryController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '1 USD = ? TRY',
                    border: OutlineInputBorder(),
                  ),
                  validator: validateRate,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: eurController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '1 USD = ? EUR',
                    border: OutlineInputBorder(),
                  ),
                  validator: validateRate,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: gbpController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '1 USD = ? GBP (£)',
                    border: OutlineInputBorder(),
                  ),
                  validator: validateRate,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: chfController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '1 USD = ? CHF',
                    border: OutlineInputBorder(),
                  ),
                  validator: validateRate,
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Toplam gider hesaplanırken bu kurlar kullanılır. '
                    'Uygulama çevrimdışı olduğu için kurları kendiniz '
                    'güncel tutmanız önerilir.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(context).pop(true);
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    final tryText = tryController.text.trim();
    final eurText = eurController.text.trim();
    final gbpText = gbpController.text.trim();
    final chfText = chfController.text.trim();
    tryController.dispose();
    eurController.dispose();
    gbpController.dispose();
    chfController.dispose();
    if (saved != true || !mounted) return;

    await CurrencyConverter.saveRates(
      usdToTry: double.parse(tryText.replaceAll(',', '.')),
      usdToEur: double.parse(eurText.replaceAll(',', '.')),
      usdToGbp: double.parse(gbpText.replaceAll(',', '.')),
      usdToChf: double.parse(chfText.replaceAll(',', '.')),
    );
    HapticFeedback.lightImpact();
    if (!mounted) return;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Döviz kurları güncellendi.')),
    );
  }

  Future<void> _addOrEditCustomCategory([CategoryInfo? existing]) async {
    final result = await showCustomCategoryDialog(context, existing: existing);
    if (result != null && mounted) {
      setState(() {});
    }
  }

  Future<void> _deleteCustomCategory(CategoryInfo cat) async {
    await CategoryCatalog.deleteCustom(cat.key);
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${cat.label}" kategorisi silindi.')),
      );
    }
  }

  Future<void> _importCsv() async {
    if (_exporting) return;
    final messenger = ScaffoldMessenger.of(context);
    ParsedCsvData? data;
    setState(() => _exporting = true);
    try {
      data = await ExportService.pickCsvFile();
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Dosya okunamadı: $error')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
    if (data == null || !mounted) return;
    if (data.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('CSV dosyasında aktarılabilir veri yok.')),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('CSV İçe Aktar'),
        content: Text(
          'Dosyada ${data!.subscriptions.length} abonelik ve '
          '${data.payments.length} ödeme satırı bulundu.\n\n'
          'Aynı abonelikler ve ödemeler atlanır, yenileri eklenir.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('İçe Aktar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _exporting = true);
    try {
      final result = await ExportService.importCsvData(data);
      unawaited(WidgetService.updateUpcoming());
      unawaited(NotificationService.syncAllScheduledAlerts());
      HapticFeedback.mediumImpact();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'İçe aktarıldı: ${result.addedSubscriptions} abonelik, '
            '${result.addedPayments} ödeme eklendi'
            '${result.skippedSubscriptions + result.skippedPayments > 0 ? ' (tekrar edenler atlandı)' : ''}.',
          ),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('İçe aktarma başarısız: $error')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _showAbout() {
    showAboutDialog(
      context: context,
      applicationName: AppInfo.appName,
      applicationVersion: AppInfo.version,
      applicationLegalese: '© ${AppInfo.developer} • AGPL-3.0',
      applicationIcon: const Icon(Icons.subscriptions_outlined, size: 40),
      children: const [
        Text(AppInfo.description),
        SizedBox(height: 12),
        Text(
          'Özellikler:\n'
          '• Tek dokunuşla şablonlar, fatura/SMS ayrıştırıcı ve banka CSV eşleştirici\n'
          '• Esnek döngüler (haftalık/aylık/3-6 aylık/özel), ortak paylaşım ve kart filtresi\n'
          '• 4 haneli PIN ve parmak izi / yüz tanıma kilidi\n'
          '• Abonelik bazlı hatırlatma, deneme süresi ve kullanım kontrolü\n'
          '• Zam analizi, 12 aylık projeksiyon ve kategori bazlı bütçeler\n'
          '• Yenileme takvimi, tablet çift panel görünüm ve Android widget\n'
          '• Siri & Google Asistan tam yetkili sesli komutlar\n'
          '• Şifreli (.json.enc) / JSON v2 yedekleme, CSV ve takvim (.ics)',
        ),
      ],
    );
  }

  Future<void> _setBudget() async {
    final controller = TextEditingController(
      text: _monthlyBudget == 0 ? '' : _monthlyBudget.toStringAsFixed(0),
    );
    final formKey = GlobalKey<FormState>();
    final symbol = CurrencyConverter.symbols[_currency] ?? '';

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Aylık Bütçe'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Aylık bütçe ($_currency)',
              hintText: 'örn. 1000',
              prefixText: '$symbol ',
              border: const OutlineInputBorder(),
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) return null;
              final parsed =
                  double.tryParse(value.trim().replaceAll(',', '.'));
              if (parsed == null || parsed < 0) {
                return 'Geçerli bir tutar girin';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(context).pop(true);
            },
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    final value = controller.text.trim();
    controller.dispose();
    if (saved != true) return;

    final parsed = value.isEmpty ? 0.0 : double.parse(value.replaceAll(',', '.'));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('monthly_budget', parsed);
    if (mounted) setState(() => _monthlyBudget = parsed);
  }

  String _themeModeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.system:
        return 'Sistem (cihaz ayarı)';
      case ThemeMode.light:
        return 'Açık tema';
      case ThemeMode.dark:
        return 'Koyu tema';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Sesli Asistanlar (Siri & Google Asistan)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Tam yetkiyle sesli silme, ekleme, güncelleme ve sorgulama.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.mic_outlined),
                    title: const Text('Siri & Google Asistan Merkezi'),
                    subtitle: Text(
                      !_assistantEnabled
                          ? 'Devre dışı'
                          : _assistantFullAccess
                              ? 'Etkin • Tam Yetki Açık (tüm eylemler serbest)'
                              : 'Etkin • Salt Okuma Modu',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const VoiceAssistantScreen(),
                        ),
                      );
                      await _load();
                    },
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Görünüm',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Karanlık mod tüm ekranlara uygulanır.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: ThemeMode.values.map((mode) {
                      final selected = _themeMode == mode;
                      return ListTile(
                        leading: Icon(
                          selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey,
                        ),
                        title: Text(_themeModeLabel(mode)),
                        trailing: selected
                            ? Icon(
                                Icons.check,
                                color:
                                    Theme.of(context).colorScheme.primary,
                              )
                            : null,
                        onTap: () => _setThemeMode(mode),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Görüntüleme Para Birimi',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Aylık toplam gider bu birim üzerinden gösterilir.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: CurrencyConverter.supportedCurrencies.map((c) {
                      final symbol = CurrencyConverter.symbols[c] ?? '';
                      final selected = _currency == c;
                      return ListTile(
                        leading: Icon(
                          selected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: selected
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey,
                        ),
                        title: Text('$symbol $c'),
                        trailing: selected
                            ? Icon(
                                Icons.check,
                                color:
                                    Theme.of(context).colorScheme.primary,
                              )
                            : null,
                        onTap: () => _setCurrency(c),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Döviz Kurları',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Çevrimdışı dönüşüm için 1 USD bazında kur girin.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.currency_exchange_outlined),
                    title: const Text('Kurları düzenle'),
                    subtitle: Text(
                      '1 USD = ${CurrencyConverter.usdToTryRate.toStringAsFixed(2)} TRY'
                      ' • ${CurrencyConverter.usdToEurRate.toStringAsFixed(2)} EUR'
                      ' • ${CurrencyConverter.usdToGbpRate.toStringAsFixed(2)} GBP'
                      ' • ${CurrencyConverter.usdToChfRate.toStringAsFixed(2)} CHF',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _editFxRates,
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Özel Kategoriler',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  '${CategoryCatalog.builtIn.length} yerleşik kategoriye ek olarak kendi kategorilerinizi oluşturun.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (final cat in CategoryCatalog.custom) ...[
                        ListTile(
                          leading: CircleAvatar(
                            backgroundColor: cat.color.withValues(alpha: 0.15),
                            child: Icon(cat.icon, color: cat.color, size: 20),
                          ),
                          title: Text(cat.label),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Düzenle',
                                icon: const Icon(Icons.edit_outlined, size: 20),
                                onPressed: () => _addOrEditCustomCategory(cat),
                              ),
                              IconButton(
                                tooltip: 'Sil',
                                icon: const Icon(Icons.delete_outline, size: 20),
                                onPressed: () => _deleteCustomCategory(cat),
                              ),
                            ],
                          ),
                        ),
                        const Divider(height: 1),
                      ],
                      ListTile(
                        leading: const Icon(Icons.add_circle_outline),
                        title: const Text('Yeni özel kategori ekle'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _addOrEditCustomCategory(),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Güvenlik',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Uygulamayı yerel 4 haneli PIN koduyla koruyun.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        secondary: const Icon(Icons.lock_outline),
                        title: const Text('PIN uygulama kilidi'),
                        subtitle: Text(
                          _pinEnabled
                              ? 'Açılışta ve 30 sn arka plan sonrası PIN istenir'
                              : 'Kapalı — veriler cihazda yerel tutulur',
                        ),
                        value: _pinEnabled,
                        onChanged: _togglePinLock,
                      ),
                      if (_pinEnabled) ...[
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.password_outlined),
                          title: const Text('PIN kodunu değiştir'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _changePin,
                        ),
                        if (_biometricSupported) ...[
                          const Divider(height: 1),
                          SwitchListTile(
                            secondary: const Icon(Icons.fingerprint),
                            title: const Text('Parmak izi / Yüz tanıma'),
                            subtitle: const Text(
                              'PIN kilidini biyometrik doğrulamayla hızlı açın',
                            ),
                            value: _biometricEnabled,
                            onChanged: _toggleBiometrics,
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Bildirimler',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Her aboneliğin hatırlatma ayarına (1/3/7 gün önce) göre '
                  'günde bir kez bildirim gönderilir.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        title: const Text('Yenileme bildirimleri'),
                        subtitle: const Text(
                          'Sistem zamanlayıcısı ile pil dostu yerel hatırlatma',
                        ),
                        value: _notificationsEnabled,
                        onChanged: _setNotificationsEnabled,
                      ),
                      if (_notificationsEnabled)
                        ListTile(
                          title: const Text('Bildirim saati'),
                          subtitle: const Text(
                            'Yaklaşan hatırlatmalar bu saatte gönderilir.',
                          ),
                          trailing: DropdownButton<int>(
                            value: _alertHour,
                            underline: const SizedBox.shrink(),
                            items: const [
                              DropdownMenuItem(
                                value: 8,
                                child: Text('08:00'),
                              ),
                              DropdownMenuItem(
                                value: 9,
                                child: Text('09:00'),
                              ),
                              DropdownMenuItem(
                                value: 10,
                                child: Text('10:00'),
                              ),
                            ],
                            onChanged: (value) {
                              if (value != null) _setAlertHour(value);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Bütçe',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Aylık bütçe aşılırsa ana ekranda uyarı gösterilir.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.savings_outlined),
                        title: const Text('Aylık bütçe'),
                        subtitle: Text(
                          _monthlyBudget > 0
                              ? '${CurrencyConverter.symbols[_currency] ?? ''}'
                                  '${_monthlyBudget.toStringAsFixed(0)} $_currency'
                              : 'Bütçe tanımlanmadı',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _setBudget,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.category_outlined),
                        title: const Text('Kategori bazlı bütçeler'),
                        subtitle: Text(
                          _categoryBudgetCount > 0
                              ? '$_categoryBudgetCount kategori için aylık limit aktif'
                              : 'Kategori başına limit belirleyin',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          final changed = await showCategoryBudgetDialog(
                            context,
                            displayCurrency: _currency,
                          );
                          if (changed) await _load();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Veri Yönetimi',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Yedekleme ve takvime aktarma işlemleri.',
                  style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.backup_outlined),
                        title: const Text('Yedekle (JSON)'),
                        subtitle: const Text(
                          'Tüm verileri paylaşın veya indirin',
                        ),
                        trailing: _exporting
                            ? const _MiniLoader()
                            : const Icon(Icons.chevron_right),
                        onTap: () =>
                            _runExport(ExportService.exportBackupAndShare),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.enhanced_encryption_outlined),
                        title: const Text('Şifreli yedek (.json.enc)'),
                        subtitle: const Text(
                          'AES-256-GCM + parola korumalı tam yedek',
                        ),
                        trailing: _exporting
                            ? const _MiniLoader()
                            : const Icon(Icons.chevron_right),
                        onTap: _exportEncryptedBackup,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.restore_outlined),
                        title: const Text('Yedeği geri yükle'),
                        subtitle: const Text(
                          'JSON veya şifreli (.json.enc) dosyadan içe aktarın',
                        ),
                        trailing: _exporting
                            ? const _MiniLoader()
                            : const Icon(Icons.chevron_right),
                        onTap: _restoreBackup,
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.calendar_month_outlined),
                        title: const Text('Takvime aktar (.ics)'),
                        subtitle: const Text(
                          'Yenilemeleri Google/Apple takvimine ekleyin',
                        ),
                        trailing: _exporting
                            ? const _MiniLoader()
                            : const Icon(Icons.chevron_right),
                        onTap: () => _runExport(ExportService.exportIcsAndShare),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.file_download_outlined),
                        title: const Text('CSV dışa aktar'),
                        subtitle: const Text(
                          'abonelikler.csv ve odemeler.csv',
                        ),
                        trailing: _exporting
                            ? const _MiniLoader()
                            : const Icon(Icons.chevron_right),
                        onTap: () =>
                            _runExport(ExportService.exportCsvAndShare),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.document_scanner_outlined),
                        title: const Text('Banka ekstresi eşleştir (CSV)'),
                        subtitle: const Text(
                          'Ekstreden tekrarlayan abonelikleri otomatik bul',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const BankImportScreen(),
                            ),
                          );
                          await _load();
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.file_upload_outlined),
                        title: const Text('CSV içe aktar'),
                        subtitle: const Text('CSV dosyasından abonelik ekleyin'),
                        trailing: _exporting
                            ? const _MiniLoader()
                            : const Icon(Icons.chevron_right),
                        onTap: _importCsv,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.info_outline,
                          size: 20,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Hatırlatmalar Android sistem zamanlayıcısıyla '
                            'çalışır; arka planda sürekli servis çalıştırmadığı '
                            'için pil tüketmez ve cihaz yeniden başlatılsa bile '
                            'korunur.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'Hakkında',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.subscriptions_outlined),
                        title: const Text(AppInfo.appName),
                        subtitle: const Text('Sürüm ${AppInfo.version}'),
                        trailing: const Icon(Icons.info_outline),
                        onTap: _showAbout,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _MiniLoader extends StatelessWidget {
  const _MiniLoader();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(strokeWidth: 2),
    );
  }
}
