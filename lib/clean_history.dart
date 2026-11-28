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

  const FreedCleanEntry({
    required this.at,
    required this.freedBytes,
    required this.deletedFiles,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'at': at.toIso8601String(),
        'freedBytes': freedBytes,
        'deletedFiles': deletedFiles,
      };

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
    );
  }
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
  Future<void> record(CleanResult result) async {
    if (result.freedBytes <= 0) return;
    _entries.add(
      FreedCleanEntry(
        at: DateTime.now(),
        freedBytes: result.freedBytes,
        deletedFiles: result.deletedFiles,
      ),
    );
    if (_entries.length > kCleanHistoryMaxEntries) {
      _entries.removeAt(0);
    }
    notifyListeners();
    await _persist();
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
