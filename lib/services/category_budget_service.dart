import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Kategori bazlı aylık bütçe limitleri yönetimi (`SharedPreferences`).
class CategoryBudgetService {
  CategoryBudgetService._();

  static const String prefKey = 'category_budgets_v1';

  static Future<Map<String, double>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(prefKey);
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, double>{};
      decoded.forEach((key, value) {
        final k = key.toString().trim();
        final v = (value is num) ? value.toDouble() : double.tryParse('$value');
        if (k.isNotEmpty && v != null && v.isFinite && v > 0) {
          result[k] = v;
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  static Future<void> setLimit(String categoryKey, double monthlyLimit) async {
    final budgets = await loadAll();
    if (!monthlyLimit.isFinite || monthlyLimit <= 0) {
      budgets.remove(categoryKey);
    } else {
      budgets[categoryKey] = monthlyLimit;
    }
    final prefs = await SharedPreferences.getInstance();
    if (budgets.isEmpty) {
      await prefs.remove(prefKey);
    } else {
      await prefs.setString(prefKey, jsonEncode(budgets));
    }
  }

  static Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(prefKey);
  }

  static Future<void> restoreAll(
    Map<String, double> budgets, {
    required bool replace,
  }) async {
    final current = replace ? <String, double>{} : await loadAll();
    budgets.forEach((key, value) {
      final k = key.trim();
      if (k.isNotEmpty && value.isFinite && value > 0) {
        current[k] = value;
      }
    });
    final prefs = await SharedPreferences.getInstance();
    if (current.isEmpty) {
      await prefs.remove(prefKey);
    } else {
      await prefs.setString(prefKey, jsonEncode(current));
    }
  }
}
