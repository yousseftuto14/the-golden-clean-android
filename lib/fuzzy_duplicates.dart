import 'dart:math' as math;

/// Normalisation prudente des noms de fichiers pour la détection de doublons
/// flous. On retire seulement les marqueurs de copie et la casse : jamais le
/// contenu, jamais l'extension (elle est comparée séparément).
String normalizeFileName(String raw) {
  var value = raw.toLowerCase().trim();
  value = value.replaceAll(RegExp(r'[_\u00a0]+'), ' ');
  // L'extension est conservée telle quelle : on ne normalise que le nom de base.
  final dot = value.lastIndexOf('.');
  final base = dot > 0 ? value.substring(0, dot) : value;
  final extension = dot > 0 ? value.substring(dot) : '';
  var normalized = base;
  normalized = normalized.replaceAll(RegExp(r'\s*\(\s*\d+\s*\)\s*'), ' ');
  normalized = normalized.replaceAll(RegExp(r'\s*\[\s*\d+\s*\]\s*'), ' ');
  normalized = normalized.replaceAll(
    RegExp(r'\s*[-–—]?\s*(copie|copy|copia|kopya)\s*\d*\s*$'),
    ' ',
  );
  normalized = normalized.replaceAll(RegExp(r'\s*[-–—]\s*(copie|copy)\b.*$'), ' ');
  normalized = normalized.replaceAll(RegExp(r'\s+'), ' ').trim();
  return '$normalized$extension';
}

/// Distance de Levenshtein exacte, implémentée en Dart (sans dépendance).
int levenshtein(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var previous = List<int>.generate(b.length + 1, (i) => i);
  var current = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    current[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      current[j] = math.min(
        math.min(current[j - 1] + 1, previous[j] + 1),
        previous[j - 1] + cost,
      );
    }
    final swap = previous;
    previous = current;
    current = swap;
  }
  return previous[b.length];
}

/// Similarité bornée entre 0 et 1, calculée sur les noms normalisés.
double nameSimilarity(String first, String second) {
  final a = normalizeFileName(first);
  final b = normalizeFileName(second);
  if (a.isEmpty && b.isEmpty) return 1.0;
  final longest = math.max(a.length, b.length);
  if (longest == 0) return 1.0;
  return (1.0 - levenshtein(a, b) / longest).clamp(0.0, 1.0);
}

/// Score de groupe conservateur : la similarité la plus faible du groupe.
/// Ainsi, un groupe affiché comme proche l'est réellement pour tous ses noms.
double groupSimilarity(List<String> names) {
  if (names.length < 2) return 1.0;
  var lowest = 1.0;
  for (var i = 0; i < names.length; i++) {
    for (var j = i + 1; j < names.length; j++) {
      lowest = math.min(lowest, nameSimilarity(names[i], names[j]));
    }
  }
  return lowest;
}

/// Libellé lisible du score, sans jamais inventer de précision.
String scoreLabel(double score) => '${(score * 100).round()} %';
