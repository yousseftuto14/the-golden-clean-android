import 'package:flutter/foundation.dart';

import 'clean_history.dart';
import 'models.dart';

/// Origine réelle d'une suggestion. Aucune autre source n'est autorisée.
enum SuggestionReason { habit, lowStorage, favorite }

/// Seuil d'espace libre (2 Gio) en deçà duquel une suggestion « espace faible »
/// peut être proposée. La valeur affichée reste celle mesurée par StatFs.
const int kLowStorageThresholdBytes = 2 * 1024 * 1024 * 1024;

/// Nombre maximum de suggestions affichées dans un écran.
const int kMaxContextualSuggestions = 3;

/// Suggestion calculée uniquement à partir de données déjà présentes :
/// résultat du scan, historique local, favoris et espace libre mesuré.
@immutable
class ContextualSuggestion {
  const ContextualSuggestion({
    required this.categoryId,
    required this.title,
    required this.bytes,
    required this.fileCount,
    required this.reason,
    required this.explanation,
  });

  final String categoryId;
  final String title;
  final int bytes;
  final int fileCount;
  final SuggestionReason reason;
  final String explanation;
}

/// Construit les suggestions sans jamais lancer d'action ni cocher de case.
///
/// Les catégories proposées existent dans le scan courant et ont un volume
/// réellement mesuré. En l'absence de données (historique vide, favoris vides,
/// espace libre inconnu), aucune suggestion n'est fabriquée.
List<ContextualSuggestion> buildContextualSuggestions({
  required Iterable<CleanCategory> categories,
  required DateTime now,
  required int freeStorageBytes,
  required Iterable<FreedCleanEntry> history,
  required Iterable<String> favoriteIds,
  int lowStorageThresholdBytes = kLowStorageThresholdBytes,
  int maxSuggestions = kMaxContextualSuggestions,
}) {
  if (maxSuggestions <= 0) return const <ContextualSuggestion>[];

  final usable = <String, CleanCategory>{};
  for (final category in categories) {
    if (category.id.isEmpty || category.bytes <= 0) continue;
    usable[category.id] = category;
  }
  if (usable.isEmpty) return const <ContextualSuggestion>[];

  final suggestions = <ContextualSuggestion>[];
  final added = <String>{};

  void add(String? id, SuggestionReason reason, String explanation) {
    if (id == null || added.contains(id)) return;
    final category = usable[id];
    if (category == null) return;
    added.add(id);
    suggestions.add(
      ContextualSuggestion(
        categoryId: id,
        title: category.title,
        bytes: category.bytes,
        fileCount: category.fileCount,
        reason: reason,
        explanation: explanation,
      ),
    );
  }

  final habitId = _habitCategoryId(history, now.hour, usable);
  add(
    habitId,
    SuggestionReason.habit,
    'Nettoyages enregistrés à cette heure (${now.hour} h).',
  );

  if (freeStorageBytes > 0 && freeStorageBytes < lowStorageThresholdBytes) {
    add(
      _largestId(usable, const <String>{}),
      SuggestionReason.lowStorage,
      'Espace libre mesuré : ${formatBytes(freeStorageBytes)}.',
    );
  }

  final favoriteSet = favoriteIds.toSet();
  final favoriteId = _largestId(usable, favoriteSet);
  add(
    favoriteId,
    SuggestionReason.favorite,
    'Catégorie épinglée dans tes favoris de nettoyage.',
  );

  if (suggestions.length > maxSuggestions) {
    return List<ContextualSuggestion>.unmodifiable(
      suggestions.sublist(0, maxSuggestions),
    );
  }
  return List<ContextualSuggestion>.unmodifiable(suggestions);
}

/// Catégorie la plus souvent nettoyée dans l'heure courante, d'après les
/// horodatages réellement enregistrés. Égalité départagée par le volume réel.
String? _habitCategoryId(
  Iterable<FreedCleanEntry> history,
  int hour,
  Map<String, CleanCategory> usable,
) {
  final counts = <String, int>{};
  for (final entry in history) {
    if (entry.at.hour != hour) continue;
    for (final id in entry.categoryBytes.keys) {
      if (id.isEmpty || !usable.containsKey(id)) continue;
      counts[id] = (counts[id] ?? 0) + 1;
    }
  }
  if (counts.isEmpty) return null;
  final entries = counts.entries.toList()
    ..sort((a, b) {
      final byCount = b.value.compareTo(a.value);
      if (byCount != 0) return byCount;
      final byBytes = usable[b.key]!.bytes.compareTo(usable[a.key]!.bytes);
      if (byBytes != 0) return byBytes;
      return a.key.compareTo(b.key);
    });
  return entries.first.key;
}

/// Plus gros volume réel, éventuellement restreint à un ensemble d'identifiants.
String? _largestId(Map<String, CleanCategory> usable, Set<String> allowed) {
  final candidates = usable.entries.where(
    (entry) => allowed.isEmpty || allowed.contains(entry.key),
  );
  CleanCategory? best;
  for (final entry in candidates) {
    if (best == null ||
        entry.value.bytes > best.bytes ||
        (entry.value.bytes == best.bytes && entry.key.compareTo(best.id) < 0)) {
      best = entry.value;
    }
  }
  return best?.id;
}
