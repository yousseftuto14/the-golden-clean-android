import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_history.dart';

/// Densité d'affichage choisie dans À propos. Persistée localement et chargée
/// avant le premier frame : aucun décalage de mise en page au démarrage.
class CompactModeSettings {
  CompactModeSettings._();

  static const String prefKey = 'compact_mode';

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(prefKey) ?? false;
    } catch (e) {
      debugPrint('CompactModeSettings.load: $e');
      enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getBool(prefKey);
      await prefs.setBool(prefKey, value);
      await settingsHistory.record(
        key: prefKey,
        oldValue: old,
        newValue: value,
        source: 'mode compact',
      );
    } catch (e) {
      debugPrint('CompactModeSettings.setEnabled: $e');
    }
  }
}

/// Mesures de densité. Les cibles tactiles ne font PAS partie de cette liste :
/// elles restent à 48 dp dans les deux modes.
@immutable
class CompactMetrics {
  const CompactMetrics({
    required this.cardPadding,
    required this.cardGap,
    required this.titleFontSize,
    required this.iconSize,
    required this.iconBoxPadding,
    required this.buttonHorizontalPadding,
  });

  final double cardPadding;
  final double cardGap;
  final double titleFontSize;
  final double iconSize;
  final double iconBoxPadding;
  final double buttonHorizontalPadding;
}

const CompactMetrics kNormalMetrics = CompactMetrics(
  cardPadding: 18,
  cardGap: 14,
  titleFontSize: 16,
  iconSize: 20,
  iconBoxPadding: 8,
  buttonHorizontalPadding: 16,
);

const CompactMetrics kCompactMetrics = CompactMetrics(
  cardPadding: 11,
  cardGap: 8,
  titleFontSize: 14,
  iconSize: 18,
  iconBoxPadding: 6,
  buttonHorizontalPadding: 10,
);

CompactMetrics compactMetrics(bool enabled) =>
    enabled ? kCompactMetrics : kNormalMetrics;

/// Rend la densité disponible à tous les widgets sans passer par un état global
/// mutable lu pendant le rendu. Inséré une fois dans le builder de MaterialApp.
class CompactModeScope extends InheritedWidget {
  const CompactModeScope({
    super.key,
    required this.compact,
    required super.child,
  });

  final bool compact;

  static CompactModeScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CompactModeScope>();

  static bool of(BuildContext context) => maybeOf(context)?.compact ?? false;

  @override
  bool updateShouldNotify(CompactModeScope oldWidget) =>
      compact != oldWidget.compact;
}

/// Réduit seulement la densité visuelle du thème : aucune couleur, aucun
/// contraste et aucune direction de texte n'est modifié.
ThemeData applyCompactDensity(ThemeData base, bool compact) {
  if (!compact) return base;
  return base.copyWith(
    visualDensity: VisualDensity.compact,
    iconTheme: base.iconTheme.copyWith(size: kCompactMetrics.iconSize),
  );
}
