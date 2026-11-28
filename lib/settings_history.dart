import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clé dédiée, distincte des réglages eux-mêmes et de l'historique de nettoyage.
const String kSettingsHistoryKey = 'settings_history_v1';

/// Rotation stricte : au plus 100 changements conservés sur le téléphone.
const int kSettingsHistoryMaxEntries = 100;

/// Longueur maximale d'une valeur stockée : évite un fichier de préférences
/// gonflé par une saisie accidentelle.
const int kSettingValueMaxLength = 240;

/// Un changement de réglage réellement observé, horodaté en ISO 8601.
@immutable
class SettingChange {
  const SettingChange({
    required this.at,
    required this.key,
    required this.oldValue,
    required this.newValue,
    required this.source,
  });

  final DateTime at;
  final String key;
  final String? oldValue;
  final String? newValue;
  final String source;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'at': at.toIso8601String(),
        'key': key,
        'oldValue': oldValue,
        'newValue': newValue,
        'source': source,
      };

  /// Validation stricte : une entrée invalide est ignorée, jamais réparée
  /// avec une valeur inventée.
  static SettingChange? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final key = raw['key'];
    if (key is! String || key.isEmpty) return null;
    final stamp = raw['at'];
    final at = stamp is String ? DateTime.tryParse(stamp) : null;
    if (at == null) return null;
    final source = raw['source'];
    return SettingChange(
      at: at,
      key: key,
      oldValue: _validValue(raw['oldValue']),
      newValue: _validValue(raw['newValue']),
      source: source is String && source.isNotEmpty
          ? source
          : 'source inconnue',
    );
  }

  static String? _validValue(dynamic raw) {
    if (raw == null) return null;
    if (raw is! String || raw.isEmpty) return null;
    if (raw.length > kSettingValueMaxLength) return null;
    return raw;
  }
}

/// Normalise une valeur de préférence pour l'historique, sans inventer de
/// texte. Les listes sont jointes par `|` après validation de chaque élément.
String? normalizeSettingValue(Object? value) {
  if (value == null) return null;
  final String raw;
  if (value is bool) {
    raw = value ? 'true' : 'false';
  } else if (value is num) {
    raw = value.toString();
  } else if (value is String) {
    raw = value;
  } else if (value is Iterable) {
    final parts = value
        .map((item) => item?.toString() ?? '')
        .where((part) => part.isNotEmpty && !part.contains('|'))
        .toList();
    raw = parts.join('|');
  } else {
    return null;
  }
  if (raw.isEmpty || raw.length > kSettingValueMaxLength) return null;
  return raw;
}

/// Rotation déterministe : seules les entrées les plus anciennes sont retirées.
List<SettingChange> rotateSettingsHistory(
  Iterable<SettingChange> entries, {
  int max = kSettingsHistoryMaxEntries,
}) {
  if (max <= 0) return const <SettingChange>[];
  final sorted = entries.toList()..sort((a, b) => a.at.compareTo(b.at));
  if (sorted.length <= max) return List<SettingChange>.unmodifiable(sorted);
  return List<SettingChange>.unmodifiable(
    sorted.sublist(sorted.length - max),
  );
}

/// Échappement CSV : guillemets doublés et neutralisation des formules.
String csvSettingCell(String? value) {
  var text = value ?? '';
  if (RegExp(r'^[=+\-@\t\r]').hasMatch(text)) text = "'$text";
  return '"${text.replaceAll('"', '""')}"';
}

String formatSettingsHistoryTxt(List<SettingChange> entries) {
  final buffer = StringBuffer()
    ..writeln('Historique des réglages — The Golden Clean')
    ..writeln('horodatage ISO | clé | ancienne valeur | nouvelle valeur | source');
  for (final entry in entries) {
    buffer.writeln(
      '${entry.at.toIso8601String()} | ${entry.key} | '
      '${entry.oldValue ?? '(aucune)'} -> '
      '${entry.newValue ?? '(aucune)'} | ${entry.source}',
    );
  }
  return buffer.toString();
}

String formatSettingsHistoryJson(List<SettingChange> entries) =>
    jsonEncode(entries.map((entry) => entry.toJson()).toList());

String formatSettingsHistoryCsv(List<SettingChange> entries) {
  final buffer = StringBuffer()
    ..writeln('horodatage;cle;ancienne_valeur;nouvelle_valeur;source');
  for (final entry in entries) {
    buffer.writeln(
      <String?>[
        entry.at.toIso8601String(),
        entry.key,
        entry.oldValue,
        entry.newValue,
        entry.source,
      ].map(csvSettingCell).join(';'),
    );
  }
  return buffer.toString();
}

String formatSettingsHistory(String format, List<SettingChange> entries) {
  switch (format.toLowerCase()) {
    case 'json':
      return formatSettingsHistoryJson(entries);
    case 'csv':
      return formatSettingsHistoryCsv(entries);
    default:
      return formatSettingsHistoryTxt(entries);
  }
}

/// Historique local des changements de réglages. Stockage borné, vérifié à la
/// lecture, sans réseau et sans donnée autre que les préférences de l'app.
class SettingsHistory extends ChangeNotifier {
  final List<SettingChange> _entries = <SettingChange>[];

  List<SettingChange> get entries =>
      List<SettingChange>.unmodifiable(_entries);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kSettingsHistoryKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final loaded = <SettingChange>[];
      for (final item in decoded) {
        final entry = SettingChange.tryFromJson(item);
        if (entry != null) loaded.add(entry);
      }
      _entries
        ..clear()
        ..addAll(rotateSettingsHistory(loaded));
      notifyListeners();
    } catch (e) {
      debugPrint('SettingsHistory.load: $e');
    }
  }

  /// N'enregistre qu'un changement réel. [oldValue]/[newValue] sont fournis
  /// par le setter qui a constaté la valeur avant et après écriture.
  Future<void> record({
    required String key,
    required Object? oldValue,
    required Object? newValue,
    required String source,
  }) async {
    if (key.isEmpty) return;
    final oldText = normalizeSettingValue(oldValue);
    final newText = normalizeSettingValue(newValue);
    if (oldText == newText) return;
    _entries.add(
      SettingChange(
        at: DateTime.now(),
        key: key,
        oldValue: oldText,
        newValue: newText,
        source: source,
      ),
    );
    final kept = rotateSettingsHistory(_entries);
    _entries
      ..clear()
      ..addAll(kept);
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kSettingsHistoryKey,
        jsonEncode(_entries.map((entry) => entry.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('SettingsHistory.persist: $e');
    }
  }
}

/// Instance unique partagée par tous les setters de réglages.
final SettingsHistory settingsHistory = SettingsHistory();
