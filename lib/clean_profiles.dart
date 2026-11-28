import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clé dédiée aux profils de nettoyage, distincte de l'historique et des
/// réglages d'apparence. Aucun de ces profils ne lance de nettoyage tout seul.
const String kCleanProfilesKey = 'clean_profiles_v1';

/// Limites bornées : évite un fichier de préférences qui grandit sans fin.
const int kCleanProfilesMaxCount = 20;
const int kCleanProfilesMaxNameLength = 40;

/// Identifiants stables correspondant exactement aux catégories renvoyées par
/// `StatsService.scanCleanables()` (voir DeviceStatsPlugin.scanCleanables).
/// Cette liste locale permet de valider un profil même avant toute analyse.
const Set<String> kStableCleanCategoryIds = <String>{
  'app_cache',
  'thumbnails',
  'app_caches',
  'temp_files',
  'old_apks',
  'old_downloads',
  'old_screenshots',
};

/// Notifié à chaque écriture : l'écran de nettoyage peut ainsi rafraîchir la
/// liste des profils sans redémarrer l'application.
final ValueNotifier<int> cleanProfilesRevision = ValueNotifier<int>(0);

/// Un profil = un nom + une sélection explicite de catégories. Appliquer un
/// profil ne coche que ces identifiants et ne déclenche aucune suppression.
class CleanProfile {
  final String name;
  final List<String> ids;

  const CleanProfile({required this.name, required this.ids});

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'ids': List<String>.from(ids),
      };

  /// Analyse stricte : renvoie null dès qu'un champ est invalide. Les clés
  /// inconnues d'un profil sont ignorées sans invalider le profil.
  static CleanProfile? tryFromJson(dynamic raw, {Set<String>? validIds}) {
    if (raw is! Map) return null;
    final name = raw['name'];
    if (name is! String) return null;
    final normalized = _normalizeName(name);
    if (normalized == null) return null;

    final rawIds = raw['ids'];
    if (rawIds is! List) return null;
    final allowed = validIds ?? kStableCleanCategoryIds;
    final ids = <String>[];
    for (final item in rawIds) {
      if (item is! String) return null;
      final id = item.trim();
      if (!allowed.contains(id) || ids.contains(id)) return null;
      ids.add(id);
    }
    if (ids.isEmpty || ids.length > kStableCleanCategoryIds.length) return null;
    return CleanProfile(name: normalized, ids: List<String>.unmodifiable(ids));
  }

  static String? _normalizeName(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > kCleanProfilesMaxNameLength) {
      return null;
    }
    if (trimmed.contains('\n') || trimmed.contains('\r')) return null;
    return trimmed;
  }
}

/// Persistance des profils dans les SharedPreferences locales.
class CleanProfiles {
  CleanProfiles._();

  /// Analyse une valeur JSON brute. Renvoie null si la structure entière est
  /// invalide, ce qui sert aussi à la validation stricte des réglages importés.
  static List<CleanProfile>? parseProfiles(
    String raw, {
    Set<String>? validIds,
  }) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return null;
      final profiles = <CleanProfile>[];
      final names = <String>{};
      for (final item in decoded) {
        final profile = CleanProfile.tryFromJson(item, validIds: validIds);
        if (profile == null || names.contains(profile.name)) return null;
        names.add(profile.name);
        profiles.add(profile);
      }
      if (profiles.length > kCleanProfilesMaxCount) return null;
      return List<CleanProfile>.unmodifiable(profiles);
    } catch (e) {
      debugPrint('CleanProfiles.parseProfiles: $e');
      return null;
    }
  }

  static Future<List<CleanProfile>> loadProfiles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kCleanProfilesKey);
      if (raw == null || raw.isEmpty) return <CleanProfile>[];
      final parsed = parseProfiles(raw);
      if (parsed == null) return <CleanProfile>[];
      final sorted = List<CleanProfile>.from(parsed)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return List<CleanProfile>.unmodifiable(sorted);
    } catch (e) {
      debugPrint('CleanProfiles.loadProfiles: $e');
      return <CleanProfile>[];
    }
  }

  /// Enregistre (ou remplace) un profil. Renvoie false si le nom est vide ou
  /// si une catégorie n'existe pas. Aucun nettoyage n'est effectué ici.
  static Future<bool> saveProfile(
    String name,
    List<String> ids, {
    Set<String>? validIds,
  }) async {
    final normalized = CleanProfile._normalizeName(name);
    if (normalized == null) return false;

    final allowed = validIds ?? kStableCleanCategoryIds;
    final cleanIds = <String>[];
    for (final id in ids) {
      final trimmed = id.trim();
      if (!allowed.contains(trimmed) || cleanIds.contains(trimmed)) return false;
      cleanIds.add(trimmed);
    }
    if (cleanIds.isEmpty) return false;

    try {
      final prefs = await SharedPreferences.getInstance();
      final current = await loadProfiles();
      final next = <CleanProfile>[];
      var replaced = false;
      for (final profile in current) {
        if (profile.name == normalized) {
          next.add(CleanProfile(name: normalized, ids: cleanIds));
          replaced = true;
        } else {
          next.add(profile);
        }
      }
      if (!replaced) {
        if (next.length >= kCleanProfilesMaxCount) return false;
        next.add(CleanProfile(name: normalized, ids: cleanIds));
      }
      next.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      final ok = await prefs.setString(
        kCleanProfilesKey,
        jsonEncode(next.map((p) => p.toJson()).toList()),
      );
      if (ok) cleanProfilesRevision.value++;
      return ok;
    } catch (e) {
      debugPrint('CleanProfiles.saveProfile: $e');
      return false;
    }
  }

  /// Remplace tous les profils par une liste validée (synchronisation LAN).
  /// Aucun nettoyage n'est déclenché.
  static Future<bool> replaceAll(List<CleanProfile> profiles) async {
    if (profiles.length > kCleanProfilesMaxCount) return false;
    final names = <String>{};
    for (final profile in profiles) {
      final valid = CleanProfile.tryFromJson(profile.toJson());
      if (valid == null || names.contains(valid.name)) return false;
      names.add(valid.name);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setString(
        kCleanProfilesKey,
        jsonEncode(profiles.map((p) => p.toJson()).toList()),
      );
      if (ok) cleanProfilesRevision.value++;
      return ok;
    } catch (e) {
      debugPrint('CleanProfiles.replaceAll: $e');
      return false;
    }
  }

  /// Supprime uniquement le profil nommé. Aucun fichier n'est touché.
  static Future<bool> deleteProfile(String name) async {
    final normalized = CleanProfile._normalizeName(name);
    if (normalized == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = await loadProfiles();
      final next =
          current.where((p) => p.name != normalized).toList(growable: false);
      if (next.length == current.length) return false;
      final ok = await prefs.setString(
        kCleanProfilesKey,
        jsonEncode(next.map((p) => p.toJson()).toList()),
      );
      if (ok) cleanProfilesRevision.value++;
      return ok;
    } catch (e) {
      debugPrint('CleanProfiles.deleteProfile: $e');
      return false;
    }
  }
}

/// API publique simple, utilisable directement depuis l'écran de nettoyage.
Future<List<CleanProfile>> loadProfiles() => CleanProfiles.loadProfiles();

Future<bool> saveProfile(
  String name,
  List<String> ids, {
  Set<String>? validIds,
}) =>
    CleanProfiles.saveProfile(name, ids, validIds: validIds);

Future<bool> deleteProfile(String name) => CleanProfiles.deleteProfile(name);
