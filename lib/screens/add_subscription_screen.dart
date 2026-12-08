import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/categories.dart';
import '../models/popular_templates.dart';
import '../models/subscription.dart';
import '../services/receipt_text_parser.dart';
import '../widgets/custom_category_dialog.dart';

/// Yeni abonelik ekleme / mevcut aboneliği düzenleme formu.
class AddSubscriptionScreen extends StatefulWidget {
  /// Doluysa bu aboneliğin değerleriyle form doldurulur ve kayıt güncellenir;
  /// boşsa yeni abonelik eklenir.
  final Subscription? subscription;

  /// Sesli asistandan yeni abonelik formu açıldığında ön-doldurulacak ad.
  final String? initialName;

  const AddSubscriptionScreen({
    super.key,
    this.subscription,
    this.initialName,
  });

  @override
  State<AddSubscriptionScreen> createState() => _AddSubscriptionScreenState();
}

class _AddSubscriptionScreenState extends State<AddSubscriptionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _priceController = TextEditingController();

  late String _currency;
  late String _billingCycle;
  late DateTime _startDate;
  late String _category;
  late bool _hasTrial;
  late DateTime _trialEndDate;
  late int _reminderDays;
  bool _saving = false;

  bool get _isEditing => widget.subscription != null;

  @override
  void initState() {
    super.initState();
    _prefill();
    _loadPreferredCurrency();
  }

  void _prefill() {
    final s = widget.subscription;
    if (s == null) {
      if (widget.initialName != null && widget.initialName!.trim().isNotEmpty) {
        _nameController.text = widget.initialName!.trim();
      }
      _currency = 'TRY';
      _billingCycle = 'monthly';
      _startDate = DateTime.now();
      _category = 'other';
      _hasTrial = false;
      _trialEndDate = DateTime.now().add(const Duration(days: 7));
      _reminderDays = Subscription.defaultReminderDays;
      return;
    }
    _nameController.text = s.name;
    _priceController.text = s.price.toString();
    _currency = CurrencyConverter.supportedCurrencies.contains(s.currency)
        ? s.currency
        : 'TRY';
    _billingCycle = s.billingCycle;
    _startDate = s.startDate;
    _category = CategoryCatalog.byKey(s.category).key;
    _hasTrial = s.trialEndDate != null;
    _trialEndDate = s.trialEndDate ?? DateTime.now().add(const Duration(days: 7));
    _reminderDays = s.reminderDays;
  }

  Future<void> _loadPreferredCurrency() async {
    if (_isEditing) return;
    final prefs = await SharedPreferences.getInstance();
    final preferred = prefs.getString('display_currency');
    if (preferred != null &&
        CurrencyConverter.supportedCurrencies.contains(preferred) &&
        mounted) {
      setState(() => _currency = preferred);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  Future<void> _pickDate(
    DateTime current,
    void Function(DateTime) onPicked,
  ) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 3650)),
    );
    if (picked != null) onPicked(picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final price =
        double.parse(_priceController.text.trim().replaceAll(',', '.'));

    final existing = widget.subscription;
    final subscription = Subscription(
      id: existing?.id,
      name: _nameController.text.trim(),
      price: price,
      currency: _currency,
      billingCycle: _billingCycle,
      startDate: _startDate,
      category: _category,
      trialEndDate: _hasTrial ? _trialEndDate : null,
      reminderDays: _reminderDays,
      status: existing?.status ?? Subscription.active,
      lastNotifiedDate: existing?.lastNotifiedDate,
    );

    setState(() => _saving = true);

    // Aynı isimde (büyük/küçük harf duyarsız) başka bir abonelik varsa
    // kullanıcıyı uyar; onaylanmazsa kaydetmez.
    final duplicates = (await AppDatabase.instance
            .getSubscriptionsByName(subscription.name))
        .where((s) => s.id != subscription.id)
        .toList();
    if (duplicates.isNotEmpty) {
      if (!mounted) return;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Kopya Abonelik'),
          content: Text(
            '"${duplicates.first.name}" isminde bir abonelik zaten var. '
            'Yine de bu kaydı eklemek istiyor musunuz?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Yine de Ekle'),
            ),
          ],
        ),
      );
      if (proceed != true) {
        if (mounted) setState(() => _saving = false);
        return;
      }
      if (!mounted) return;
    }

    if (_isEditing) {
      await AppDatabase.instance.updateSubscription(subscription);
    } else {
      await AppDatabase.instance.insertSubscription(subscription);
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  void _applyTemplate(SubscriptionTemplate template) {
    setState(() {
      _nameController.text = template.name;
      _priceController.text = template.defaultPrice.toStringAsFixed(2);
      _currency = template.currency;
      _billingCycle = template.billingCycle;
      _category = CategoryCatalog.byKey(template.category).key;
    });
  }

  Future<void> _openReceiptPasteSheet() async {
    final textController = TextEditingController();
    ParsedReceiptDraft preview = const ParsedReceiptDraft();

    final applyDraft = await showModalBottomSheet<ParsedReceiptDraft>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Fatura / SMS Metninden Doldur',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final clip =
                            await Clipboard.getData(Clipboard.kTextPlain);
                        final pasted = clip?.text ?? '';
                        if (pasted.isNotEmpty) {
                          textController.text = pasted;
                          setModalState(() {
                            preview = ReceiptTextParser.parse(pasted);
                          });
                        }
                      },
                      icon: const Icon(Icons.paste, size: 18),
                      label: const Text('Panodan Al'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: textController,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    hintText:
                        'Örn: 08.12.2026 tarihinde NETFLIX.COM işyerinde 189,99 TL harcama...',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    setModalState(() {
                      preview = ReceiptTextParser.parse(v);
                    });
                  },
                ),
                if (preview.hasUsableData) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Algılanan Taslak (%${(preview.confidence * 100).round()} güven)',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 4),
                          if (preview.name != null)
                            Text('Servis: ${preview.name}'),
                          if (preview.price != null)
                            Text(
                              'Tutar: ${preview.price!.toStringAsFixed(2)} ${preview.currency ?? _currency}',
                            ),
                          Text(
                            'Döngü: ${preview.billingCycle == 'yearly' ? 'Yıllık' : 'Aylık'}',
                          ),
                          if (preview.date != null)
                            Text(
                              'Tarih: ${DateFormat('dd.MM.yyyy').format(preview.date!)}',
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: preview.hasUsableData
                      ? () => Navigator.of(context).pop(preview)
                      : null,
                  icon: const Icon(Icons.auto_fix_high),
                  label: const Text('Formu Otomatik Doldur'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    textController.dispose();
    if (applyDraft == null || !mounted) return;

    setState(() {
      if (applyDraft.name != null && applyDraft.name!.isNotEmpty) {
        _nameController.text = applyDraft.name!;
      }
      if (applyDraft.price != null && applyDraft.price! > 0) {
        _priceController.text = applyDraft.price!.toStringAsFixed(2);
      }
      if (applyDraft.currency != null &&
          CurrencyConverter.supportedCurrencies.contains(applyDraft.currency)) {
        _currency = applyDraft.currency!;
      }
      _billingCycle = applyDraft.billingCycle;
      _category = CategoryCatalog.byKey(applyDraft.category).key;
      if (applyDraft.date != null) {
        _startDate = applyDraft.date!;
      }
    });
  }

  Future<void> _addInlineCustomCategory() async {
    final created = await showCustomCategoryDialog(context);
    if (created != null && mounted) {
      setState(() => _category = created.key);
    }
  }

  Widget _buildQuickTemplates() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          onPressed: _openReceiptPasteSheet,
          icon: const Icon(Icons.receipt_long_outlined),
          label: const Text('Fatura / SMS Metninden Hızlı Doldur'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(44),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Hızlı Şablonlar',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: PopularTemplates.all.length,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final t = PopularTemplates.all[index];
              final cat = CategoryCatalog.byKey(t.category);
              return ActionChip(
                avatar: Icon(cat.icon, size: 18, color: cat.color),
                label: Text(t.name),
                onPressed: () => _applyTemplate(t),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final currencySymbol = CurrencyConverter.symbols[_currency] ?? '';

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Aboneliği Düzenle' : 'Abonelik Ekle'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (!_isEditing) _buildQuickTemplates(),
            TextFormField(
              controller: _nameController,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Uygulama Adı',
                hintText: 'Netflix, Spotify, YouTube Premium...',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Uygulama adı gerekli';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _priceController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Fiyat',
                prefixText: '$currencySymbol ',
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Fiyat gerekli';
                }
                final parsed =
                    double.tryParse(value.trim().replaceAll(',', '.'));
                if (parsed == null || parsed <= 0) {
                  return 'Geçerli bir fiyat girin';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Para Birimi',
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              child: DropdownButton<String>(
                value: _currency,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: CurrencyConverter.supportedCurrencies.map((c) {
                  return DropdownMenuItem(
                    value: c,
                    child: Text('${CurrencyConverter.symbols[c]} $c'),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _currency = value);
                },
              ),
            ),
            const SizedBox(height: 16),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Fatura Döngüsü',
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              child: DropdownButton<String>(
                value: _billingCycle,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(
                    value: 'monthly',
                    child: Text('Aylık'),
                  ),
                  DropdownMenuItem(
                    value: 'yearly',
                    child: Text('Yıllık'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _billingCycle = value);
                },
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Kategori',
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    ),
                    child: DropdownButton<String>(
                      value: CategoryCatalog.byKey(_category).key,
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      items: CategoryCatalog.all.map((c) {
                        return DropdownMenuItem(
                          value: c.key,
                          child: Row(
                            children: [
                              Icon(c.icon, color: c.color, size: 20),
                              const SizedBox(width: 8),
                              Text(c.label),
                            ],
                          ),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) setState(() => _category = value);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: 'Yeni özel kategori',
                  onPressed: _addInlineCustomCategory,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 16),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'İlk Ödeme Tarihi',
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              ),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(DateFormat('dd.MM.yyyy').format(_startDate)),
                trailing: const Icon(Icons.calendar_month_outlined),
                onTap: () => _pickDate(_startDate, (d) {
                  setState(() => _startDate = d);
                }),
              ),
            ),
            const SizedBox(height: 16),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Hatırlatma (yenilemeden kaç gün önce)',
                border: OutlineInputBorder(),
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              child: DropdownButton<int>(
                value: _reminderDays,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 gün önce')),
                  DropdownMenuItem(value: 3, child: Text('3 gün önce')),
                  DropdownMenuItem(value: 7, child: Text('7 gün önce')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _reminderDays = value);
                },
              ),
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: const Text('Deneme süresi var'),
              subtitle: Text(
                'Deneme bitince ücretliye geçmeden önce uyarır',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
              value: _hasTrial,
              onChanged: (value) => setState(() => _hasTrial = value),
            ),
            if (_hasTrial) ...[
              const SizedBox(height: 8),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Deneme Bitiş Tarihi',
                  border: OutlineInputBorder(),
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                ),
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    DateFormat('dd.MM.yyyy').format(_trialEndDate),
                  ),
                  trailing: const Icon(Icons.timelapse_outlined),
                  onTap: () => _pickDate(_trialEndDate, (d) {
                    setState(() => _trialEndDate = d);
                  }),
                ),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: Icon(
                _isEditing ? Icons.update : Icons.save_outlined,
              ),
              label: Text(_isEditing ? 'Güncelle' : 'Kaydet'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
