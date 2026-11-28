import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Trace locale d'un APK réellement téléchargé par l'application.
/// Aucune entrée n'est créée pour un fichier non vérifié.
@immutable
class DownloadRecord {
  const DownloadRecord({
    required this.path,
    required this.version,
    required this.bytes,
    required this.sha256,
    required this.downloadedAt,
  });

  final String path;
  final String version;
  final int bytes;
  final String sha256;
  final DateTime downloadedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'path': path,
        'version': version,
        'bytes': bytes,
        'sha256': sha256,
        'downloadedAt': downloadedAt.toIso8601String(),
      };

  static DownloadRecord? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = raw.map((k, v) => MapEntry<String, dynamic>(k.toString(), v));
    final path = map['path'];
    final version = map['version'];
    final bytes = map['bytes'];
    final sha = map['sha256'];
    final at = DateTime.tryParse(map['downloadedAt']?.toString() ?? '');
    if (path is! String || path.isEmpty || version is! String || at == null) {
      return null;
    }
    if (bytes is! num || bytes <= 0 || sha is! String || sha.isEmpty) return null;
    return DownloadRecord(
      path: path,
      version: version,
      bytes: bytes.toInt(),
      sha256: sha,
      downloadedAt: at,
    );
  }
}

/// Persistance locale, résistante aux données corrompues : une entrée invalide
/// est ignorée sans effacer les autres. Aucune donnée n'est envoyée en ligne.
class DownloadRecordStore {
  DownloadRecordStore._();

  static const String prefKey = 'downloaded_versions_v1';
  static const int maxRecords = 30;

  static Future<List<DownloadRecord>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefKey);
      if (raw == null || raw.isEmpty) return <DownloadRecord>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <DownloadRecord>[];
      return decoded
          .map(DownloadRecord.tryFromJson)
          .whereType<DownloadRecord>()
          .take(maxRecords)
          .toList(growable: false);
    } catch (e) {
      debugPrint('DownloadRecordStore.load: $e');
      return <DownloadRecord>[];
    }
  }

  static Future<void> record(DownloadRecord entry) async {
    final current = await load();
    final next = <DownloadRecord>[entry];
    for (final existing in current) {
      if (existing.path == entry.path) continue;
      next.add(existing);
      if (next.length >= maxRecords) break;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        prefKey,
        jsonEncode(next.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('DownloadRecordStore.record: $e');
    }
  }
}
