import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/categories.dart';
import '../models/subscription.dart';
import '../services/bank_statement_import_service.dart';
import '../services/notification_service.dart';
import '../services/widget_service.dart';

/// Çevrimdışı banka ekstresi CSV eşleştirme ve taslak onay ekranı.
class BankImportScreen extends StatefulWidget {
  const BankImportScreen({super.key});

  @override
  State<BankImportScreen> createState() => _BankImportScreenState();
}

class _BankImportScreenState extends State<BankImportScreen> {
  final DateFormat _dateFormat = DateFormat('dd.MM.yyyy');
  final DateFormat _auditDateFormat = DateFormat('dd.MM HH:mm');

  bool _busy = false;
  String _sourceLabel = '';
  BankStatementAnalysisResult? _analysis;
  final Set<int> _selectedIndices = {};
  List<ImportAuditEntry> _auditHistory = const [];

  @override
  void initState() {
    super.initState();
    _loadAudit();
  }

  Future<void> _loadAudit() async {
    final history = await BankStatementImportService.getAuditHistory();
    if (!mounted) return;
    setState(() => _auditHistory = history);
  }

  Future<void> _pickCsvFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await BankStatementImportService.pickStatementCsv();
      if (picked == null) return;
      await _runAnalysis(picked.content, sourceLabel: picked.fileName);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV okunamadı: $e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pasteCsvText() async {
    if (_busy) return;
    final raw = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _CsvPasteSheet(),
    );
    if (raw == null || raw.trim().isEmpty) return;

    setState(() => _busy = true);
    try {
      await _runAnalysis(raw, sourceLabel: 'Yapıştırılan Ekstre');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAnalysis(String csv, {required String sourceLabel}) async {
    final prefs = await SharedPreferences.getInstance();
    final defaultCurrency = prefs.getString('display_currency') ?? 'TRY';
    final existing = await AppDatabase.instance.getSubscriptions();

    final result = BankStatementImportService.analyzeCsv(
      csv,
      existingSubscriptions: existing,
      defaultCurrency: defaultCurrency,
    );

    if (!mounted) return;
    setState(() {
      _sourceLabel = sourceLabel;
      _analysis = result;
      _selectedIndices
        ..clear()
        ..addAll(
          List.generate(result.candidates.length, (i) => i),
        );
    });
  }

  Future<void> _commitSelected() async {
    final analysis = _analysis;
    if (analysis == null || _selectedIndices.isEmpty || _busy) return;

    final chosen = [
      for (var i = 0; i < analysis.candidates.length; i++)
        if (_selectedIndices.contains(i)) analysis.candidates[i],
    ];
    if (chosen.isEmpty) return;

    setState(() => _busy = true);
    try {
      final res = await BankStatementImportService.commitDrafts(
        chosen,
        sourceLabel: _sourceLabel.isEmpty ? 'Banka CSV' : _sourceLabel,
      );
      unawaited(WidgetService.updateUpcoming());
      unawaited(NotificationService.syncAllScheduledAlerts());
      HapticFeedback.mediumImpact();

      await _loadAudit();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${res.addedSubscriptions} yeni abonelik ve '
            '${res.addedPayments} ödeme eklendi'
            '${res.skippedDuplicates > 0 ? ' (${res.skippedDuplicates} mevcut abonelikle birleştirildi)' : ''}.',
          ),
        ),
      );
      setState(() {
        _analysis = null;
        _selectedIndices.clear();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final analysis = _analysis;

    return Scaffold(
      appBar: AppBar(title: const Text('Banka Ekstresi Eşleştirici')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.shield_outlined, color: colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '%100 Çevrimdışı CSV Analizi',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Banka hesabınıza veya şifrenize bağlanmadan dışa aktardığınız '
                    'CSV ekstresini tarar; tekrarlayan abonelik ödemelerini güven '
                    'puanıyla taslak olarak çıkarır ve kopyaları önler.',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _pickCsvFile,
                          icon: const Icon(Icons.file_open_outlined),
                          label: const Text('CSV Seç'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _pasteCsvText,
                          icon: const Icon(Icons.content_paste),
                          label: const Text('Metin Yapıştır'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 20),
            const Center(child: CircularProgressIndicator()),
          ],
          if (analysis != null) ...[
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Chip(label: Text('Kaynak: $_sourceLabel')),
                Chip(label: Text('${analysis.totalRowsRead} satır')),
                Chip(label: Text('${analysis.expenseRowsMatched} harcama')),
                Chip(
                  label: Text('${analysis.candidates.length} abonelik adayı'),
                  backgroundColor: colorScheme.primaryContainer,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (analysis.candidates.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    'Bu ekstrede tekrarlayan veya bilinen bir abonelik '
                    'tespit edilemedi. Başlık satırında Tarih, Açıklama ve Tutar '
                    'sütunlarının bulunduğundan emin olun.',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              )
            else ...[
              ...List.generate(analysis.candidates.length, (i) {
                final draft = analysis.candidates[i];
                final cat = CategoryCatalog.byKey(draft.category);
                final sym = CurrencyConverter.symbols[draft.currency] ?? '';
                final confPct = (draft.confidence * 100).round();
                final cycleLabel =
                    Subscription.cycleLabelFor(draft.billingCycle);
                return Card(
                  child: CheckboxListTile(
                    value: _selectedIndices.contains(i),
                    onChanged: (checked) {
                      setState(() {
                        if (checked == true) {
                          _selectedIndices.add(i);
                        } else {
                          _selectedIndices.remove(i);
                        }
                      });
                    },
                    secondary: CircleAvatar(
                      backgroundColor: cat.color.withValues(alpha: 0.15),
                      child: Icon(cat.icon, color: cat.color),
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            draft.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '%$confPct',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Text(
                          '$sym${draft.price.toStringAsFixed(2)} ${draft.currency} '
                          '• $cycleLabel • ${draft.reason}',
                        ),
                        Text(
                          '${_dateFormat.format(draft.startDate)} → '
                          '${_dateFormat.format(draft.lastPaymentDate)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
                        ),
                        if (draft.isDuplicate)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'Mevcut "${draft.existingSubscriptionName}" ile eşleşti — '
                              'kopya açılmaz, yalnızca eksik ödemeler eklenir.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.orange.shade800,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed:
                    (_selectedIndices.isEmpty || _busy) ? null : _commitSelected,
                icon: const Icon(Icons.download_done),
                label: Text(
                  'Seçilenleri İçe Aktar (${_selectedIndices.length})',
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                ),
              ),
            ],
          ],
          if (_auditHistory.isNotEmpty) ...[
            const SizedBox(height: 28),
            Text(
              'Son İçe Aktarma Denetim Günlüğü',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: _auditHistory.take(8).map((entry) {
                  return ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(entry.sourceLabel),
                    subtitle: Text(
                      '${_auditDateFormat.format(entry.importedAt)} • '
                      '+${entry.addedSubscriptions} abonelik, '
                      '+${entry.addedPayments} ödeme'
                      '${entry.skippedItems > 0 ? ', ${entry.skippedItems} birleştirme' : ''}',
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CsvPasteSheet extends StatefulWidget {
  const _CsvPasteSheet();

  @override
  State<_CsvPasteSheet> createState() => _CsvPasteSheetState();
}

class _CsvPasteSheetState extends State<_CsvPasteSheet> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Banka CSV Metni Yapıştır',
                  style: Theme.of(context).textTheme.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              TextButton.icon(
                onPressed: () async {
                  final clip = await Clipboard.getData(Clipboard.kTextPlain);
                  if (clip?.text != null && mounted) {
                    _controller.text = clip!.text!;
                  }
                },
                icon: const Icon(Icons.paste, size: 18),
                label: const Text('Panodan Al'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _controller,
            maxLines: 7,
            decoration: const InputDecoration(
              hintText: 'Tarih;Açıklama;Tutar;Para Birimi\n'
                  '05.11.2026;NETFLIX.COM;-189,99;TRY\n'
                  '05.12.2026;NETFLIX.COM;-189,99;TRY',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(_controller.text),
            icon: const Icon(Icons.analytics_outlined),
            label: const Text('Ekstreyi Çözümle'),
          ),
        ],
      ),
    );
  }
}
