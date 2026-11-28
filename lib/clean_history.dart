import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Clé dédiée, distincte des réglages existants (haptique, thème).
const String kCleanHistoryKey = 'clean_freed_history_v1';

/// Historique borné : au plus 30 nettoyages conservés sur le téléphone.
const int kCleanHistoryMaxEntries = 30;

/// Une entrée = un nettoyage réellement effectué, horodaté.
class FreedCleanEntry {
  final DateTime at;
  final int freedBytes;
  final int deletedFiles;

  /// Octets réellement supprimés par catégorie, renvoyés par le plugin natif.
  /// Une entrée ancienne peut ne pas en avoir : elle reste comptabilisée dans
  /// « Autres », sans valeur inventée ni estimation.
  final Map<String, int> categoryBytes;

  /// Libellés réels des catégories au moment du nettoyage (issus du scan).
  final Map<String, String> categoryTitles;

  const FreedCleanEntry({
    required this.at,
    required this.freedBytes,
    required this.deletedFiles,
    this.categoryBytes = const <String, int>{},
    this.categoryTitles = const <String, String>{},
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'at': at.toIso8601String(),
        'freedBytes': freedBytes,
        'deletedFiles': deletedFiles,
        'categoryBytes': categoryBytes,
        'categoryTitles': categoryTitles,
      };

  static Map<String, int> _parseBytes(dynamic raw) {
    if (raw is! Map) return const <String, int>{};
    final result = <String, int>{};
    raw.forEach((key, value) {
      if (key is String && value is num && value >= 0) {
        result[key] = value.round();
      }
    });
    return Map<String, int>.unmodifiable(result);
  }

  static Map<String, String> _parseTitles(dynamic raw) {
    if (raw is! Map) return const <String, String>{};
    final result = <String, String>{};
    raw.forEach((key, value) {
      if (key is String && value is String && value.isNotEmpty) {
        result[key] = value;
      }
    });
    return Map<String, String>.unmodifiable(result);
  }

  static FreedCleanEntry? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final bytes = raw['freedBytes'];
    if (bytes is! num || bytes < 0) return null;
    final stamp = raw['at'];
    final at = stamp is String ? DateTime.tryParse(stamp) : null;
    if (at == null) return null;
    final files = raw['deletedFiles'];
    return FreedCleanEntry(
      at: at,
      freedBytes: bytes.round(),
      deletedFiles: files is num && files >= 0 ? files.round() : 0,
      categoryBytes: _parseBytes(raw['categoryBytes']),
      categoryTitles: _parseTitles(raw['categoryTitles']),
    );
  }
}

/// Part réelle d'une catégorie dans le camembert des octets libérés.
@immutable
class CategoryFreed {
  const CategoryFreed({
    required this.id,
    required this.label,
    required this.bytes,
  });

  final String id;
  final String label;
  final int bytes;
}

/// Une journée calendaire (heure locale) de l'historique réel.
/// Les jours sans nettoyage sont conservés à zéro pour afficher une vraie
/// chronologie de 30 jours, sans combler les jours manquants avec des données.
class DailyFreed {
  final DateTime day;
  final int freedBytes;
  final int cleanCount;
  final int deletedFiles;

  const DailyFreed({
    required this.day,
    required this.freedBytes,
    required this.cleanCount,
    required this.deletedFiles,
  });

  bool get isEmpty => cleanCount == 0;
}

/// Une plage horaire (0 à 23, heure locale) de l'historique réel.
@immutable
class HourlyFreed {
  const HourlyFreed({
    required this.hour,
    required this.freedBytes,
    required this.cleanCount,
    required this.deletedFiles,
  });

  final int hour;
  final int freedBytes;
  final int cleanCount;
  final int deletedFiles;

  bool get isEmpty => cleanCount == 0;
}

/// Construit 24 buckets UNIQUEMENT à partir des horodatages réellement
/// enregistrés. Une heure sans nettoyage reste à zéro : aucune valeur n'est
/// répartie artificiellement entre les heures.
List<HourlyFreed> buildHourlyDistribution(Iterable<FreedCleanEntry> entries) {
  final bytes = List<int>.filled(24, 0);
  final counts = List<int>.filled(24, 0);
  final files = List<int>.filled(24, 0);
  for (final entry in entries) {
    final hour = entry.at.hour;
    if (hour < 0 || hour > 23) continue;
    bytes[hour] += entry.freedBytes;
    counts[hour] += 1;
    files[hour] += entry.deletedFiles;
  }
  return List<HourlyFreed>.generate(
    24,
    (hour) => HourlyFreed(
      hour: hour,
      freedBytes: bytes[hour],
      cleanCount: counts[hour],
      deletedFiles: files[hour],
    ),
    growable: false,
  );
}

/// Source de données unique du graphique : les résultats renvoyés par
/// `StatsService.cleanSelected(...)`. Rien n'est estimé ni généré.
class CleanHistory extends ChangeNotifier {
  final List<FreedCleanEntry> _entries = <FreedCleanEntry>[];

  List<FreedCleanEntry> get entries => List<FreedCleanEntry>.unmodifiable(_entries);

  int get totalFreedBytes =>
      _entries.fold<int>(0, (sum, entry) => sum + entry.freedBytes);

  /// Valeurs en octets, une par nettoyage, dans l'ordre chronologique.
  List<double> get freedValues => _entries
      .map((entry) => entry.freedBytes.toDouble())
      .toList(growable: false);

  /// Répartition réelle par catégorie, agrégée sur toutes les entrées.
  /// Les entrées enregistrées avant l'ajout des catégories n'ont pas de
  /// ventilation : elles sont regroupées dans « Autres », jamais réparties
  /// arbitrairement entre les catégories connues.
  List<CategoryFreed> byCategory() {
    final bytes = <String, int>{};
    final labels = <String, String>{};
    var other = 0;
    for (final entry in _entries) {
      var attributed = 0;
      entry.categoryBytes.forEach((id, value) {
        attributed += value;
        bytes[id] = (bytes[id] ?? 0) + value;
        final title = entry.categoryTitles[id];
        if (title != null && title.isNotEmpty) labels[id] = title;
      });
      if (entry.freedBytes > attributed) {
        other += entry.freedBytes - attributed;
      }
    }
    final result = bytes.entries
        .map(
          (e) => CategoryFreed(
            id: e.key,
            label: labels[e.key] ?? e.key,
            bytes: e.value,
          ),
        )
        .where((c) => c.bytes > 0)
        .toList()
      ..sort((a, b) => b.bytes.compareTo(a.bytes));
    if (other > 0) {
      result.add(
        CategoryFreed(id: 'other', label: 'Autres', bytes: other),
      );
    }
    return List<CategoryFreed>.unmodifiable(result);
  }

  /// 30 journées calendaires, de la plus ancienne à aujourd'hui inclus.
  /// Chaque valeur provient uniquement des entrées réellement enregistrées.
  List<DailyFreed> last30Days({DateTime? now}) {
    final today = now ?? DateTime.now();
    final days = List<DateTime>.generate(
      30,
      (i) => DateTime(today.year, today.month, today.day - (29 - i)),
    );
    final positions = <DateTime, int>{
      for (var i = 0; i < days.length; i++) days[i]: i,
    };
    final bytes = List<int>.filled(30, 0);
    final counts = List<int>.filled(30, 0);
    final files = List<int>.filled(30, 0);
    for (final entry in _entries) {
      final key = DateTime(entry.at.year, entry.at.month, entry.at.day);
      final i = positions[key];
      if (i == null) continue;
      bytes[i] += entry.freedBytes;
      counts[i] += 1;
      files[i] += entry.deletedFiles;
    }
    return List<DailyFreed>.generate(
      30,
      (i) => DailyFreed(
        day: days[i],
        freedBytes: bytes[i],
        cleanCount: counts[i],
        deletedFiles: files[i],
      ),
      growable: false,
    );
  }

  /// Distribution horaire des nettoyages réellement enregistrés.
  List<HourlyFreed> hourlyDistribution() =>
      buildHourlyDistribution(_entries);

  /// Total réel libéré sur les 30 derniers jours (aucune estimation).
  int get totalFreedBytesLast30Days => last30Days().fold<int>(
        0,
        (sum, day) => sum + day.freedBytes,
      );

  /// Nombre de nettoyages réellement effectués sur les 30 derniers jours.
  int get cleanCountLast30Days => last30Days().fold<int>(
        0,
        (sum, day) => sum + day.cleanCount,
      );

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kCleanHistoryKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;

      final loaded = <FreedCleanEntry>[];
      for (final item in decoded) {
        final entry = FreedCleanEntry.tryFromJson(item);
        if (entry != null) loaded.add(entry);
      }
      loaded.sort((a, b) => a.at.compareTo(b.at));
      if (loaded.length > kCleanHistoryMaxEntries) {
        loaded.removeRange(0, loaded.length - kCleanHistoryMaxEntries);
      }
      _entries
        ..clear()
        ..addAll(loaded);
      notifyListeners();
    } catch (e) {
      debugPrint('CleanHistory.load: $e');
    }
  }

  /// Enregistre uniquement un gain réellement mesuré (freedBytes > 0).
  /// [categoryTitles] associe les identifiants renvoyés par le nettoyage aux
  /// libellés réels du scan : rien n'est inventé si un libellé manque.
  Future<void> record(
    CleanResult result, {
    Map<String, String> categoryTitles = const <String, String>{},
  }) async {
    if (result.freedBytes <= 0) return;
    _entries.add(
      FreedCleanEntry(
        at: DateTime.now(),
        freedBytes: result.freedBytes,
        deletedFiles: result.deletedFiles,
        categoryBytes: result.categoryBytes,
        categoryTitles: categoryTitles,
      ),
    );
    if (_entries.length > kCleanHistoryMaxEntries) {
      _entries.removeAt(0);
    }
    notifyListeners();
    await _persist();
  }

  /// Remplace l'historique par des entrées validées, uniquement lors d'une
  /// synchronisation locale explicite. Aucune valeur n'est générée ici.
  Future<int> replaceEntries(List<FreedCleanEntry> entries) async {
    final next = List<FreedCleanEntry>.from(entries)
      ..sort((a, b) => a.at.compareTo(b.at));
    if (next.length > kCleanHistoryMaxEntries) {
      next.removeRange(0, next.length - kCleanHistoryMaxEntries);
    }
    _entries
      ..clear()
      ..addAll(next);
    notifyListeners();
    await _persist();
    return _entries.length;
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kCleanHistoryKey,
        jsonEncode(_entries.map((entry) => entry.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('CleanHistory.persist: $e');
    }
  }
}

/// Instance globale partagée entre le nettoyage et l'affichage du graphique.
final CleanHistory cleanHistory = CleanHistory();
