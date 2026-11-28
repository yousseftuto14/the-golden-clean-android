import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'clean_history.dart';
import 'clean_profiles.dart';
import 'services.dart';

/// Données synchronisées : uniquement réglages d'interface, profils et
/// historique réel des nettoyages. Aucun journal, cache, fichier ou secret
/// n'est inclus. La clé `task_ids` est acceptée à la place de `profiles`
/// pour rester compatible avec l'export côté PC.
@immutable
class LanSyncPayload {
  const LanSyncPayload({
    required this.settings,
    required this.profiles,
    required this.history,
  });

  factory LanSyncPayload.empty() => const LanSyncPayload(
        settings: <String, Object>{},
        profiles: <CleanProfile>[],
        history: <FreedCleanEntry>[],
      );

  final Map<String, Object> settings;
  final List<CleanProfile> profiles;
  final List<FreedCleanEntry> history;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'settings': Map<String, Object>.from(settings),
        'profiles': profiles.map((p) => p.toJson()).toList(),
        'history': history
            .map(
              (e) => <String, dynamic>{
                'time': e.at.toIso8601String(),
                'bytes': e.freedBytes,
              },
            )
            .toList(),
      };

  String encode() => jsonEncode(toJson());

  /// Validation stricte avant toute écriture. Renvoie null si une donnée est
  /// invalide, afin qu'aucune valeur inventée ne soit jamais appliquée.
  static LanSyncPayload? tryParse(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final root = decoded.map(
        (k, v) => MapEntry<String, dynamic>(k.toString(), v),
      );
      final keys = root.keys.toSet();
      final allowed = <String>{'settings', 'history'};
      if (keys.contains('profiles')) allowed.add('profiles');
      if (keys.contains('task_ids')) allowed.add('task_ids');
      if (!keys.every(allowed.contains)) return null;
      if (keys.contains('profiles') && keys.contains('task_ids')) return null;

      final rawSettings = root['settings'];
      if (rawSettings is! Map || rawSettings.isEmpty) return null;
      final settingsMap = rawSettings.map(
        (k, v) => MapEntry<String, dynamic>(k.toString(), v),
      );
      // Le JSON des réglages est validé par la même passe stricte que
      // l'import local ; la clé des profils est exclue (champ dédié).
      if (settingsMap.containsKey(kCleanProfilesKey)) return null;
      final plan = SettingsService.parseSettingsJson(jsonEncode(settingsMap));
      if (!plan.ok) return null;

      final rawProfiles = root.containsKey('profiles')
          ? root['profiles']
          : root['task_ids'];
      if (rawProfiles is! List ||
          rawProfiles.length > kCleanProfilesMaxCount) {
        return null;
      }
      final profiles = <CleanProfile>[];
      final names = <String>{};
      for (final item in rawProfiles) {
        final profile = CleanProfile.tryFromJson(item);
        if (profile == null || names.contains(profile.name)) return null;
        names.add(profile.name);
        profiles.add(profile);
      }

      final rawHistory = root['history'];
      if (rawHistory is! List) return null;
      if (rawHistory.length > kCleanHistoryMaxEntries) return null;
      final history = <FreedCleanEntry>[];
      for (final item in rawHistory) {
        if (item is! Map) return null;
        final time = item['time'];
        final bytes = item['bytes'];
        if (time is! String || bytes is! int || bytes < 0) return null;
        final at = DateTime.tryParse(time);
        if (at == null) return null;
        history.add(FreedCleanEntry(at: at, freedBytes: bytes, deletedFiles: 0));
      }

      return LanSyncPayload(
        settings: Map<String, Object>.unmodifiable(plan.toApply),
        profiles: List<CleanProfile>.unmodifiable(profiles),
        history: List<FreedCleanEntry>.unmodifiable(history),
      );
    } catch (e) {
      debugPrint('LanSyncPayload.tryParse: $e');
      return null;
    }
  }
}

/// Lecture, écriture et validation des données locales autorisées.
/// Le pont natif [LanSyncService] est exposé dans services.dart.
class LanSyncData {
  LanSyncData._();

  /// Construit la charge utile depuis les seules sources locales autorisées.
  static Future<LanSyncPayload> buildLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final settings = <String, Object>{};
    for (final key in SettingsService.exportableKeys) {
      if (key == kCleanProfilesKey || !prefs.containsKey(key)) continue;
      final value = prefs.get(key);
      if (value is String || value is bool || value is int || value is double) {
        settings[key] = value as Object;
      }
    }
    final profiles = await CleanProfiles.loadProfiles();
    final history = cleanHistory.entries;
    return LanSyncPayload(
      settings: Map<String, Object>.unmodifiable(settings),
      profiles: profiles,
      history: history,
    );
  }

  /// Applique une charge utile déjà validée. Toutes les écritures passent par
  /// les services existants, qui rafraîchissent les notifiers de l'interface.
  static Future<String> apply(LanSyncPayload payload) async {
    final plan = SettingsService.parseSettingsJson(jsonEncode(payload.settings));
    if (!plan.ok) return plan.message;
    final settingsMessage = await SettingsService.applySettings(plan);
    final profilesOk = await CleanProfiles.replaceAll(payload.profiles);
    final historyCount = await cleanHistory.replaceEntries(payload.history);
    return '$settingsMessage Profils : '
        '${profilesOk ? payload.profiles.length : 0} restauré(s). '
        'Historique : $historyCount entrée(s) restaurée(s).';
  }
}
