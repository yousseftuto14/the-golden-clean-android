import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Clé dédiée : aucun identifiant de catégorie envoyé au plugin Kotlin n'est
/// modifié. Seuls les libellés visibles et les couleurs sont personnalisés.
const String kCustomLabelsKey = 'clean_custom_labels_v1';
const int kMaxCustomLabels = 64;
const int kMaxCustomLabelLength = 40;
const int kMaxCustomLabelIdLength = 80;

final RegExp kHexColorPattern = RegExp(r'^#[0-9A-Fa-f]{6}$');

/// Accepte `#RRGGBB` uniquement, avec normalisation en majuscules.
String? normalizeCustomColor(String raw) {
  final value = raw.trim();
  if (!kHexColorPattern.hasMatch(value)) return null;
  return value.toUpperCase();
}

/// Un libellé vide est autorisé ici : il signifie « revenir au nom d'origine ».
String? validateCustomLabel(String raw) {
  final value = raw.trim();
  if (value.length > kMaxCustomLabelLength) {
    return 'Le nom ne doit pas dépasser $kMaxCustomLabelLength caractères.';
  }
  return null;
}

@immutable
class CustomLabel {
  const CustomLabel({required this.id, required this.label, this.colorHex});

  final String id;
  final String label;
  final String? colorHex;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'label': label,
    'colorHex': colorHex ?? '',
  };

  static CustomLabel? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final label = raw['label'];
    if (id is! String || label is! String) return null;
    final cleanId = id.trim();
    final cleanLabel = label.trim();
    if (cleanId.isEmpty ||
        cleanId.length > kMaxCustomLabelIdLength ||
        cleanLabel.isEmpty ||
        cleanLabel.length > kMaxCustomLabelLength) {
      return null;
    }
    final rawColor = raw['colorHex'];
    final colorHex = rawColor is String ? normalizeCustomColor(rawColor) : null;
    return CustomLabel(id: cleanId, label: cleanLabel, colorHex: colorHex);
  }
}

/// Stockage JSON local tolérant aux fichiers corrompus : une entrée invalide
/// est ignorée, jamais une valeur inventée.
class CustomLabels {
  CustomLabels._();

  static final ValueNotifier<Map<String, CustomLabel>> entries =
      ValueNotifier<Map<String, CustomLabel>>(<String, CustomLabel>{});

  static Map<String, CustomLabel> parse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String, CustomLabel>{};
      final result = <String, CustomLabel>{};
      for (final item in decoded) {
        final label = CustomLabel.tryFromJson(item);
        if (label == null || result.containsKey(label.id)) continue;
        result[label.id] = label;
        if (result.length == kMaxCustomLabels) break;
      }
      return Map<String, CustomLabel>.unmodifiable(result);
    } catch (e) {
      debugPrint('CustomLabels.parse: $e');
      return <String, CustomLabel>{};
    }
  }

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      entries.value = parse(prefs.getString(kCustomLabelsKey) ?? '[]');
    } catch (e) {
      debugPrint('CustomLabels.load: $e');
      entries.value = <String, CustomLabel>{};
    }
  }

  static String encode() =>
      jsonEncode(entries.value.values.map((label) => label.toJson()).toList());

  static Future<bool> save(String id, String rawLabel, String rawColor) async {
    final cleanId = id.trim();
    if (cleanId.isEmpty || cleanId.length > kMaxCustomLabelIdLength) {
      return false;
    }
    final labelError = validateCustomLabel(rawLabel);
    if (labelError != null) return false;
    final label = rawLabel.trim();
    final color = normalizeCustomColor(rawColor);
    if (rawColor.trim().isNotEmpty && color == null) return false;

    final next = Map<String, CustomLabel>.from(entries.value);
    if (label.isEmpty) {
      next.remove(cleanId);
    } else {
      if (!next.containsKey(cleanId) && next.length >= kMaxCustomLabels) {
        return false;
      }
      next[cleanId] = CustomLabel(id: cleanId, label: label, colorHex: color);
    }
    entries.value = Map<String, CustomLabel>.unmodifiable(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kCustomLabelsKey, encode());
      return true;
    } catch (e) {
      debugPrint('CustomLabels.save: $e');
      return false;
    }
  }

  /// Remplacement complet lors d'un import validé, sans toucher aux autres clés.
  static Future<void> replace(Map<String, CustomLabel> next) async {
    entries.value = Map<String, CustomLabel>.unmodifiable(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kCustomLabelsKey, encode());
    } catch (e) {
      debugPrint('CustomLabels.replace: $e');
    }
  }

  static String labelFor(String id, String fallback) =>
      entries.value[id]?.label ?? fallback;

  static Color? colorFor(String id) {
    final hex = entries.value[id]?.colorHex;
    if (hex == null) return null;
    final rgb = int.tryParse(hex.substring(1), radix: 16);
    if (rgb == null) return null;
    return Color(0xFF000000 | rgb);
  }
}

/// Carte d'édition : rien n'est modifié avant « ENREGISTRER ». Les identifiants
/// techniques restent ceux renvoyés par le scan natif.
class CustomLabelsCard extends StatelessWidget {
  const CustomLabelsCard({super.key, required this.categories});

  final List<CleanCategory> categories;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Map<String, CustomLabel>>(
      valueListenable: CustomLabels.entries,
      builder: (context, labels, _) {
        return SectionCard(
          title: 'Étiquettes personnalisées',
          icon: Icons.label,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Renomme ou colore un libellé affiché. L’identifiant utilisé '
                'par le nettoyage ne change jamais. Laisse le nom vide puis '
                'enregistre pour revenir au libellé d’origine.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 10),
              if (categories.isEmpty)
                Text(
                  'Aucune catégorie analysée : aucune étiquette à modifier.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                )
              else
                for (final category in categories)
                  _LabelRow(category: category, label: labels[category.id]),
            ],
          ),
        );
      },
    );
  }
}

class _LabelRow extends StatelessWidget {
  const _LabelRow({required this.category, required this.label});

  final CleanCategory category;
  final CustomLabel? label;

  Future<void> _edit(BuildContext context) async {
    HapticSettings.tap();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => _LabelEditor(
        categoryId: category.id,
        originalTitle: category.title,
        initialLabel: label?.label ?? '',
        initialColor: label?.colorHex ?? '',
      ),
    );
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Étiquette enregistrée localement.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = CustomLabels.labelFor(category.id, category.title);
    final color = CustomLabels.colorFor(category.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Tooltip(
            message: color == null
                ? 'Couleur par défaut'
                : 'Couleur choisie : ${label?.colorHex}',
            child: Semantics(
              label: color == null
                  ? 'Couleur par défaut pour $shown'
                  : 'Couleur ${label?.colorHex} pour $shown',
              child: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  color: color ?? AppColors.primary(context),
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.outline(context)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              shown,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.ink(context),
              ),
            ),
          ),
          AccessibleButton(
            label: 'MODIFIER',
            icon: Icons.edit,
            filled: false,
            tooltip: 'Modifier le nom et la couleur affichés pour $shown',
            onPressed: () => _edit(context),
          ),
        ],
      ),
    );
  }
}

class _LabelEditor extends StatefulWidget {
  const _LabelEditor({
    required this.categoryId,
    required this.originalTitle,
    required this.initialLabel,
    required this.initialColor,
  });

  final String categoryId;
  final String originalTitle;
  final String initialLabel;
  final String initialColor;

  @override
  State<_LabelEditor> createState() => _LabelEditorState();
}

class _LabelEditorState extends State<_LabelEditor> {
  late final TextEditingController _label;
  late final TextEditingController _color;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _label = TextEditingController(text: widget.initialLabel);
    _color = TextEditingController(text: widget.initialColor);
  }

  @override
  void dispose() {
    _label.dispose();
    _color.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final labelError = validateCustomLabel(_label.text);
    final color = normalizeCustomColor(_color.text);
    if (labelError != null ||
        (_color.text.trim().isNotEmpty && color == null)) {
      setState(() {
        _error =
            labelError ??
            'La couleur doit être au format #RRGGBB (6 chiffres hexadécimaux).';
      });
      return;
    }
    final ok = await CustomLabels.save(
      widget.categoryId,
      _label.text,
      _color.text,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() => _error = 'Enregistrement impossible : valeur invalide.');
      return;
    }
    if (!context.mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Étiquette · ${widget.originalTitle}'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _label,
              decoration: const InputDecoration(
                labelText: 'Nom affiché (vide = nom d’origine)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _color,
              decoration: const InputDecoration(
                labelText: 'Couleur #RRGGBB (facultative)',
                border: OutlineInputBorder(),
              ),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                _error,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.destructive(context),
                ),
              ),
            ],
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      actions: [
        AccessibleButton(
          label: 'ANNULER',
          icon: Icons.close,
          filled: false,
          onPressed: () => Navigator.pop(context, false),
        ),
        AccessibleButton(
          label: 'ENREGISTRER',
          icon: Icons.save,
          onPressed: _save,
        ),
      ],
    );
  }
}
