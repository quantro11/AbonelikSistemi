import 'package:flutter/material.dart';

import '../models/categories.dart';
import '../models/subscription.dart';
import '../services/category_budget_service.dart';

/// Kategorilere özel aylık bütçe limiti tanımlama penceresi.
Future<bool> showCategoryBudgetDialog(
  BuildContext context, {
  required String displayCurrency,
}) async {
  final current = await CategoryBudgetService.loadAll();
  if (!context.mounted) return false;

  final categories = CategoryCatalog.all;
  final controllers = <String, TextEditingController>{
    for (final c in categories)
      c.key: TextEditingController(
        text: (current[c.key] != null && current[c.key]! > 0)
            ? current[c.key]!.toStringAsFixed(0)
            : '',
      ),
  };
  final symbol = CurrencyConverter.symbols[displayCurrency] ?? '';

  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Kategori Bütçeleri'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Aylık limit belirlemek istediğiniz kategorilere tutar girin '
                '($displayCurrency). Boş bırakırsanız o kategori sınırsız olur.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              for (final cat in categories)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: controllers[cat.key],
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: cat.label,
                      prefixIcon: Icon(cat.icon, color: cat.color, size: 20),
                      prefixText: '$symbol ',
                      hintText: 'Limitsiz',
                      border: const OutlineInputBorder(),
                      isDense: true,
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
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Kaydet'),
        ),
      ],
    ),
  );

  final values = <String, String>{
    for (final entry in controllers.entries) entry.key: entry.value.text.trim(),
  };
  for (final c in controllers.values) {
    c.dispose();
  }

  if (saved != true) return false;

  for (final entry in values.entries) {
    final raw = entry.value.replaceAll(',', '.');
    final parsed = raw.isEmpty ? 0.0 : (double.tryParse(raw) ?? 0.0);
    await CategoryBudgetService.setLimit(entry.key, parsed);
  }
  return true;
}
