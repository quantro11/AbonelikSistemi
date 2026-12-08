import '../models/popular_templates.dart';
import 'assistant_command_parser.dart';

/// Yapıştırılan SMS, e-posta makbuzu veya banka işlem satırından ayrıştırılan
/// abonelik taslağı.
class ParsedReceiptDraft {
  final String? name;
  final double? price;
  final String? currency;
  final String billingCycle; // 'monthly' | 'yearly'
  final String category;
  final DateTime? date;
  final double confidence; // 0.0 .. 1.0
  final List<String> matchedSignals;

  const ParsedReceiptDraft({
    this.name,
    this.price,
    this.currency,
    this.billingCycle = 'monthly',
    this.category = 'other',
    this.date,
    this.confidence = 0.0,
    this.matchedSignals = const [],
  });

  bool get hasUsableData =>
      (name != null && name!.isNotEmpty) || (price != null && price! > 0);
}

class _BrandRule {
  final String canonicalName;
  final String category;
  final String? defaultCurrency;
  final List<String> patterns;

  const _BrandRule({
    required this.canonicalName,
    required this.category,
    this.defaultCurrency,
    required this.patterns,
  });
}

/// %100 çevrimdışı çalışan fatura / banka SMS'i / makbuz metni ayrıştırıcısı.
/// Ayrıca [BankStatementImportService] tarafından da üye işyeri temizleme,
/// sayı/tarih çözme ve şablon eşleme için ortak kullanılır.
class ReceiptTextParser {
  ReceiptTextParser._();

  // Uzun/spesifik kalıplar daha genel olanlardan önce eşleştirilir.
  static const List<_BrandRule> _brandRules = [
    _BrandRule(
      canonicalName: 'YouTube Premium',
      category: 'video',
      patterns: ['youtube premium', 'yt premium', 'google *youtube', 'youtube'],
    ),
    _BrandRule(
      canonicalName: 'YouTube Music',
      category: 'music',
      patterns: ['youtube music', 'yt music'],
    ),
    _BrandRule(
      canonicalName: 'Apple Music',
      category: 'music',
      patterns: ['apple music'],
    ),
    _BrandRule(
      canonicalName: 'iCloud+',
      category: 'cloud',
      patterns: ['icloud+', 'icloud plus', 'icloud', 'apple storage'],
    ),
    _BrandRule(
      canonicalName: 'Netflix',
      category: 'video',
      patterns: ['netflix.com', 'netflix'],
    ),
    _BrandRule(
      canonicalName: 'Spotify',
      category: 'music',
      patterns: ['spotify'],
    ),
    _BrandRule(
      canonicalName: 'Amazon Prime',
      category: 'video',
      patterns: ['amazon prime', 'prime video', 'amzn prime', 'primevideo'],
    ),
    _BrandRule(
      canonicalName: 'Disney+',
      category: 'video',
      patterns: ['disney+', 'disney plus', 'disneyplus', 'disney'],
    ),
    _BrandRule(
      canonicalName: 'Google One',
      category: 'cloud',
      patterns: ['google one', 'google *one', 'google storage', 'google drive'],
    ),
    _BrandRule(
      canonicalName: 'ChatGPT Plus',
      category: 'software',
      defaultCurrency: 'USD',
      patterns: ['chatgpt plus', 'chatgpt', 'openai'],
    ),
    _BrandRule(
      canonicalName: 'Claude Pro',
      category: 'software',
      defaultCurrency: 'USD',
      patterns: ['claude pro', 'anthropic', 'claude.ai', 'claude'],
    ),
    _BrandRule(
      canonicalName: 'GitHub Copilot',
      category: 'software',
      defaultCurrency: 'USD',
      patterns: ['github copilot', 'github', 'copilot'],
    ),
    _BrandRule(
      canonicalName: 'Microsoft 365',
      category: 'software',
      patterns: ['microsoft 365', 'office 365', 'msft *'],
    ),
    _BrandRule(
      canonicalName: 'Xbox Game Pass',
      category: 'games',
      patterns: ['xbox game pass', 'game pass', 'xbox'],
    ),
    _BrandRule(
      canonicalName: 'PlayStation Plus',
      category: 'games',
      patterns: ['playstation plus', 'ps plus', 'playstation', 'sony psn'],
    ),
    _BrandRule(
      canonicalName: 'Exxen',
      category: 'video',
      patterns: ['exxen'],
    ),
    _BrandRule(
      canonicalName: 'BluTV',
      category: 'video',
      patterns: ['blutv', 'blu tv'],
    ),
    _BrandRule(
      canonicalName: 'TOD',
      category: 'video',
      patterns: ['tod tv', 'digiturk tod', 'tod'],
    ),
    _BrandRule(
      canonicalName: 'GAİN',
      category: 'video',
      patterns: ['gain medya', 'gain.tv', 'gain'],
    ),
    _BrandRule(
      canonicalName: 'MUBI',
      category: 'video',
      patterns: ['mubi'],
    ),
    _BrandRule(
      canonicalName: 'Hepsiburada Premium',
      category: 'other',
      patterns: ['hepsiburada premium', 'hb premium'],
    ),
    _BrandRule(
      canonicalName: 'Discord Nitro',
      category: 'software',
      patterns: ['discord nitro', 'discord'],
    ),
    _BrandRule(
      canonicalName: 'Telegram Premium',
      category: 'software',
      patterns: ['telegram premium', 'telegram'],
    ),
    _BrandRule(
      canonicalName: 'Canva Pro',
      category: 'software',
      patterns: ['canva pro', 'canva'],
    ),
    _BrandRule(
      canonicalName: 'Adobe Creative Cloud',
      category: 'software',
      patterns: ['adobe', 'creative cloud'],
    ),
    _BrandRule(
      canonicalName: 'Proton',
      category: 'software',
      patterns: ['proton mail', 'proton vpn', 'proton'],
    ),
    _BrandRule(
      canonicalName: 'Notion',
      category: 'software',
      patterns: ['notion labs', 'notion'],
    ),
    _BrandRule(
      canonicalName: 'Figma',
      category: 'software',
      patterns: ['figma'],
    ),
    _BrandRule(
      canonicalName: 'Dropbox',
      category: 'cloud',
      patterns: ['dropbox'],
    ),
    _BrandRule(
      canonicalName: 'Spor Salonu',
      category: 'fitness',
      patterns: ['macfit', 'spor salonu', 'fitness'],
    ),
  ];

  static const Map<String, int> _monthNames = {
    'ocak': 1,
    'oca': 1,
    'jan': 1,
    'january': 1,
    'subat': 2,
    'sub': 2,
    'feb': 2,
    'february': 2,
    'mart': 3,
    'mar': 3,
    'march': 3,
    'nisan': 4,
    'nis': 4,
    'apr': 4,
    'april': 4,
    'mayis': 5,
    'may': 5,
    'haziran': 6,
    'haz': 6,
    'jun': 6,
    'june': 6,
    'temmuz': 7,
    'tem': 7,
    'jul': 7,
    'july': 7,
    'agustos': 8,
    'agu': 8,
    'aug': 8,
    'august': 8,
    'eylul': 9,
    'eyl': 9,
    'sep': 9,
    'sept': 9,
    'september': 9,
    'ekim': 10,
    'eki': 10,
    'oct': 10,
    'october': 10,
    'kasim': 11,
    'kas': 11,
    'nov': 11,
    'november': 11,
    'aralik': 12,
    'ara': 12,
    'dec': 12,
    'december': 12,
  };

  /// Yapıştırılan makbuz, SMS veya e-posta metnini abonelik taslağına çevirir.
  static ParsedReceiptDraft parse(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return const ParsedReceiptDraft();

    final signals = <String>[];
    final ascii = AssistantCommandParser.foldAscii(trimmed);

    final matchedBrand = _matchKnownBrand(ascii);
    final date = parseFlexibleDate(trimmed);
    if (date != null) {
      signals.add(
        'Tarih: ${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}',
      );
    }

    final currency = detectCurrency(trimmed);
    final price = _extractAmountFromReceipt(trimmed);
    if (price != null && price > 0) {
      signals.add(
        'Tutar: ${price.toStringAsFixed(2)}${currency != null ? ' $currency' : ''}',
      );
    }

    String billingCycle = 'monthly';
    if (RegExp(
      r'\b(yillik|senelik|yearly|annual|annually|12\s*ay|12\s*months)\b',
    ).hasMatch(ascii)) {
      billingCycle = 'yearly';
      signals.add('Döngü: Yıllık');
    } else if (RegExp(
      r'\b(6\s*aylik|alti\s*aylik|semiannual|semi-annual|half[\s-]*yearly)\b',
    ).hasMatch(ascii)) {
      billingCycle = 'semiannual';
      signals.add('Döngü: 6 Aylık');
    } else if (RegExp(
      r'\b(3\s*aylik|uc\s*aylik|ceyrek|quarterly)\b',
    ).hasMatch(ascii)) {
      billingCycle = 'quarterly';
      signals.add('Döngü: 3 Aylık');
    } else if (RegExp(
      r'\b(haftalik|her\s*hafta|weekly|/week)\b',
    ).hasMatch(ascii)) {
      billingCycle = 'weekly';
      signals.add('Döngü: Haftalık');
    } else if (RegExp(
      r'\b(aylik|monthly|her\s*ay|/ay|/mo|/month)\b',
    ).hasMatch(ascii)) {
      billingCycle = 'monthly';
    }

    String? name;
    String category = matchedBrand?.category ?? 'other';
    if (matchedBrand != null) {
      name = matchedBrand.canonicalName;
      signals.add('Servis eşleşti: $name');
    } else {
      final cleaned = normalizeMerchant(trimmed);
      if (cleaned.isNotEmpty) {
        name = cleaned;
        category = inferCategoryFromMerchant(cleaned);
        signals.add('İşyeri ayrıştırıldı: $name');
      }
    }

    // Bilinen şablondan eksik para birimi / kategori tamamlama
    final tpl = name != null ? AssistantCommandParser.findMatchingTemplate(name) : null;
    final resolvedCurrency = currency ?? matchedBrand?.defaultCurrency ?? tpl?.currency;
    if (tpl != null && category == 'other') {
      category = tpl.category;
    }

    var score = 0.0;
    if (matchedBrand != null) {
      score += 0.45;
    } else if (name != null && name.isNotEmpty) {
      score += 0.25;
    }
    if (price != null && price > 0) score += 0.35;
    if (resolvedCurrency != null) score += 0.1;
    if (date != null) score += 0.1;
    if (score > 1.0) score = 1.0;

    return ParsedReceiptDraft(
      name: name,
      price: price,
      currency: resolvedCurrency,
      billingCycle: billingCycle,
      category: category,
      date: date,
      confidence: score,
      matchedSignals: signals,
    );
  }

  static _BrandRule? _matchKnownBrand(String asciiText) {
    // Önce en uzun/spesifik kalıbı eşleştirmek için iki turlu kontrol
    _BrandRule? best;
    var bestLen = 0;
    for (final rule in _brandRules) {
      for (final p in rule.patterns) {
        final patAscii = AssistantCommandParser.foldAscii(p);
        final escaped = RegExp.escape(patAscii);
        final isWord = RegExp(r'^[a-z0-9 ]+$').hasMatch(patAscii);
        final re = isWord
            ? RegExp('(?<![a-z0-9])$escaped(?![a-z0-9])')
            : RegExp(escaped);
        if (re.hasMatch(asciiText) && patAscii.length > bestLen) {
          best = rule;
          bestLen = patAscii.length;
        }
      }
    }
    return best;
  }

  /// Bilinen marka eşleşmesi varsa kanonik adı, yoksa POS/banka gürültüsünden
  /// arındırılmış başlık biçimli işyeri adını döndürür.
  static String normalizeMerchant(String raw) {
    final ascii = AssistantCommandParser.foldAscii(raw);
    final brand = _matchKnownBrand(ascii);
    if (brand != null) return brand.canonicalName;

    var s = raw.trim();
    // Tarih, kart maskesi, tutar ve ödeme aracısı gürültülerini temizle
    s = s
        .replaceAll(RegExp(r'\b\d{1,4}[./-]\d{1,2}[./-]\d{2,4}\b'), ' ')
        .replaceAll(RegExp(r'\*{2,}\s*\d{2,6}|\bx{2,}\s*\d{2,6}', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\b\d{1,2}:\d{2}(?::\d{2})?\b'), ' ')
        .replaceAll(
          RegExp(
            r'(?:₺|\$|€|£)?\s*-?\d+(?:[.,]\d+)?\s*(?:tl|try|usd|eur|gbp|chf|lira|dolar|euro|sterlin|pound|₺|\$|€|£)?',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'\b(?:iyzico|paytr|param|stripe|paypal|paddle|google|apple\.com/bill|apple|pos|kart|atm|islem|ref|onay|tr|nl|ie|us|gb|istanbul|ankara|izmir|amsterdam|dublin|london|luxembourg)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'\.(?:com|net|org|io|tv|app|co|uk|de|tr)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'\b(?:sayin\s+musterimiz|tarihinde|kartinizdan|isyerinde|tutarinda|harcama\s+yapilmistir|odemesi|odeme|fatura|abonelik|paket|uyelik|aylik|yillik|subscription|payment|charged|receipt|invoice|your|for|from|on|at|with|nolu|adet)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'[/*#|_,\-;:"()\[\]{}]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (s.isEmpty) return '';

    final words = s
        .split(' ')
        .where((w) => w.length >= 2 && !RegExp(r'^\d+$').hasMatch(w))
        .take(4)
        .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
        .toList();
    return words.join(' ');
  }

  /// Banka ekstresi işlemlerini gruplamak için ASCII tabanlı kanonik anahtar üretir.
  static String canonicalMerchantKey(String raw) {
    final normalized = normalizeMerchant(raw);
    return AssistantCommandParser.foldAscii(normalized)
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim();
  }

  /// İşyeri adına göre tahmini kategori anahtarı döndürür.
  static String inferCategoryFromMerchant(String name) {
    final ascii = AssistantCommandParser.foldAscii(name);
    final brand = _matchKnownBrand(ascii);
    if (brand != null) return brand.category;
    if (RegExp(r'\b(music|muzik|spotify|deezer|tidal)\b').hasMatch(ascii)) {
      return 'music';
    }
    if (RegExp(r'\b(tv|stream|film|cinema|sinema|video)\b').hasMatch(ascii)) {
      return 'video';
    }
    if (RegExp(r'\b(cloud|drive|storage|backup|bulut)\b').hasMatch(ascii)) {
      return 'cloud';
    }
    if (RegExp(r'\b(game|oyun|steam|epic|riot|xbox|psn)\b').hasMatch(ascii)) {
      return 'games';
    }
    if (RegExp(r'\b(gym|fit|sport|spor|pilates)\b').hasMatch(ascii)) {
      return 'fitness';
    }
    if (RegExp(r'\b(pro|plus|ai|soft|app|cloud|host|domain|vpn)\b')
        .hasMatch(ascii)) {
      return 'software';
    }
    return 'other';
  }

  /// Metin içinden para birimini tespit eder (`TRY`, `USD`, `EUR`, `GBP`, `CHF`).
  static String? detectCurrency(String text) {
    final ascii = AssistantCommandParser.foldAscii(text);
    if (text.contains('£') ||
        RegExp(r'\b(gbp|sterlin|pound|stg)\b').hasMatch(ascii)) {
      return 'GBP';
    }
    if (RegExp(r'\b(chf|frank|frangi|swiss\s*franc)\b').hasMatch(ascii)) {
      return 'CHF';
    }
    if (text.contains(r'$') ||
        RegExp(r'\b(usd|dolar\w*|dollar\w*)\b').hasMatch(ascii)) {
      return 'USD';
    }
    if (text.contains('€') ||
        RegExp(r'\b(eur|euro\w*|avro\w*)\b').hasMatch(ascii)) {
      return 'EUR';
    }
    if (text.contains('₺') ||
        RegExp(r'\b(tl|try|lira\w*|turk\s+lirasi)\b').hasMatch(ascii)) {
      return 'TRY';
    }
    return null;
  }

  static double? _extractAmountFromReceipt(String raw) {
    // Tarih, saat, kart maskesi ve GB/TB depolama sayılarını ele
    final cleaned = raw
        .replaceAll(RegExp(r'\b\d{1,4}[./-]\d{1,2}[./-]\d{2,4}\b'), ' ')
        .replaceAll(RegExp(r'\b\d{1,2}:\d{2}(?::\d{2})?\b'), ' ')
        .replaceAll(RegExp(r'\*{2,}\s*\d+|\bx{2,}\s*\d+', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\b\d+\s*(?:gb|tb|mb)\b', caseSensitive: false), ' ');

    // 1) Para birimi ile yan yana duran sayı (en güvenilir)
    final currPrefix = RegExp(
      r'(?:₺|\$|€|£|TRY|USD|EUR|GBP|CHF)\s*(\d+(?:[.,]\d+)*)',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (currPrefix != null) {
      final v = parseFlexibleNumber(currPrefix.group(1)!);
      if (v != null && v > 0) return v;
    }

    final currSuffix = RegExp(
      r'(\d+(?:[.,]\d+)*)\s*(?:tl|try|lira|usd|dolar|dollar|eur|euro|avro|gbp|sterlin|pound|chf|₺|\$|€|£)(?![a-zçğıöşü])',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (currSuffix != null) {
      final v = parseFlexibleNumber(currSuffix.group(1)!);
      if (v != null && v > 0) return v;
    }

    // 2) Ondalıklı herhangi bir sayı
    final decimalMatch =
        RegExp(r'\b(\d{1,3}(?:[.,]\d{3})*[.,]\d{2})\b').firstMatch(cleaned);
    if (decimalMatch != null) {
      final v = parseFlexibleNumber(decimalMatch.group(1)!);
      if (v != null && v > 0) return v;
    }

    // 3) Son çare: makul tutar aralığındaki tamsayı
    final intMatch = RegExp(r'\b(\d{1,5})\b').firstMatch(cleaned);
    if (intMatch != null) {
      final v = double.tryParse(intMatch.group(1)!);
      if (v != null && v > 0) return v;
    }
    return null;
  }

  /// Hem Türkçe (`1.690,00`, `189,99`) hem İngilizce (`1,299.50`, `20.00`)
  /// hem de negatif/parantezli (`-189,99`, `(49.90)`) sayı biçimlerini çözer.
  static double? parseFlexibleNumber(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;

    var negative = false;
    if (s.startsWith('(') && s.endsWith(')')) {
      negative = true;
      s = s.substring(1, s.length - 1).trim();
    }
    if (s.startsWith('-')) {
      negative = true;
      s = s.substring(1).trim();
    } else if (s.startsWith('+')) {
      s = s.substring(1).trim();
    }

    s = s.replaceAll(RegExp(r'[^0-9.,]'), '');
    if (s.isEmpty) return null;

    final lastDot = s.lastIndexOf('.');
    final lastComma = s.lastIndexOf(',');

    if (lastDot != -1 && lastComma != -1) {
      if (lastComma > lastDot) {
        // 1.690,00 -> virgül ondalık
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        // 1,299.50 -> nokta ondalık
        s = s.replaceAll(',', '');
      }
    } else if (lastComma != -1) {
      final commas = ','.allMatches(s).length;
      final after = s.substring(lastComma + 1);
      if (commas > 1 || (after.length == 3 && s.length > 4)) {
        s = s.replaceAll(',', '');
      } else {
        s = s.replaceAll(',', '.');
      }
    } else if (lastDot != -1) {
      final dots = '.'.allMatches(s).length;
      final after = s.substring(lastDot + 1);
      if (dots > 1 || (after.length == 3 && s.length > 4)) {
        s = s.replaceAll('.', '');
      }
    }

    final parsed = double.tryParse(s);
    if (parsed == null || !parsed.isFinite) return null;
    return negative ? -parsed : parsed;
  }

  /// Metin içinden tarih çözümler (`08.12.2026`, `2026-12-08`, `8 Aralık 2026`, `Dec 3, 2026`).
  static DateTime? parseFlexibleDate(String text) {
    final iso = RegExp(r'\b(\d{4})[./-](\d{1,2})[./-](\d{1,2})\b').firstMatch(text);
    if (iso != null) {
      final d = _validDate(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
      if (d != null) return d;
    }

    final dmy = RegExp(r'\b(\d{1,2})[./-](\d{1,2})[./-](\d{4})\b').firstMatch(text);
    if (dmy != null) {
      final d = _validDate(
        int.parse(dmy.group(3)!),
        int.parse(dmy.group(2)!),
        int.parse(dmy.group(1)!),
      );
      if (d != null) return d;
    }

    final ascii = AssistantCommandParser.foldAscii(text);
    final dayMonthYear =
        RegExp(r'\b(\d{1,2})\s+([a-z]+)\s+(\d{4})\b').firstMatch(ascii);
    if (dayMonthYear != null) {
      final month = _monthNames[dayMonthYear.group(2)!];
      if (month != null) {
        final d = _validDate(
          int.parse(dayMonthYear.group(3)!),
          month,
          int.parse(dayMonthYear.group(1)!),
        );
        if (d != null) return d;
      }
    }

    final monthDayYear =
        RegExp(r'\b([a-z]+)\s+(\d{1,2}),?\s+(\d{4})\b').firstMatch(ascii);
    if (monthDayYear != null) {
      final month = _monthNames[monthDayYear.group(1)!];
      if (month != null) {
        final d = _validDate(
          int.parse(monthDayYear.group(3)!),
          month,
          int.parse(monthDayYear.group(2)!),
        );
        if (d != null) return d;
      }
    }
    return null;
  }

  static DateTime? _validDate(int year, int month, int day) {
    if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
      return null;
    }
    final dt = DateTime(year, month, day);
    if (dt.year != year || dt.month != month || dt.day != day) return null;
    return dt;
  }

  /// Hızlı kontrol: bilinen şablon listesi dışındaki yaygın ek servisleri de
  /// şablon adıyla ilişkilendirmek için yardımcı.
  static SubscriptionTemplate? matchTemplate(String name) =>
      AssistantCommandParser.findMatchingTemplate(name);
}
