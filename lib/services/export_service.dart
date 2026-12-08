import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/app_database.dart';
import '../models/categories.dart';
import '../models/payment.dart';
import '../models/price_history.dart';
import '../models/subscription.dart';
import 'category_budget_service.dart';

/// CSV / JSON yedek ve ICS takvim dışa aktarma + geri yükleme.
///
/// Dosya yazma/paylaşma kısmı plugin kullanır; CSV/JSON/ICS üreten ve
/// ayrıştıran fonksiyonlar saftır ve birim testlerinde doğrudan çağrılabilir.
class ExportService {
  // ---------- Yardımcılar ----------

  static String _escapeCsv(String field) {
    if (field.contains(',') || field.contains('"') || field.contains('\n')) {
      return '"${field.replaceAll('"', '""')}"';
    }
    return field;
  }

  static String _dateOnly(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String _icsDate(DateTime d) =>
      '${d.year}${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}';

  static String _icsStamp(DateTime d) {
    final utc = d.toUtc();
    return '${utc.year}${utc.month.toString().padLeft(2, '0')}'
        '${utc.day.toString().padLeft(2, '0')}'
        'T${utc.hour.toString().padLeft(2, '0')}'
        '${utc.minute.toString().padLeft(2, '0')}'
        '${utc.second.toString().padLeft(2, '0')}Z';
  }

  static String _escapeIcs(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll(';', '\\;')
      .replaceAll(',', '\\,');

  // ---------- CSV ----------

  /// Tüm abonelikleri (iptal edilenler dahil) CSV satırına dönüştürür.
  static Future<String> buildCsv(List<Subscription> subscriptions) async {
    final buffer = StringBuffer();
    buffer.writeln(
      'id,name,price,currency,billing_cycle,start_date,status,category,'
      'trial_end_date,reminder_days,next_renewal_date,days_until_renewal,'
      'monthly_equivalent,custom_cycle_days,split_count,payment_method,'
      'notes,cancel_url,review_interval_days,last_reviewed_at',
    );
    for (final s in subscriptions) {
      buffer.writeln([
        s.id ?? '',
        s.name,
        s.price,
        s.currency,
        s.billingCycle,
        _dateOnly(s.startDate),
        s.status,
        s.category,
        s.trialEndDate == null ? '' : _dateOnly(s.trialEndDate!),
        s.reminderDays,
        _dateOnly(s.nextRenewalDate),
        s.daysUntilRenewal,
        s.monthlyEquivalent,
        s.customCycleDays ?? '',
        s.effectiveSplitCount,
        s.paymentMethod ?? '',
        s.notes ?? '',
        s.cancelUrl ?? '',
        s.reviewIntervalDays ?? '',
        s.lastReviewedAt == null ? '' : s.lastReviewedAt!.toIso8601String(),
      ].map((e) => _escapeCsv(e.toString())).join(','));
    }
    return buffer.toString();
  }

  /// CSV'yi uygulama klasörüne yazar ve paylaşım menüsünü açar.
  static Future<void> exportCsvAndShare() async {
    final subscriptions = await AppDatabase.instance.getSubscriptions();
    final payments = await AppDatabase.instance.getAllPayments();
    final subNames = <int, String>{
      for (final s in subscriptions)
        if (s.id != null) s.id!: s.name,
    };
    final csv = await buildCsv(subscriptions);
    final paymentsCsv = await buildPaymentsCsv(payments, subNames);

    final dir = await getApplicationDocumentsDirectory();
    final subFile = File('${dir.path}/abonelikler.csv');
    await subFile.writeAsString(csv, flush: true);
    final payFile = File('${dir.path}/odemeler.csv');
    await payFile.writeAsString(paymentsCsv, flush: true);

    await Share.shareXFiles(
      [
        XFile(subFile.path, mimeType: 'text/csv'),
        XFile(payFile.path, mimeType: 'text/csv'),
      ],
      subject: 'Abonelik Verileri (CSV)',
    );
  }

  /// Ödeme geçmişini CSV'ye dönüştürür. Abonelik adı kimliği yerine
  /// okunabilir olması için yazılır.
  static Future<String> buildPaymentsCsv(
    List<Payment> payments,
    Map<int, String> subscriptionNames,
  ) async {
    final buffer = StringBuffer();
    buffer.writeln('subscription_name,amount,currency,paid_at,note');
    for (final p in payments) {
      buffer.writeln([
        subscriptionNames[p.subscriptionId] ?? '',
        p.amount,
        p.currency,
        p.paidAt.toIso8601String(),
        p.note ?? '',
      ].map((e) => _escapeCsv(e.toString())).join(','));
    }
    return buffer.toString();
  }

  /// CSV satırını tırnak/kaçış kurallarını dikkate alarak parçalar.
  static List<String> _parseCsvLine(String line) {
    final result = <String>[];
    final buffer = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final c = line[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < line.length && line[i + 1] == '"') {
            buffer.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          buffer.write(c);
        }
      } else if (c == '"') {
        inQuotes = true;
      } else if (c == ',') {
        result.add(buffer.toString());
        buffer.clear();
      } else {
        buffer.write(c);
      }
    }
    result.add(buffer.toString());
    return result;
  }

  static List<String> _nonEmptyLines(String csv) =>
      csv.split('\n').where((l) => l.trim().isNotEmpty).toList();

  /// Abonelik CSV satırlarını çözer. İlk satır başlık kabul edilir;
  /// bilinmeyen sütunlar yoksayılır, türetilmiş alanlar atlanır.
  static List<Subscription> _parseSubscriptionRows(List<String> lines) {
    final header = _parseCsvLine(lines.first);
    final idx = <String, int>{
      for (var i = 0; i < header.length; i++) header[i].trim(): i,
    };
    int? at(String name) => idx[name];

    final result = <Subscription>[];
    for (final line in lines.skip(1)) {
      final cells = _parseCsvLine(line);
      String cell(String name, [String fallback = '']) {
        final i = at(name);
        if (i == null || i >= cells.length) return fallback;
        return cells[i].trim();
      }

      final name = cell('name');
      final price = double.tryParse(cell('price').replaceAll(',', '.'));
      final currency = cell('currency');
      if (name.isEmpty || price == null || price <= 0) continue;

      final startDate = DateTime.tryParse(cell('start_date'));
      if (startDate == null) continue;

      final trialDate = DateTime.tryParse(cell('trial_end_date'));
      final customCycleDays = int.tryParse(cell('custom_cycle_days'));
      final splitCount = int.tryParse(cell('split_count', '1')) ?? 1;
      final reviewInterval = int.tryParse(cell('review_interval_days'));
      final lastReviewed = DateTime.tryParse(cell('last_reviewed_at'));
      result.add(Subscription(
        name: name,
        price: price,
        currency: currency.isEmpty ? 'TRY' : currency,
        billingCycle: Subscription.normalizeCycle(cell('billing_cycle', 'monthly')),
        startDate: startDate,
        status: cell('status', Subscription.active) == Subscription.cancelled
            ? Subscription.cancelled
            : Subscription.active,
        category: cell('category', 'other'),
        trialEndDate: trialDate,
        reminderDays:
            int.tryParse(cell('reminder_days', '3')) ?? Subscription.defaultReminderDays,
        customCycleDays: (customCycleDays != null && customCycleDays > 0)
            ? customCycleDays
            : null,
        splitCount: splitCount < 1 ? 1 : splitCount,
        paymentMethod:
            cell('payment_method').isEmpty ? null : cell('payment_method'),
        notes: cell('notes').isEmpty ? null : cell('notes'),
        cancelUrl: cell('cancel_url').isEmpty ? null : cell('cancel_url'),
        reviewIntervalDays: (reviewInterval != null && reviewInterval > 0)
            ? reviewInterval
            : null,
        lastReviewedAt: lastReviewed,
      ));
    }
    return result;
  }

  /// Ödeme CSV satırlarını çözer.
  static List<PaymentDraft> _parsePaymentRows(List<String> lines) {
    final header = _parseCsvLine(lines.first);
    final idx = <String, int>{
      for (var i = 0; i < header.length; i++) header[i].trim(): i,
    };
    int? at(String name) => idx[name];

    final result = <PaymentDraft>[];
    for (final line in lines.skip(1)) {
      final cells = _parseCsvLine(line);
      String cell(String name, [String fallback = '']) {
        final i = at(name);
        if (i == null || i >= cells.length) return fallback;
        return cells[i].trim();
      }

      final name = cell('subscription_name');
      final amount = double.tryParse(cell('amount').replaceAll(',', '.'));
      final paidAt = DateTime.tryParse(cell('paid_at'));
      if (name.isEmpty || amount == null || amount <= 0 || paidAt == null) {
        continue;
      }
      result.add(PaymentDraft(
        subscriptionName: name,
        amount: amount,
        currency: cell('currency', 'TRY'),
        paidAt: paidAt,
        note: cell('note').isEmpty ? null : cell('note'),
      ));
    }
    return result;
  }

  /// CSV içeriğini çözer. Başlığa bakarak abonelik veya ödeme dosyası
  /// olduğunu anlar.
  static ParsedCsvData parseCsv(String csv) {
    final lines = _nonEmptyLines(csv);
    if (lines.isEmpty) return const ParsedCsvData();
    final header = _parseCsvLine(lines.first);
    if (header.contains('paid_at')) {
      return ParsedCsvData(payments: _parsePaymentRows(lines));
    }
    if (header.contains('price') && header.contains('billing_cycle')) {
      return ParsedCsvData(subscriptions: _parseSubscriptionRows(lines));
    }
    return const ParsedCsvData();
  }

  /// Kullanıcının seçtiği CSV dosyasını okur ve çözer.
  static Future<ParsedCsvData?> pickCsvFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    return parseCsv(await File(path).readAsString());
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Çözümlenmiş CSV verisini veritabanına içe aktarır. Aynı ada ve
  /// fatura döngüsüne sahip abonelikler tekrar eklenmez; adı eşleşmeyen
  /// ödemeler atlanır.
  static Future<CsvImportResult> importCsvData(ParsedCsvData data) async {
    final db = AppDatabase.instance;
    final existing = await db.getSubscriptions();
    final existingPayments = await db.getAllPayments();
    final paymentKeys = {
      for (final p in existingPayments)
        '${p.subscriptionId}|${p.amount.toStringAsFixed(2)}|'
            '${p.paidAt.year}-${p.paidAt.month}-${p.paidAt.day}',
    };

    var addedSubs = 0, skippedSubs = 0, addedPayments = 0, skippedPayments = 0;
    final idByName = <String, int>{
      for (final s in existing) s.name.trim().toLowerCase(): s.id!,
    };

    for (final s in data.subscriptions) {
      final key = s.name.trim().toLowerCase();
      final exists = existing.any((e) =>
          e.name.trim().toLowerCase() == key &&
          e.billingCycle == s.billingCycle &&
          _sameDay(e.startDate, s.startDate));
      if (exists) {
        skippedSubs++;
        continue;
      }
      final newId = await db.insertSubscription(s);
      idByName[key] = newId;
      addedSubs++;
    }

    for (final p in data.payments) {
      final id = idByName[p.subscriptionName.trim().toLowerCase()];
      if (id == null) {
        skippedPayments++;
        continue;
      }
      final key = '$id|${p.amount.toStringAsFixed(2)}|'
          '${p.paidAt.year}-${p.paidAt.month}-${p.paidAt.day}';
      if (paymentKeys.contains(key)) {
        skippedPayments++;
        continue;
      }
      await db.insertPayment(Payment(
        subscriptionId: id,
        amount: p.amount,
        currency: p.currency,
        paidAt: p.paidAt,
        note: p.note,
      ));
      paymentKeys.add(key);
      addedPayments++;
    }

    return CsvImportResult(
      addedSubscriptions: addedSubs,
      skippedSubscriptions: skippedSubs,
      addedPayments: addedPayments,
      skippedPayments: skippedPayments,
    );
  }

  // ---------- JSON yedekleme ----------

  /// Tüm veriyi (abonelikler + ödemeler + fiyat geçmişi + özel kategoriler + kategori bütçeleri) JSON olarak oluşturur.
  static Future<String> buildBackupJson() async {
    final subscriptions = await AppDatabase.instance.getSubscriptions();
    final payments = await AppDatabase.instance.getAllPayments();
    final priceHistory = await AppDatabase.instance.getAllPriceHistory();
    final customCategories = CategoryCatalog.custom;
    final categoryBudgets = await CategoryBudgetService.loadAll();
    return jsonEncode({
      'app': 'subscription_manager',
      'version': 2,
      'exported_at': DateTime.now().toIso8601String(),
      'subscriptions': subscriptions.map((s) => s.toMap()).toList(),
      'payments': payments.map((p) => p.toMap()).toList(),
      'price_history': priceHistory.map((h) => h.toMap()).toList(),
      if (customCategories.isNotEmpty)
        'custom_categories': customCategories.map((c) => c.toMap()).toList(),
      if (categoryBudgets.isNotEmpty) 'category_budgets': categoryBudgets,
    });
  }

  /// Yedek JSON'u çözümler. v1 (fiyat geçmişi olmayan) ve v2 yedeklerle uyumludur.
  static BackupData parseBackupJson(String jsonString) {
    final decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Geçersiz yedek dosyası');
    }
    final subscriptions = <Subscription>[];
    for (final item in decoded['subscriptions'] as List<dynamic>? ?? const []) {
      if (item is! Map) continue;
      subscriptions.add(
        Subscription.fromMap(item.cast<String, dynamic>()),
      );
    }
    final payments = <Payment>[];
    for (final item in decoded['payments'] as List<dynamic>? ?? const []) {
      if (item is! Map) continue;
      payments.add(Payment.fromMap(item.cast<String, dynamic>()));
    }
    final priceHistory = <PriceHistory>[];
    for (final item in decoded['price_history'] as List<dynamic>? ?? const []) {
      if (item is! Map) continue;
      priceHistory.add(PriceHistory.fromMap(item.cast<String, dynamic>()));
    }
    final customCategories = <CategoryInfo>[];
    for (final item
        in decoded['custom_categories'] as List<dynamic>? ?? const []) {
      if (item is! Map) continue;
      final cat = CategoryInfo.fromMap(item.cast<String, dynamic>());
      if (cat.key.isNotEmpty && cat.label.trim().isNotEmpty) {
        customCategories.add(cat);
      }
    }
    final categoryBudgets = <String, double>{};
    final rawBudgets = decoded['category_budgets'];
    if (rawBudgets is Map) {
      rawBudgets.forEach((k, v) {
        final key = k.toString().trim();
        final limit = v is num ? v.toDouble() : double.tryParse('$v');
        if (key.isNotEmpty && limit != null && limit.isFinite && limit > 0) {
          categoryBudgets[key] = limit;
        }
      });
    }
    return BackupData(
      subscriptions: subscriptions,
      payments: payments,
      priceHistory: priceHistory,
      customCategories: customCategories,
      categoryBudgets: categoryBudgets,
    );
  }

  static const String encryptedFormatId = 'abonelik_enc_v1';
  static const int _pbkdf2Iterations = 100000;

  static bool isEncryptedBackupPayload(String raw) {
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map && decoded['format'] == encryptedFormatId;
    } catch (_) {
      return false;
    }
  }

  /// Düz JSON yedeğini PBKDF2-HMAC-SHA256 + AES-256-GCM ile şifreler.
  /// Aynı zarf biçimi Web PWA (`crypto.subtle`) ile %100 uyumludur.
  static Future<String> encryptBackupJson(
    String plainJson,
    String password,
  ) async {
    if (password.isEmpty) {
      throw ArgumentError('Yedek şifreleme parolası boş olamaz.');
    }
    final rng = Random.secure();
    final salt = List<int>.generate(16, (_) => rng.nextInt(256));
    final nonce = List<int>.generate(12, (_) => rng.nextInt(256));
    final kdf = Pbkdf2.hmacSha256(
      iterations: _pbkdf2Iterations,
      bits: 256,
    );
    final secretKey = await kdf.deriveKeyFromPassword(
      password: password,
      nonce: salt,
    );
    final aesGcm = AesGcm.with256bits();
    final box = await aesGcm.encrypt(
      utf8.encode(plainJson),
      secretKey: secretKey,
      nonce: nonce,
    );
    return jsonEncode({
      'format': encryptedFormatId,
      'kdf': 'PBKDF2-HMAC-SHA256',
      'iterations': _pbkdf2Iterations,
      'cipher': 'AES-256-GCM',
      'salt': base64Encode(salt),
      'nonce': base64Encode(box.nonce),
      'ciphertext': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
  }

  /// Şifreli `.json.enc` zarfını verilen parolayla çözer.
  static Future<String> decryptBackupJson(
    String encryptedPayload,
    String password,
  ) async {
    if (password.isEmpty) {
      throw const FormatException('Şifreli yedek için parola gereklidir.');
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(encryptedPayload);
    } catch (_) {
      throw const FormatException('Şifreli yedek dosyası okunamadı.');
    }
    if (decoded is! Map || decoded['format'] != encryptedFormatId) {
      throw const FormatException('Desteklenmeyen şifreli yedek biçimi.');
    }
    try {
      final iterations = (decoded['iterations'] as num?)?.toInt() ?? _pbkdf2Iterations;
      if (iterations < 1000 || iterations > 2000000) {
        throw const FormatException('Geçersiz KDF parametreleri.');
      }
      final salt = base64Decode(decoded['salt'] as String);
      final nonce = base64Decode(decoded['nonce'] as String);
      final cipherText = base64Decode(decoded['ciphertext'] as String);
      final macBytes = base64Decode(decoded['mac'] as String);

      final kdf = Pbkdf2.hmacSha256(iterations: iterations, bits: 256);
      final secretKey = await kdf.deriveKeyFromPassword(
        password: password,
        nonce: salt,
      );
      final aesGcm = AesGcm.with256bits();
      final clearBytes = await aesGcm.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(macBytes)),
        secretKey: secretKey,
      );
      return utf8.decode(clearBytes);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Parola hatalı veya şifreli yedek dosyası bozuk.');
    }
  }

  /// Parola korumalı `.json.enc` yedek dosyasını oluşturup paylaşır.
  static Future<void> exportEncryptedBackupAndShare(String password) async {
    final plain = await buildBackupJson();
    final encrypted = await encryptBackupJson(plain, password);

    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/abonelikler_yedek.json.enc');
    await file.writeAsString(encrypted, flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/octet-stream')],
      subject: 'Abonelik Yöneticisi Şifreli Yedeği (.json.enc)',
    );
  }

  /// Kullanıcının seçtiği JSON veya `.json.enc` dosya içeriğini ham metin olarak okur.
  static Future<String?> pickRawBackupContent() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json', 'enc'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    return File(path).readAsString();
  }

  /// Yedek dosyasını paylaşım menüsüyle verir.
  static Future<void> exportBackupAndShare() async {
    final json = await buildBackupJson();

    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/abonelikler_yedek.json');
    await file.writeAsString(json, flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/json')],
      subject: 'Abonelik Yöneticisi Yedeği',
    );
  }

  /// Kullanıcının seçtiği JSON yedek dosyasını okur ve çözümler.
  static Future<BackupData?> pickBackupFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    final path = result?.files.single.path;
    if (path == null) return null;
    return parseBackupJson(await File(path).readAsString());
  }

  /// Yedeği veritabanına geri yükler.
  /// [replace] true ise mevcut veri silinir, false ise üzerine eklenir.
  static Future<void> restoreBackupData(
    BackupData data, {
    required bool replace,
  }) async {
    if (replace) await AppDatabase.instance.deleteAllData();

    if (data.customCategories.isNotEmpty || (replace && CategoryCatalog.custom.isNotEmpty)) {
      await CategoryCatalog.restoreCustomCategories(
        data.customCategories,
        replace: replace,
      );
    }
    if (data.categoryBudgets.isNotEmpty || replace) {
      await CategoryBudgetService.restoreAll(
        data.categoryBudgets,
        replace: replace,
      );
    }

    final historySubIds = {
      for (final h in data.priceHistory) h.subscriptionId,
    };

    final idMap = <int, int>{};
    for (final sub in data.subscriptions) {
      final hasExplicitHistory =
          sub.id != null && historySubIds.contains(sub.id);
      final newId = await AppDatabase.instance.insertSubscription(
        sub,
        recordInitialPriceHistory: !hasExplicitHistory,
      );
      if (sub.id != null) idMap[sub.id!] = newId;
    }
    for (final payment in data.payments) {
      final mappedId = idMap[payment.subscriptionId];
      if (mappedId == null) continue;
      await AppDatabase.instance.insertPayment(
        Payment(
          subscriptionId: mappedId,
          amount: payment.amount,
          currency: payment.currency,
          paidAt: payment.paidAt,
          note: payment.note,
        ),
      );
    }
    for (final entry in data.priceHistory) {
      final mappedId = idMap[entry.subscriptionId];
      if (mappedId == null) continue;
      await AppDatabase.instance.insertPriceHistory(
        PriceHistory(
          subscriptionId: mappedId,
          price: entry.price,
          currency: entry.currency,
          changedAt: entry.changedAt,
        ),
      );
    }
  }

  // ---------- ICS takvim ----------

  /// Aktif abonelikler için tekrarlayan takvim etkinlikleri üretir.
  static String buildIcs(List<Subscription> subscriptions) {
    final buffer = StringBuffer();
    buffer.writeln('BEGIN:VCALENDAR');
    buffer.writeln('VERSION:2.0');
    buffer.writeln('PRODID:-//Abonelik Yöneticisi//TR//');
    buffer.writeln('CALSCALE:GREGORIAN');

    for (final s in subscriptions) {
      if (s.isCancelled) continue;
      final next = s.nextRenewalDate;
      buffer.writeln('BEGIN:VEVENT');
      buffer.writeln('UID:sub-${s.id ?? 0}@subscription-manager');
      buffer.writeln('DTSTAMP:${_icsStamp(DateTime.now())}');
      buffer.writeln('DTSTART;VALUE=DATE:${_icsDate(next)}');
      buffer.writeln(
        'SUMMARY:${_escapeIcs(s.name)} yenileme '
        '(${s.effectivePrice.toStringAsFixed(2)} ${s.currency})',
      );
      buffer.writeln(_icsRruleFor(s));
      buffer.writeln('END:VEVENT');
    }
    buffer.writeln('END:VCALENDAR');
    return buffer.toString();
  }

  static String _icsRruleFor(Subscription s) {
    switch (s.billingCycle) {
      case 'weekly':
        return 'RRULE:FREQ=WEEKLY;INTERVAL=1';
      case 'quarterly':
        return 'RRULE:FREQ=MONTHLY;INTERVAL=3';
      case 'semiannual':
        return 'RRULE:FREQ=MONTHLY;INTERVAL=6';
      case 'yearly':
        return 'RRULE:FREQ=YEARLY;INTERVAL=1';
      case 'custom':
        return 'RRULE:FREQ=DAILY;INTERVAL=${s.effectiveCustomCycleDays}';
      default:
        return 'RRULE:FREQ=MONTHLY;INTERVAL=1';
    }
  }

  /// ICS dosyasını paylaşım menüsüyle verir.
  static Future<void> exportIcsAndShare() async {
    final subscriptions = await AppDatabase.instance.getSubscriptions();
    final ics = buildIcs(subscriptions);

    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/abonelikler.ics');
    await file.writeAsString(ics, flush: true);

    await Share.shareXFiles(
      [XFile(file.path, mimeType: 'text/calendar')],
      subject: 'Abonelik Takvimi',
    );
  }
}

/// Ayrıştırılmış yedek verisi.
class BackupData {
  final List<Subscription> subscriptions;
  final List<Payment> payments;
  final List<PriceHistory> priceHistory;
  final List<CategoryInfo> customCategories;
  final Map<String, double> categoryBudgets;

  const BackupData({
    required this.subscriptions,
    required this.payments,
    this.priceHistory = const [],
    this.customCategories = const [],
    this.categoryBudgets = const {},
  });
}

/// Çözümlenmiş CSV verisi (abonelik ve/veya ödeme satırları).
class ParsedCsvData {
  final List<Subscription> subscriptions;
  final List<PaymentDraft> payments;

  const ParsedCsvData({this.subscriptions = const [], this.payments = const []});

  bool get isEmpty => subscriptions.isEmpty && payments.isEmpty;
}

/// CSV'den okunan, henüz kaydedilmemiş ödeme adayı.
class PaymentDraft {
  final String subscriptionName;
  final double amount;
  final String currency;
  final DateTime paidAt;
  final String? note;

  const PaymentDraft({
    required this.subscriptionName,
    required this.amount,
    required this.currency,
    required this.paidAt,
    this.note,
  });
}

/// CSV içe aktarma sonucu özeti.
class CsvImportResult {
  final int addedSubscriptions;
  final int skippedSubscriptions;
  final int addedPayments;
  final int skippedPayments;

  const CsvImportResult({
    required this.addedSubscriptions,
    required this.skippedSubscriptions,
    required this.addedPayments,
    required this.skippedPayments,
  });
}
