import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../models/payment.dart';
import '../models/subscription.dart';
import 'assistant_command_parser.dart';
import 'receipt_text_parser.dart';

/// Banka ekstresi CSV'sinden ayrıştırılan tekil harcama satırı.
class BankTransactionRow {
  final DateTime date;
  final String rawDescription;
  final String merchantName;
  final String merchantKey;
  final double amount;
  final String currency;

  const BankTransactionRow({
    required this.date,
    required this.rawDescription,
    required this.merchantName,
    required this.merchantKey,
    required this.amount,
    required this.currency,
  });
}

/// Tekrarlayan ödeme veya bilinen abonelik eşleşmesinden türetilen taslak.
class BankSubscriptionDraft {
  final String name;
  final String merchantKey;
  final double price;
  final String currency;
  final String billingCycle; // 'monthly' | 'yearly'
  final String category;
  final DateTime startDate;
  final DateTime lastPaymentDate;
  final List<BankTransactionRow> matchedTransactions;
  final double confidence; // 0.0 .. 1.0
  final String reason;
  final int? existingSubscriptionId;
  final String? existingSubscriptionName;

  const BankSubscriptionDraft({
    required this.name,
    required this.merchantKey,
    required this.price,
    required this.currency,
    required this.billingCycle,
    required this.category,
    required this.startDate,
    required this.lastPaymentDate,
    required this.matchedTransactions,
    required this.confidence,
    required this.reason,
    this.existingSubscriptionId,
    this.existingSubscriptionName,
  });

  bool get isDuplicate => existingSubscriptionId != null;
}

/// Banka ekstresi CSV çözümleme özeti.
class BankStatementAnalysisResult {
  final int totalRowsRead;
  final int expenseRowsMatched;
  final List<BankSubscriptionDraft> candidates;

  const BankStatementAnalysisResult({
    required this.totalRowsRead,
    required this.expenseRowsMatched,
    required this.candidates,
  });
}

/// Seçilen taslakların veritabanına aktarılma sonucu.
class BankImportCommitResult {
  final int addedSubscriptions;
  final int addedPayments;
  final int skippedDuplicates;

  const BankImportCommitResult({
    required this.addedSubscriptions,
    required this.addedPayments,
    required this.skippedDuplicates,
  });
}

/// İçe aktarma denetim günlüğü kaydı.
class ImportAuditEntry {
  final String sourceType;
  final String sourceLabel;
  final DateTime importedAt;
  final int addedSubscriptions;
  final int addedPayments;
  final int skippedItems;

  const ImportAuditEntry({
    required this.sourceType,
    required this.sourceLabel,
    required this.importedAt,
    required this.addedSubscriptions,
    required this.addedPayments,
    required this.skippedItems,
  });

  Map<String, dynamic> toMap() => {
        'source_type': sourceType,
        'source_label': sourceLabel,
        'imported_at': importedAt.toIso8601String(),
        'added_subscriptions': addedSubscriptions,
        'added_payments': addedPayments,
        'skipped_items': skippedItems,
      };

  factory ImportAuditEntry.fromMap(Map<String, dynamic> map) =>
      ImportAuditEntry(
        sourceType: (map['source_type'] as String?) ?? 'bank_csv',
        sourceLabel: (map['source_label'] as String?) ?? '',
        importedAt: DateTime.tryParse(
              (map['imported_at'] as String?) ?? '',
            ) ??
            DateTime.now(),
        addedSubscriptions: (map['added_subscriptions'] as num?)?.toInt() ?? 0,
        addedPayments: (map['added_payments'] as num?)?.toInt() ?? 0,
        skippedItems: (map['skipped_items'] as num?)?.toInt() ?? 0,
      );
}

class _RawExpenseRecord {
  final DateTime date;
  final String description;
  final double signedOrUnsignedAmount;
  final bool fromDebitColumn;
  final String currency;

  const _RawExpenseRecord({
    required this.date,
    required this.description,
    required this.signedOrUnsignedAmount,
    required this.fromDebitColumn,
    required this.currency,
  });
}

/// Çevrimdışı banka ekstresi CSV eşleştiricisi ve içe aktarma denetim servisi.
class BankStatementImportService {
  BankStatementImportService._();

  static const String _prefAuditHistory = 'import_audit_history_v1';
  static const int _maxAuditEntries = 30;

  /// Kullanıcının cihazından bir banka ekstresi CSV dosyası seçip okur.
  static Future<({String fileName, String content})?> pickStatementCsv() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'txt'],
    );
    final file = result?.files.single;
    final path = file?.path;
    if (path == null) return null;
    final content = await File(path).readAsString();
    return (fileName: file?.name ?? 'ekstre.csv', content: content);
  }

  /// CSV metnini ayrıştırıp tekrar eden abonelik adaylarını ve mevcut
  /// aboneliklerle olası çakışmaları hesaplar.
  static BankStatementAnalysisResult analyzeCsv(
    String rawCsv, {
    List<Subscription> existingSubscriptions = const [],
    String defaultCurrency = 'TRY',
  }) {
    final cleanCsv = rawCsv.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n');
    final lines = cleanCsv
        .split('\n')
        .map((l) => l.trimRight())
        .where((l) => l.trim().isNotEmpty)
        .toList();
    if (lines.length < 2) {
      return const BankStatementAnalysisResult(
        totalRowsRead: 0,
        expenseRowsMatched: 0,
        candidates: [],
      );
    }

    final headerInfo = _locateHeader(lines);
    if (headerInfo == null) {
      return BankStatementAnalysisResult(
        totalRowsRead: lines.length,
        expenseRowsMatched: 0,
        candidates: const [],
      );
    }

    final delimiter = headerInfo.delimiter;
    final headers = _splitCsvLine(lines[headerInfo.lineIndex], delimiter)
        .map((h) => AssistantCommandParser.foldAscii(h))
        .toList();

    final dateCol = _findColumn(headers, [
      'islem tarihi',
      'tarih',
      'valor',
      'transaction date',
      'posting date',
      'date',
    ]);
    final descCol = _findColumn(headers, [
      'islem aciklamasi',
      'aciklama',
      'uye isyeri',
      'detay',
      'description',
      'merchant',
      'narrative',
      'memo',
    ]);
    final amountCol = _findColumn(headers, [
      'islem tutari',
      'tutar',
      'miktar',
      'amount',
      'value',
    ]);
    final debitCol = _findColumn(headers, ['borc', 'debit', 'harcama', 'cikis']);
    final currencyCol = _findColumn(headers, [
      'para birimi',
      'doviz',
      'birim',
      'currency',
      'ccy',
    ]);

    if (dateCol == null || descCol == null || (amountCol == null && debitCol == null)) {
      return BankStatementAnalysisResult(
        totalRowsRead: lines.length - headerInfo.lineIndex - 1,
        expenseRowsMatched: 0,
        candidates: const [],
      );
    }

    final dataLines = lines.skip(headerInfo.lineIndex + 1).toList();
    final rawRecords = <_RawExpenseRecord>[];

    for (final line in dataLines) {
      final cells = _splitCsvLine(line, delimiter);
      String cell(int? idx) =>
          (idx == null || idx >= cells.length) ? '' : cells[idx].trim();

      final dateStr = cell(dateCol);
      final desc = cell(descCol);
      if (dateStr.isEmpty || desc.isEmpty) continue;

      final parsedDate = ReceiptTextParser.parseFlexibleDate(dateStr);
      if (parsedDate == null) continue;

      double? amount;
      var fromDebit = false;
      String rawAmountField = '';
      if (debitCol != null && cell(debitCol).isNotEmpty) {
        rawAmountField = cell(debitCol);
        amount = ReceiptTextParser.parseFlexibleNumber(rawAmountField);
        fromDebit = true;
      } else if (amountCol != null) {
        rawAmountField = cell(amountCol);
        amount = ReceiptTextParser.parseFlexibleNumber(rawAmountField);
      }
      if (amount == null || amount == 0) continue;

      final currText = '${cell(currencyCol)} $rawAmountField $desc';
      final currency =
          ReceiptTextParser.detectCurrency(currText) ?? defaultCurrency;

      rawRecords.add(_RawExpenseRecord(
        date: parsedDate,
        description: desc,
        signedOrUnsignedAmount: amount,
        fromDebitColumn: fromDebit,
        currency: currency,
      ));
    }

    // Tek tutar sütunu varsa ve negatif tutarlar bulunuyorsa yalnızca harcamaları
    // (negatif değerler) al; gelir/iade satırlarını ele.
    final hasNegativeUnified = rawRecords.any(
      (r) => !r.fromDebitColumn && r.signedOrUnsignedAmount < 0,
    );

    final expenseRows = <BankTransactionRow>[];
    for (final rec in rawRecords) {
      if (rec.fromDebitColumn) {
        if (rec.signedOrUnsignedAmount <= 0) continue;
      } else if (hasNegativeUnified && rec.signedOrUnsignedAmount >= 0) {
        continue;
      } else if (!hasNegativeUnified && rec.signedOrUnsignedAmount <= 0) {
        continue;
      }

      if (_isNonSubscriptionTransfer(rec.description)) continue;

      final merchantName = ReceiptTextParser.normalizeMerchant(rec.description);
      final key = ReceiptTextParser.canonicalMerchantKey(rec.description);
      if (merchantName.isEmpty || key.isEmpty) continue;

      expenseRows.add(BankTransactionRow(
        date: rec.date,
        rawDescription: rec.description,
        merchantName: merchantName,
        merchantKey: key,
        amount: rec.signedOrUnsignedAmount.abs(),
        currency: rec.currency,
      ));
    }

    final grouped = <String, List<BankTransactionRow>>{};
    for (final row in expenseRows) {
      grouped.putIfAbsent('${row.merchantKey}|${row.currency}', () => []).add(row);
    }

    final candidates = <BankSubscriptionDraft>[];
    for (final entry in grouped.entries) {
      final rows = [...entry.value]..sort((a, b) => a.date.compareTo(b.date));
      final sample = rows.last;
      final isKnownBrand =
          ReceiptTextParser.matchTemplate(sample.merchantName) != null ||
              ReceiptTextParser.parse(sample.rawDescription).confidence >= 0.8;

      final distinctDates = <DateTime>[];
      for (final r in rows) {
        final d = DateTime(r.date.year, r.date.month, r.date.day);
        if (distinctDates.isEmpty || distinctDates.last != d) {
          distinctDates.add(d);
        }
      }

      String? billingCycle;
      double confidence = 0.0;
      String reason = '';

      if (distinctDates.length >= 2) {
        final deltas = <int>[];
        for (var i = 1; i < distinctDates.length; i++) {
          deltas.add(distinctDates[i].difference(distinctDates[i - 1]).inDays);
        }
        final weeklyHits = deltas.where((d) => d >= 5 && d <= 9).length;
        final monthlyHits = deltas.where((d) => d >= 20 && d <= 40).length;
        final biMonthlyHits = deltas.where((d) => d >= 55 && d <= 65).length;
        final quarterlyHits = deltas.where((d) => d >= 80 && d <= 102).length;
        final semiannualHits = deltas.where((d) => d >= 170 && d <= 195).length;
        final yearlyHits = deltas.where((d) => d >= 330 && d <= 395).length;

        final consistentPrice = _isConsistentAmount(rows);

        if (yearlyHits > 0 && yearlyHits >= monthlyHits) {
          billingCycle = 'yearly';
          confidence = 0.82 + (consistentPrice ? 0.08 : 0) + (isKnownBrand ? 0.06 : 0);
          reason = '${rows.length} yıllık tekrar tespit edildi';
        } else if (semiannualHits > 0 && semiannualHits >= monthlyHits) {
          billingCycle = 'semiannual';
          confidence = 0.80 + (consistentPrice ? 0.08 : 0) + (isKnownBrand ? 0.05 : 0);
          reason = '${rows.length} altı aylık tekrar tespit edildi';
        } else if (quarterlyHits > 0 && quarterlyHits >= monthlyHits) {
          billingCycle = 'quarterly';
          confidence = 0.79 + (consistentPrice ? 0.08 : 0) + (isKnownBrand ? 0.05 : 0);
          reason = '${rows.length} üç aylık tekrar tespit edildi';
        } else if (weeklyHits > 0 && weeklyHits >= monthlyHits) {
          billingCycle = 'weekly';
          confidence = 0.78 +
              (rows.length >= 3 ? 0.08 : 0) +
              (consistentPrice ? 0.07 : 0) +
              (isKnownBrand ? 0.05 : 0);
          reason = '${rows.length} haftalık düzenli çekim tespit edildi';
        } else if (monthlyHits > 0 || biMonthlyHits > 0) {
          billingCycle = 'monthly';
          confidence = 0.78 +
              (rows.length >= 3 ? 0.08 : 0) +
              (consistentPrice ? 0.07 : 0) +
              (isKnownBrand ? 0.05 : 0);
          reason = '${rows.length} aylık düzenli çekim tespit edildi';
        } else if (isKnownBrand) {
          billingCycle = 'monthly';
          confidence = 0.70;
          reason = 'Bilinen abonelik servisi (${rows.length} işlem)';
        }
      } else if (isKnownBrand) {
        final receiptParsed = ReceiptTextParser.parse(sample.rawDescription);
        billingCycle = receiptParsed.billingCycle;
        confidence = 0.64;
        reason = 'Bilinen abonelik servisi (tek işlem)';
      }

      if (billingCycle == null || confidence < 0.55) continue;
      if (confidence > 0.99) confidence = 0.99;

      final existingMatch = _findExistingMatch(
        existingSubscriptions,
        sample.merchantName,
        sample.merchantKey,
      );

      final parsedDraft = ReceiptTextParser.parse(sample.rawDescription);
      candidates.add(BankSubscriptionDraft(
        name: sample.merchantName,
        merchantKey: sample.merchantKey,
        price: sample.amount,
        currency: sample.currency,
        billingCycle: billingCycle,
        category: parsedDraft.category,
        startDate: rows.first.date,
        lastPaymentDate: rows.last.date,
        matchedTransactions: rows,
        confidence: confidence,
        reason: reason,
        existingSubscriptionId: existingMatch?.id,
        existingSubscriptionName: existingMatch?.name,
      ));
    }

    candidates.sort((a, b) {
      final byConf = b.confidence.compareTo(a.confidence);
      if (byConf != 0) return byConf;
      return b.price.compareTo(a.price);
    });

    return BankStatementAnalysisResult(
      totalRowsRead: dataLines.length,
      expenseRowsMatched: expenseRows.length,
      candidates: candidates,
    );
  }

  /// Kullanıcının onayladığı taslakları ve işlem geçmişlerini yerel SQLite
  /// veritabanına kaydeder; var olan aboneliklerde tekrar oluşturmadan yalnızca
  /// eksik ödemeleri ekler ve denetim günlüğüne yazar.
  static Future<BankImportCommitResult> commitDrafts(
    List<BankSubscriptionDraft> selectedDrafts, {
    String sourceLabel = 'Banka CSV Ekstresi',
  }) async {
    final db = AppDatabase.instance;
    final existingSubs = await db.getSubscriptions();
    final existingPayments = await db.getAllPayments();
    final paymentKeys = {
      for (final p in existingPayments)
        '${p.subscriptionId}|${p.amount.toStringAsFixed(2)}|'
            '${p.paidAt.year}-${p.paidAt.month}-${p.paidAt.day}',
    };

    var addedSubs = 0;
    var addedPayments = 0;
    var skippedDupes = 0;

    for (final draft in selectedDrafts) {
      var targetSubId = draft.existingSubscriptionId;
      if (targetSubId == null) {
        final liveMatch = _findExistingMatch(
          existingSubs,
          draft.name,
          draft.merchantKey,
        );
        targetSubId = liveMatch?.id;
      }

      if (targetSubId == null) {
        final created = Subscription(
          name: draft.name,
          price: draft.price,
          currency: draft.currency,
          billingCycle: draft.billingCycle,
          startDate: draft.startDate,
          category: draft.category,
        );
        targetSubId = await db.insertSubscription(created);
        existingSubs.add(Subscription(
          id: targetSubId,
          name: created.name,
          price: created.price,
          currency: created.currency,
          billingCycle: created.billingCycle,
          startDate: created.startDate,
          category: created.category,
        ));
        addedSubs++;
      } else {
        skippedDupes++;
      }

      for (final tx in draft.matchedTransactions) {
        final pKey = '$targetSubId|${tx.amount.toStringAsFixed(2)}|'
            '${tx.date.year}-${tx.date.month}-${tx.date.day}';
        if (paymentKeys.contains(pKey)) continue;
        await db.insertPayment(Payment(
          subscriptionId: targetSubId,
          amount: tx.amount,
          currency: tx.currency,
          paidAt: tx.date,
          note: 'Banka ekstresinden ($sourceLabel)',
        ));
        paymentKeys.add(pKey);
        addedPayments++;
      }
    }

    await recordAudit(ImportAuditEntry(
      sourceType: 'bank_csv',
      sourceLabel: sourceLabel,
      importedAt: DateTime.now(),
      addedSubscriptions: addedSubs,
      addedPayments: addedPayments,
      skippedItems: skippedDupes,
    ));

    return BankImportCommitResult(
      addedSubscriptions: addedSubs,
      addedPayments: addedPayments,
      skippedDuplicates: skippedDupes,
    );
  }

  /// İçe aktarma kaynağını ve sonucunu denetim günlüğüne kaydeder.
  static Future<void> recordAudit(ImportAuditEntry entry) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = await getAuditHistory();
      final updated = [entry, ...current].take(_maxAuditEntries).toList();
      await prefs.setString(
        _prefAuditHistory,
        jsonEncode(updated.map((e) => e.toMap()).toList()),
      );
    } catch (_) {
      // SharedPreferences hazır olmayan izole birim testlerinde sessizce geç.
    }
  }

  static Future<List<ImportAuditEntry>> getAuditHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefAuditHistory);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => ImportAuditEntry.fromMap(m.cast<String, dynamic>()))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Subscription? _findExistingMatch(
    List<Subscription> existing,
    String merchantName,
    String merchantKey,
  ) {
    final direct = AssistantCommandParser.findBestSubscriptionMatch(
      existing,
      merchantName,
    );
    if (direct != null) return direct;
    for (final s in existing) {
      if (ReceiptTextParser.canonicalMerchantKey(s.name) == merchantKey) {
        return s;
      }
    }
    return null;
  }

  static bool _isConsistentAmount(List<BankTransactionRow> rows) {
    if (rows.length < 2) return true;
    final avg =
        rows.fold<double>(0, (s, r) => s + r.amount) / rows.length;
    if (avg <= 0) return false;
    return rows.every((r) => (r.amount - avg).abs() / avg <= 0.25);
  }

  static bool _isNonSubscriptionTransfer(String description) {
    final ascii = AssistantCommandParser.foldAscii(description);
    return RegExp(
      r'\b(havale|eft|fast\s+gonderim|atm\s+para\s+cekme|nakit\s+cekme|maas\s+odemesi|kredi\s+karti\s+odeme)\b',
    ).hasMatch(ascii);
  }

  static ({int lineIndex, String delimiter})? _locateHeader(
    List<String> lines,
  ) {
    final scanLimit = lines.length < 15 ? lines.length : 15;
    for (var i = 0; i < scanLimit; i++) {
      final line = lines[i];
      for (final delim in [';', ',', '\t']) {
        final cells = _splitCsvLine(line, delim)
            .map((c) => AssistantCommandParser.foldAscii(c))
            .toList();
        if (cells.length < 3) continue;
        final hasDate = cells.any((c) => c.contains('tarih') || c.contains('date'));
        final hasAmount = cells.any((c) =>
            c.contains('tutar') ||
            c.contains('borc') ||
            c.contains('amount') ||
            c.contains('debit'));
        final hasDesc = cells.any((c) =>
            c.contains('aciklama') ||
            c.contains('isyeri') ||
            c.contains('detay') ||
            c.contains('description') ||
            c.contains('merchant'));
        if (hasDate && hasAmount && hasDesc) {
          return (lineIndex: i, delimiter: delim);
        }
      }
    }
    return null;
  }

  static int? _findColumn(List<String> headers, List<String> candidates) {
    for (final cand in candidates) {
      for (var i = 0; i < headers.length; i++) {
        if (headers[i] == cand) return i;
      }
    }
    for (final cand in candidates) {
      for (var i = 0; i < headers.length; i++) {
        if (headers[i].contains(cand)) return i;
      }
    }
    return null;
  }

  static List<String> _splitCsvLine(String line, String delimiter) {
    final result = <String>[];
    final buf = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            buf.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buf.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == delimiter) {
        result.add(buf.toString());
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    result.add(buf.toString());
    return result;
  }
}
