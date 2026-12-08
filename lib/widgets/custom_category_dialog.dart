import 'package:flutter/material.dart';

import '../models/categories.dart';

/// Özel kategori oluşturma veya düzenleme iletişim penceresini açar.
/// Kaydedilirse oluşturulan/güncellenen [CategoryInfo] döner.
Future<CategoryInfo?> showCustomCategoryDialog(
  BuildContext context, {
  CategoryInfo? existing,
}) async {
  final nameController = TextEditingController(text: existing?.label ?? '');
  final formKey = GlobalKey<FormState>();
  var selectedIconId = existing != null &&
          CategoryCatalog.iconPalette.containsKey(existing.iconId)
      ? existing.iconId
      : 'star';
  var selectedColor = existing?.color ??
      CategoryCatalog
          .colorPalette[CategoryCatalog.custom.length % CategoryCatalog.colorPalette.length];

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setModalState) => AlertDialog(
        title: Text(existing == null ? 'Yeni Özel Kategori' : 'Kategoriyi Düzenle'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: nameController,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Kategori Adı',
                    hintText: 'Örn: Yapay Zeka, Eğitim, Dergi...',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Kategori adı gerekli' : null,
                ),
                const SizedBox(height: 16),
                Text(
                  'Simge',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: CategoryCatalog.iconPalette.entries.map((entry) {
                    final isSelected = entry.key == selectedIconId;
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setModalState(() => selectedIconId = entry.key),
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: isSelected
                              ? selectedColor.withValues(alpha: 0.18)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? selectedColor
                                : Colors.grey.withValues(alpha: 0.35),
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: Icon(
                          entry.value,
                          size: 20,
                          color: isSelected ? selectedColor : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                Text(
                  'Renk',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: CategoryCatalog.colorPalette.map((c) {
                    final isSelected = c.toARGB32() == selectedColor.toARGB32();
                    return GestureDetector(
                      onTap: () => setModalState(() => selectedColor = c),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected ? Colors.white : Colors.transparent,
                            width: 2.5,
                          ),
                          boxShadow: isSelected
                              ? [
                                  BoxShadow(
                                    color: c.withValues(alpha: 0.6),
                                    blurRadius: 6,
                                  ),
                                ]
                              : null,
                        ),
                        child: isSelected
                            ? const Icon(Icons.check, size: 16, color: Colors.white)
                            : null,
                      ),
                    );
                  }).toList(),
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
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.of(context).pop(true);
            },
            child: Text(existing == null ? 'Ekle' : 'Kaydet'),
          ),
        ],
      ),
    ),
  );

  final label = nameController.text.trim();
  nameController.dispose();
  if (confirmed != true || label.isEmpty) return null;

  if (existing == null) {
    return CategoryCatalog.addCustom(
      label: label,
      iconId: selectedIconId,
      colorValue: selectedColor.toARGB32(),
    );
  }
  await CategoryCatalog.updateCustom(
    existing.key,
    label: label,
    iconId: selectedIconId,
    colorValue: selectedColor.toARGB32(),
  );
  return CategoryCatalog.byKey(existing.key);
}
