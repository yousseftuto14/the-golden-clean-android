import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';
import 'settings_history.dart';
import 'ui_kit.dart';

/// Clé persistée de l'ordre du tableau de bord. Aucun identifiant natif,
/// aucun canal et aucun paquet Kotlin ne dépend de cette clé.
const String kDashboardOrderKey = 'dashboard_order';

/// Identifiants stables des cartes réordonnables. Toute carte connue est
/// toujours présente : un ordre corrompu ne peut pas en faire disparaître une.
const List<String> kDashboardCardIds = <String>[
  'session',
  'update',
  'performance',
  'network',
  'storage',
];

/// Ordre persistant des cartes d'accueil, chargé avant le premier frame.
class DashboardOrderSettings {
  DashboardOrderSettings._();

  static final ValueNotifier<List<String>> order =
      ValueNotifier<List<String>>(List<String>.unmodifiable(kDashboardCardIds));

  /// Complète toujours la liste avec les cartes manquantes et ignore les id
  /// inconnus : aucune carte perdue, même après une mise à jour.
  static List<String> normalize(List<Object?>? raw) {
    if (raw == null) return List<String>.unmodifiable(kDashboardCardIds);
    final known = <String>[];
    for (final value in raw) {
      final id = value.toString();
      if (kDashboardCardIds.contains(id) && !known.contains(id)) known.add(id);
    }
    for (final id in kDashboardCardIds) {
      if (!known.contains(id)) known.add(id);
    }
    return List<String>.unmodifiable(known);
  }

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      order.value = normalize(prefs.getStringList(kDashboardOrderKey));
    } catch (e) {
      debugPrint('DashboardOrderSettings.load: $e');
      order.value = normalize(null);
    }
  }

  static Future<void> setOrder(List<String> next) async {
    order.value = normalize(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getStringList(kDashboardOrderKey);
      await prefs.setStringList(kDashboardOrderKey, List<String>.from(order.value));
      await settingsHistory.record(
        key: kDashboardOrderKey,
        oldValue: old?.join('|'),
        newValue: order.value.join('|'),
        source: 'ordre du tableau de bord',
      );
    } catch (e) {
      debugPrint('DashboardOrderSettings.setOrder: $e');
    }
  }

  static Future<void> reset() => setOrder(kDashboardCardIds);

  static Future<void> move(String id, int delta) async {
    final current = List<String>.from(order.value);
    final from = current.indexOf(id);
    if (from < 0) return;
    final to = from + delta;
    if (to < 0 || to >= current.length) return;
    current.removeAt(from);
    current.insert(to, id);
    await setOrder(current);
  }
}

/// Encadre une carte du tableau de bord avec une hauteur fixe (aucun décalage
/// entre le premier frame et la stabilisation), des commandes accessibles
/// Monter/Descendre et une poignée de glisser après long-appui.
class DashboardCardFrame extends StatelessWidget {
  final String id;
  final double height;
  final Widget card;
  final int index;
  final int listIndex;
  final int total;
  final ValueChanged<int> onReorder;

  const DashboardCardFrame({
    super.key,
    required this.id,
    required this.height,
    required this.card,
    required this.index,
    required this.listIndex,
    required this.total,
    required this.onReorder,
  });

  @override
  Widget build(BuildContext context) {
    final up = tr('Monter');
    final down = tr('Descendre');
    final drag = tr('Glisser après un long-appui');
    return Semantics(
      container: true,
      label: '${tr('Carte')} $index ${tr('sur')} $total',
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Tooltip(
                  message: drag,
                  child: Semantics(
                    label: drag,
                    button: true,
                    child: const SizedBox(
                      width: kMinTouchTarget,
                      height: kMinTouchTarget,
                      child: Icon(Icons.drag_indicator, size: 20),
                    ),
                  ),
                ),
                AccessibleIconButton(
                  icon: Icons.arrow_upward,
                  label: up,
                  onPressed: index > 0 ? () => onReorder(index - 1) : null,
                ),
                AccessibleIconButton(
                  icon: Icons.arrow_downward,
                  label: down,
                  onPressed: index < total - 1 ? () => onReorder(index + 1) : null,
                ),
              ],
            ),
            Expanded(
              child: ReorderableDelayedDragStartListener(
                key: ValueKey('drag_$id'),
                index: listIndex,
                child: ClipRect(
                  child: SingleChildScrollView(
                    physics: const NeverScrollableScrollPhysics(),
                    child: card,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
