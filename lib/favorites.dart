import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Épinglage local des catégories/tâches de nettoyage les plus utilisées.
/// Aucune donnée n'est envoyée : uniquement des identifiants connus.
const String kCleanFavoritesKey = 'clean_favorites_v1';
const int kMaxCleanFavorites = 12;

class CleaningFavorites {
  CleaningFavorites._();

  static final ValueNotifier<List<String>> ids =
      ValueNotifier<List<String>>(<String>[]);

  /// Lecture tolérante : une valeur corrompue ne peut pas empêcher l'ouverture
  /// de l'écran de nettoyage, elle est simplement ignorée.
  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(kCleanFavoritesKey) ?? <String>[];
      ids.value = normalize(stored);
    } catch (e) {
      ids.value = <String>[];
    }
  }

  static List<String> normalize(Iterable<Object?> raw) {
    final seen = <String>{};
    final result = <String>[];
    for (final value in raw) {
      if (value is! String) continue;
      final id = value.trim();
      if (id.isEmpty || id.length > 80 || !seen.add(id)) continue;
      result.add(id);
      if (result.length == kMaxCleanFavorites) break;
    }
    return List<String>.unmodifiable(result);
  }

  static Future<bool> toggle(String id) async {
    final clean = id.trim();
    if (clean.isEmpty || clean.length > 80) return false;
    final next = List<String>.from(ids.value);
    if (next.contains(clean)) {
      next.remove(clean);
    } else {
      if (next.length >= kMaxCleanFavorites) return false;
      next.add(clean);
    }
    ids.value = List<String>.unmodifiable(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(kCleanFavoritesKey, next);
      return true;
    } catch (e) {
      return false;
    }
  }

  static bool isFavorite(String id) => ids.value.contains(id);
}

/// Réordonne sans jamais supprimer : les favoris remontent en tête, le reste
/// conserve son ordre d'origine. Fonction pure, testable sans widget.
List<CleanCategory> pinFavorites(
  Iterable<CleanCategory> categories,
  Iterable<String> favoriteIds,
) {
  final favorites = favoriteIds.toSet();
  final pinned = <CleanCategory>[];
  final others = <CleanCategory>[];
  for (final category in categories) {
    if (favorites.contains(category.id)) {
      pinned.add(category);
    } else {
      others.add(category);
    }
  }
  return <CleanCategory>[...pinned, ...others];
}
