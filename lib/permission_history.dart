import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Journal LOCAL et horodaté des autorisations demandées/accordées/refusées.
/// Zéro télémétrie : aucune donnée ne quitte l'appareil, aucun identifiant
/// d'appareil n'est enregistré.
const String kPermissionHistoryKey = 'permission_history_v1';
const int kMaxPermissionEvents = 200;

@immutable
class PermissionEvent {
  final String at;
  final String permission;
  final String status;
  final String detail;

  const PermissionEvent({
    required this.at,
    required this.permission,
    required this.status,
    required this.detail,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'at': at,
        'permission': permission,
        'status': status,
        'detail': detail,
      };

  factory PermissionEvent.fromJson(Map<String, dynamic> map) => PermissionEvent(
        at: (map['at'] as String?) ?? '',
        permission: (map['permission'] as String?) ?? '',
        status: (map['status'] as String?) ?? '',
        detail: (map['detail'] as String?) ?? '',
      );

  String get line => '$at · $permission · $status${detail.isEmpty ? '' : ' · $detail'}';
}

class PermissionHistory {
  PermissionHistory._();

  static final ValueNotifier<List<PermissionEvent>> events =
      ValueNotifier<List<PermissionEvent>>(<PermissionEvent>[]);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kPermissionHistoryKey) ?? '';
      events.value = parse(raw);
    } catch (e) {
      events.value = <PermissionEvent>[];
    }
  }

  static List<PermissionEvent> parse(String raw) {
    if (raw.trim().isEmpty) return <PermissionEvent>[];
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      // Stockage corrompu : on repart d'un journal vide, jamais d'une exception.
      return <PermissionEvent>[];
    }
    if (decoded is! List) return <PermissionEvent>[];
    final result = <PermissionEvent>[];
    for (final entry in decoded) {
      if (entry is! Map) continue;
      final event = PermissionEvent.fromJson(
        entry.map((k, v) => MapEntry<String, dynamic>(k.toString(), v)),
      );
      if (event.permission.isEmpty || event.status.isEmpty) continue;
      result.add(event);
    }
    final start = result.length > kMaxPermissionEvents
        ? result.length - kMaxPermissionEvents
        : 0;
    return List<PermissionEvent>.unmodifiable(result.sublist(start));
  }

  static Future<void> record(
    String permission,
    String status, {
    String detail = '',
  }) async {
    final event = PermissionEvent(
      at: DateTime.now().toIso8601String(),
      permission: permission.trim().isEmpty ? 'inconnue' : permission.trim(),
      status: status.trim().isEmpty ? 'inconnu' : status.trim(),
      detail: detail.trim(),
    );
    final next = <PermissionEvent>[...events.value, event];
    if (next.length > kMaxPermissionEvents) {
      next.removeRange(0, next.length - kMaxPermissionEvents);
    }
    events.value = List<PermissionEvent>.unmodifiable(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kPermissionHistoryKey,
        jsonEncode(next.map((e) => e.toJson()).toList()),
      );
    } catch (e) {
      // L'affichage reste honnête même si l'écriture a échoué.
      debugPrint('PermissionHistory.record: $e');
    }
  }

  /// Export local texte, sans réseau ni métadonnées supplémentaires.
  static String exportTxt() {
    if (events.value.isEmpty) return '';
    final buffer = StringBuffer('Journal local des autorisations\n');
    for (final event in events.value) {
      buffer.writeln(event.line);
    }
    return buffer.toString();
  }
}
