import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Abonelik kategorileri: yerleşik + kullanıcının eklediği özel kategoriler.
/// Kategori anahtarları veritabanında saklanır; tüm ikonlar tree-shake uyumlu
/// sabit paletten çözülür.
class CategoryCatalog {
  static const String _prefCustomCategories = 'custom_categories_v1';

  static const List<CategoryInfo> builtIn = [
    CategoryInfo('music', 'Müzik', Icons.music_note, Color(0xFF5C6BC0),
        iconId: 'music_note'),
    CategoryInfo('video', 'Video / Streaming', Icons.movie_outlined,
        Color(0xFFEC407A),
        iconId: 'movie'),
    CategoryInfo('cloud', 'Bulut Depolama', Icons.cloud_outlined,
        Color(0xFF29B6F6),
        iconId: 'cloud'),
    CategoryInfo('games', 'Oyun', Icons.sports_esports_outlined,
        Color(0xFF66BB6A),
        iconId: 'games'),
    CategoryInfo('fitness', 'Fitness', Icons.fitness_center_outlined,
        Color(0xFFFFA726),
        iconId: 'fitness'),
    CategoryInfo('software', 'SaaS / Uygulama', Icons.apps_outlined,
        Color(0xFFAB47BC),
        iconId: 'apps'),
    CategoryInfo('other', 'Diğer', Icons.category_outlined, Color(0xFF90A4AE),
        iconId: 'category'),
  ];

  static const CategoryInfo defaultCategory = CategoryInfo(
    'other',
    'Diğer',
    Icons.category_outlined,
    Color(0xFF90A4AE),
    iconId: 'category',
  );

  /// Release derlemesinde Flutter icon tree-shaking ile %100 uyumlu sabit ikon paleti.
  static const Map<String, IconData> iconPalette = {
    'school': Icons.school_outlined,
    'work': Icons.work_outline,
    'newspaper': Icons.newspaper_outlined,
    'shopping': Icons.shopping_bag_outlined,
    'car': Icons.directions_car_outlined,
    'home': Icons.home_outlined,
    'pets': Icons.pets_outlined,
    'security': Icons.shield_outlined,
    'ai': Icons.smart_toy_outlined,
    'flight': Icons.flight_outlined,
    'food': Icons.restaurant_outlined,
    'headphones': Icons.headphones_outlined,
    'code': Icons.code,
    'finance': Icons.account_balance_wallet_outlined,
    'favorite': Icons.favorite_outline,
    'star': Icons.star_outline,
    'category': Icons.category_outlined,
  };

  static const List<Color> colorPalette = [
    Color(0xFF3949AB),
    Color(0xFF00897B),
    Color(0xFFE53935),
    Color(0xFFFB8C00),
    Color(0xFF8E24AA),
    Color(0xFF039BE5),
    Color(0xFF43A047),
    Color(0xFFD81B60),
    Color(0xFF6D4C41),
    Color(0xFF546E7A),
  ];

  static List<CategoryInfo> _custom = [];

  static List<CategoryInfo> get custom => List.unmodifiable(_custom);

  static List<CategoryInfo> get all => [...builtIn, ..._custom];

  static IconData iconForId(String iconId) =>
      iconPalette[iconId] ?? Icons.category_outlined;

  /// SharedPreferences'tan özel kategorileri yükler.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefCustomCategories);
    if (raw == null || raw.trim().isEmpty) {
      _custom = [];
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        _custom = [];
        return;
      }
      final builtInKeys = {for (final c in builtIn) c.key};
      final seen = <String>{};
      final loaded = <CategoryInfo>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final info = CategoryInfo.fromMap(item.cast<String, dynamic>());
        if (info.key.isEmpty ||
            info.label.trim().isEmpty ||
            builtInKeys.contains(info.key) ||
            !seen.add(info.key)) {
          continue;
        }
        loaded.add(info);
      }
      _custom = loaded;
    } catch (_) {
      _custom = [];
    }
  }

  /// Test ve bellek içi temizlik için özel kategorileri sıfırlar.
  static void clearInMemory() {
    _custom = [];
  }

  static Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefCustomCategories,
      jsonEncode(_custom.map((c) => c.toMap()).toList()),
    );
  }

  static String _slugify(String label) {
    final lower = label
        .replaceAll('İ', 'i')
        .replaceAll('I', 'ı')
        .toLowerCase()
        .replaceAll('ı', 'i')
        .replaceAll('ş', 's')
        .replaceAll('ğ', 'g')
        .replaceAll('ü', 'u')
        .replaceAll('ö', 'o')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return lower.isEmpty ? 'ozel' : lower;
  }

  /// Yeni özel kategori ekler ve kaydeder.
  static Future<CategoryInfo> addCustom({
    required String label,
    String iconId = 'star',
    int? colorValue,
  }) async {
    final cleanLabel = label.trim();
    if (cleanLabel.isEmpty) {
      throw ArgumentError('Kategori adı boş olamaz.');
    }

    final existingKeys = {for (final c in all) c.key};
    final baseKey = 'custom_${_slugify(cleanLabel)}';
    var candidateKey = baseKey;
    var suffix = 2;
    while (existingKeys.contains(candidateKey)) {
      candidateKey = '${baseKey}_$suffix';
      suffix++;
    }

    final resolvedColor = colorValue ?? colorPalette[_custom.length % colorPalette.length].toARGB32();
    final created = CategoryInfo(
      candidateKey,
      cleanLabel,
      iconForId(iconId),
      Color(resolvedColor),
      iconId: iconPalette.containsKey(iconId) ? iconId : 'star',
      isCustom: true,
    );
    _custom = [..._custom, created];
    await _persist();
    return created;
  }

  /// Var olan özel kategoriyi günceller.
  static Future<void> updateCustom(
    String key, {
    required String label,
    required String iconId,
    required int colorValue,
  }) async {
    final cleanLabel = label.trim();
    if (cleanLabel.isEmpty) {
      throw ArgumentError('Kategori adı boş olamaz.');
    }
    _custom = [
      for (final c in _custom)
        if (c.key == key)
          CategoryInfo(
            c.key,
            cleanLabel,
            iconForId(iconId),
            Color(colorValue),
            iconId: iconPalette.containsKey(iconId) ? iconId : c.iconId,
            isCustom: true,
          )
        else
          c,
    ];
    await _persist();
  }

  /// Özel kategoriyi siler.
  static Future<void> deleteCustom(String key) async {
    _custom = _custom.where((c) => c.key != key).toList();
    await _persist();
  }

  /// Yedek geri yüklemeden gelen özel kategorileri uygular.
  static Future<void> restoreCustomCategories(
    List<CategoryInfo> incoming, {
    required bool replace,
  }) async {
    final builtInKeys = {for (final c in builtIn) c.key};
    final next = replace ? <CategoryInfo>[] : [..._custom];
    final seen = {for (final c in next) c.key};

    for (final c in incoming) {
      if (c.key.isEmpty ||
          c.label.trim().isEmpty ||
          builtInKeys.contains(c.key) ||
          !seen.add(c.key)) {
        continue;
      }
      next.add(CategoryInfo(
        c.key,
        c.label.trim(),
        iconForId(c.iconId),
        c.color,
        iconId: iconPalette.containsKey(c.iconId) ? c.iconId : 'star',
        isCustom: true,
      ));
    }
    _custom = next;
    await _persist();
  }

  static CategoryInfo byKey(String key) {
    for (final c in all) {
      if (c.key == key) return c;
    }
    return defaultCategory;
  }

  /// Etikete veya anahtara göre kategori bulur (ör. sesli komut / CSV eşleme).
  static CategoryInfo? findByLabelOrKey(String input) {
    final needle = input.trim().toLowerCase();
    if (needle.isEmpty) return null;
    for (final c in all) {
      if (c.key.toLowerCase() == needle || c.label.toLowerCase() == needle) {
        return c;
      }
    }
    return null;
  }
}

/// Kategorinin görsel ve kalıcı tanımı.
class CategoryInfo {
  final String key;
  final String label;
  final IconData icon;
  final Color color;
  final String iconId;
  final bool isCustom;

  const CategoryInfo(
    this.key,
    this.label,
    this.icon,
    this.color, {
    this.iconId = 'category',
    this.isCustom = false,
  });

  Map<String, dynamic> toMap() => {
        'key': key,
        'label': label,
        'icon_id': iconId,
        'color': color.toARGB32(),
      };

  factory CategoryInfo.fromMap(Map<String, dynamic> map) {
    final iconId = (map['icon_id'] as String?) ?? 'star';
    final colorInt =
        (map['color'] as num?)?.toInt() ?? const Color(0xFF3949AB).toARGB32();
    return CategoryInfo(
      (map['key'] as String?) ?? '',
      (map['label'] as String?) ?? '',
      CategoryCatalog.iconForId(iconId),
      Color(colorInt),
      iconId: CategoryCatalog.iconPalette.containsKey(iconId) ? iconId : 'star',
      isCustom: true,
    );
  }
}
