import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'clean_profiles.dart';
import 'config.dart';
import 'models.dart';
import 'theme.dart';
import 'ui_kit.dart';

/// Pont natif vers le plugin Android (RAM, CPU, réseau, stockage, batterie…).
class StatsService {
  static const MethodChannel _channel = MethodChannel(AppConfig.channel);

  static Future<DeviceStats> getStats() async {
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>('getStats');
      return DeviceStats.fromMap(map ?? <dynamic, dynamic>{});
    } catch (e) {
      debugPrint('getStats: $e');
      return const DeviceStats();
    }
  }

  static Future<List<ProcessInfo>> getProcesses() async {
    try {
      final list = await _channel.invokeListMethod<dynamic>('getProcesses') ?? [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map(ProcessInfo.fromMap)
          .toList();
    } catch (e) {
      debugPrint('getProcesses: $e');
      return <ProcessInfo>[];
    }
  }

  Future<int> cleanCaches() async {
    try {
      final value = await _channel.invokeMethod<int>('cleanCaches') ?? 0;
      return value;
    } catch (e) {
      debugPrint('cleanCaches: $e');
      return 0;
    }
  }

  static Future<bool> hasStorageAccess() async {
    try {
      return await _channel.invokeMethod<bool>('hasStorageAccess') ?? false;
    } catch (e) {
      debugPrint('hasStorageAccess: $e');
      return false;
    }
  }

  static Future<void> requestStorageAccess() async {
    try {
      await _channel.invokeMethod<void>('requestStorageAccess');
    } catch (e) {
      debugPrint('requestStorageAccess: $e');
    }
  }

  static Future<List<CleanCategory>> scanCleanables() async {
    try {
      final list = await _channel.invokeListMethod<dynamic>('scanCleanables') ?? [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map(CleanCategory.fromMap)
          .toList();
    } catch (e) {
      debugPrint('scanCleanables: $e');
      return <CleanCategory>[];
    }
  }

  static Future<CleanResult> cleanSelected(List<String> ids) async {
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>(
        'cleanSelected',
        {'ids': ids},
      );
      return CleanResult.fromMap(map ?? <dynamic, dynamic>{});
    } catch (e) {
      debugPrint('cleanSelected: $e');
      return const CleanResult(freedBytes: 0, deletedFiles: 0, entries: []);
    }
  }

  static Future<List<CleanLogEntry>> getCleanLog() async {
    try {
      final list = await _channel.invokeListMethod<dynamic>('getCleanLog') ?? [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map(CleanLogEntry.fromMap)
          .toList();
    } catch (e) {
      debugPrint('getCleanLog: $e');
      return <CleanLogEntry>[];
    }
  }

  /// Dossier Téléchargements public, visible dans le gestionnaire de fichiers.
  static Future<String> getDownloadsDirectory() async {
    try {
      return await _channel.invokeMethod<String>('getDownloadsDirectory') ??
          '/storage/emulated/0/Download';
    } catch (e) {
      debugPrint('getDownloadsDirectory: $e');
      return '/storage/emulated/0/Download';
    }
  }

  /// Notification avec deux actions directes : GitHub et Téléchargement.
  static Future<bool> showNotification(
    String title,
    String body, {
    String url = '',
    String downloadUrl = '',
    String assetName = '',
  }) async {
    try {
      return await _channel.invokeMethod<bool>('showNotification', {
            'title': title,
            'body': body,
            'url': url,
            'downloadUrl': downloadUrl,
            'assetName': assetName,
          }) ??
          false;
    } catch (e) {
      debugPrint('showNotification: $e');
      return false;
    }
  }

  static Future<Map<String, dynamic>> getAppInfo() async {
    try {
      final map = await _channel.invokeMapMethod<String, dynamic>('getAppInfo');
      return map ?? <String, dynamic>{};
    } catch (e) {
      debugPrint('getAppInfo: $e');
      return <String, dynamic>{};
    }
  }

  static Future<bool> installApk(String path) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('installApk', {'path': path});
      return ok ?? false;
    } catch (e) {
      debugPrint('installApk: $e');
      return false;
    }
  }

  /// Ouvre une URL dans le navigateur via un Intent Android.
  static Future<bool> openUrl(String url) async {
    if (defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('openUrl', {'url': url});
      return ok ?? false;
    } catch (e) {
      debugPrint('openUrl: $e');
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> scanDuplicates() async {
    try {
      final list = await _channel.invokeListMethod<dynamic>('scanDuplicates') ?? [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => m.map((k, v) => MapEntry<String, dynamic>(k.toString(), v)))
          .toList();
    } catch (e) {
      debugPrint('scanDuplicates: $e');
      return <Map<String, dynamic>>[];
    }
  }

  static Future<List<Map<String, dynamic>>> scanLargeFiles() async {
    try {
      final list = await _channel.invokeListMethod<dynamic>('scanLargeFiles') ?? [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => m.map((k, v) => MapEntry<String, dynamic>(k.toString(), v)))
          .toList();
    } catch (e) {
      debugPrint('scanLargeFiles: $e');
      return <Map<String, dynamic>>[];
    }
  }

  static Future<Map<String, dynamic>> deletePaths(List<String> paths) async {
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>(
        'deletePaths', {'paths': paths},
      );
      return map?.map((k, v) => MapEntry<String, dynamic>(k.toString(), v)) ??
          <String, dynamic>{'freed': 0, 'count': 0};
    } catch (e) {
      debugPrint('deletePaths: $e');
      return <String, dynamic>{'freed': 0, 'count': 0};
    }
  }

  static Future<List<String>> getWhitelist() async {
    try {
      final list = await _channel.invokeListMethod<dynamic>('getWhitelist') ?? [];
      return list.map((e) => e.toString()).toList();
    } catch (e) {
      debugPrint('getWhitelist: $e');
      return <String>[];
    }
  }

  static Future<bool> setWhitelist(List<String> paths) async {
    try {
      return await _channel.invokeMethod<bool>(
            'setWhitelist', {'paths': paths},
          ) ?? false;
    } catch (e) {
      debugPrint('setWhitelist: $e');
      return false;
    }
  }

  static Future<bool> quarantineFile(String path) async {
    try {
      return await _channel.invokeMethod<bool>(
            'quarantineFile', {'path': path},
          ) ?? false;
    } catch (e) {
      debugPrint('quarantineFile: $e');
      return false;
    }
  }

  static Future<bool> restoreQuarantine(String name) async {
    try {
      return await _channel.invokeMethod<bool>(
            'restoreQuarantine', {'name': name},
          ) ?? false;
    } catch (e) {
      debugPrint('restoreQuarantine: $e');
      return false;
    }
  }

  static Future<List<String>> getQuarantine() async {
    try {
      final list = await _channel.invokeListMethod<String>('getQuarantine') ?? [];
      return list;
    } catch (e) {
      debugPrint('getQuarantine: $e');
      return <String>[];
    }
  }

  static Future<String> exportLog(String format) async {
    try {
      return await _channel.invokeMethod<String>(
            'exportLog', {'format': format},
          ) ?? '';
    } catch (e) {
      debugPrint('exportLog: $e');
      return '';
    }
  }

  /// Exporte le journal via le plugin natif puis écrit le fichier dans
  /// Téléchargements/The Golden Clean, comme pour les mises à jour.
  /// Retourne le chemin du fichier, ou null si le journal est vide.
  static Future<String?> exportLogToFile(String format) async {
    final content = await exportLog(format);
    final normalized = format.toLowerCase();
    final lines = content.split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return null;
    // Le CSV natif contient toujours son en-tête, même sans aucune ligne.
    if (normalized == 'csv' &&
        lines.length == 1 &&
        lines.first.startsWith('horodatage;')) {
      return null;
    }
    try {
      final base = await getDownloadsDirectory();
      final dir = Directory('$base${Platform.pathSeparator}The Golden Clean');
      if (!await dir.exists()) await dir.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final file = File(
        '${dir.path}${Platform.pathSeparator}journal_$stamp.$normalized',
      );
      await file.writeAsString(content);
      return file.path;
    } catch (e) {
      debugPrint('exportLogToFile: $e');
      return null;
    }
  }

  static Future<List<String>> getVersionHistory() async {
    try {
      final list =
          await _channel.invokeListMethod<String>('getVersionHistory') ?? [];
      return list;
    } catch (e) {
      debugPrint('getVersionHistory: $e');
      return <String>[];
    }
  }
}

/// Vérification des releases GitHub. L'application reste locale : seul ce
/// service contacte api.github.com, uniquement pour lire la dernière version.
class UpdateService {
  static Future<ReleaseInfo?> checkLatest({required bool android}) async {
    if (AppConfig.githubRepo.startsWith('TON_PSEUDO')) return null;
    final uri = Uri.parse(
      'https://api.github.com/repos/${AppConfig.githubRepo}/releases/latest',
    );
    try {
      final response = await http.get(
        uri,
        headers: const {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'TheGoldenClean-Updater',
        },
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      // Sécurité : on ne propose que des releases stables et publiques.
      if (data['draft'] == true || data['prerelease'] == true) return null;
      final tag = (data['tag_name'] as String?) ?? '';
      final latest = AppVersion.parse(tag);
      final current = AppVersion.parse(AppConfig.version);
      if (!latest.isNewerThan(current)) return null;

      final suffix = android ? AppConfig.apkAssetSuffix : AppConfig.exeAssetSuffix;
      final assets = (data['assets'] as List?) ?? [];
      Map<String, dynamic>? chosen;
      for (final raw in assets) {
        if (raw is! Map<String, dynamic>) continue;
        final name = (raw['name'] as String?)?.toLowerCase() ?? '';
        if (name.endsWith(suffix)) {
          chosen = raw;
          break;
        }
      }
      if (chosen == null) return null;

      final rawName = (chosen['name'] as String?) ?? 'update$suffix';
      // On garde uniquement le nom de fichier : jamais un chemin fourni par le réseau.
      final assetName = rawName.split(RegExp(r'[\\/]')).last;
      if (assetName.isEmpty) return null;
      final downloadUrl = (chosen['browser_download_url'] as String?) ?? '';
      if (!downloadUrl.startsWith('https://')) return null;

      final digest = (chosen['digest'] as String?) ?? '';
      final sha = digest.startsWith('sha256:') ? digest.substring(7) : '';
      return ReleaseInfo(
        version: tag.replaceFirst(RegExp(r'^v'), ''),
        notes: (data['body'] as String?) ?? 'Nouvelle version disponible.',
        assetName: assetName,
        downloadUrl: downloadUrl,
        sha256: sha,
        size: (chosen['size'] as num?)?.toInt() ?? 0,
        htmlUrl: (data['html_url'] as String?) ?? uri.toString(),
      );
    } catch (e) {
      debugPrint('checkLatest: $e');
      return null;
    }
  }

  static Future<bool> _isValid(File file, ReleaseInfo release) async {
    if (!await file.exists()) return false;
    final length = await file.length();
    if (length == 0) return false;
    if (release.size > 0 && length != release.size) return false;
    if (release.sha256.isNotEmpty) {
      final actual = sha256.convert(await file.readAsBytes()).toString();
      if (actual.toLowerCase() != release.sha256.toLowerCase()) return false;
    }
    return true;
  }

  static Future<String> download(
    ReleaseInfo release, {
    void Function(double progress)? onProgress,
  }) async {
    // On écrit dans le dossier Téléchargements public pour que le fichier
    // apparaisse directement dans le gestionnaire de fichiers Android.
    final downloads = await StatsService.getDownloadsDirectory();
    final folder = Directory('$downloads${Platform.pathSeparator}The Golden Clean');
    if (!await folder.exists()) await folder.create(recursive: true);
    final file = File('${folder.path}${Platform.pathSeparator}${release.assetName}');

    // Déjà téléchargé et vérifié ? On ne retélécharge pas (utile après une
    // erreur d'installation ou un redémarrage).
    if (await _isValid(file, release)) {
      onProgress?.call(1.0);
      return file.path;
    }

    if (!release.downloadUrl.startsWith('https://')) {
      throw const FormatException('URL de mise à jour invalide.');
    }
    final part = File('${file.path}.part');
    if (await part.exists()) await part.delete();

    final request = http.Request('GET', Uri.parse(release.downloadUrl));
    final response = await http.Client().send(request).timeout(const Duration(minutes: 5));
    if (response.statusCode != 200) {
      throw HttpException('Téléchargement impossible (${response.statusCode})');
    }
    final total = response.contentLength ?? release.size;
    var received = 0;
    final sink = part.openWrite();
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call((received / total).clamp(0.0, 1.0));
      }
    } finally {
      await sink.close();
    }
    onProgress?.call(1.0);

    if (release.size > 0 && await part.length() != release.size) {
      await part.delete();
      throw const FormatException('Taille de téléchargement incorrecte : mise à jour refusée.');
    }
    if (release.sha256.isNotEmpty) {
      final actual = sha256.convert(await part.readAsBytes()).toString();
      if (actual.toLowerCase() != release.sha256.toLowerCase()) {
        await part.delete();
        throw const FormatException('Signature SHA-256 invalide : mise à jour refusée.');
      }
    }
    if (await file.exists()) await file.delete();
    await part.rename(file.path);
    return file.path;
  }
}

/// Résultat d'une validation d'import, avant toute écriture. [toApply] ne
/// contient que des clés connues et validées ; [ignored] liste les clés
/// inconnues, laissées intactes.
class SettingsImportPlan {
  final bool ok;
  final String message;
  final Map<String, Object> toApply;
  final List<String> ignored;

  const SettingsImportPlan._({
    required this.ok,
    required this.message,
    required this.toApply,
    required this.ignored,
  });

  factory SettingsImportPlan.invalid(String message) => SettingsImportPlan._(
        ok: false,
        message: message,
        toApply: const <String, Object>{},
        ignored: const <String>[],
      );

  String get summary => toApply.keys.map(SettingsService.labelFor).join(', ');
}

/// Import/export des préférences locales. Le journal, l'historique de
/// nettoyage, les caches et les secrets sont volontairement exclus.
class SettingsService {
  SettingsService._();

  /// Canal séparé du canal natif des stats : le plugin existant n'est pas
  /// modifié et ne peut pas être écrasé par un second gestionnaire.
  static const MethodChannel _settingsChannel =
      MethodChannel('com.youssef.tuto14/settings');

  static const String prefThemeMode = 'theme_mode';
  static const String prefLegacyDark = 'dark_mode_enabled';
  static const String prefHaptic = 'haptic_enabled';
  static const String prefLowInk = LowInkSettings.prefKey;
  static const String prefProfiles = kCleanProfilesKey;
  static const String prefCustomAccent = CustomThemeSettings.prefAccent;
  static const String prefCustomBg = CustomThemeSettings.prefBg;
  static const String prefCustomText = CustomThemeSettings.prefText;
  static const String prefTextScale = TextScaleSettings.prefKey;
  static const String prefKiosk = KioskSettings.prefKey;

  /// Seules ces clés sont exportées : uniquement des réglages d'interface.
  /// Les jetons réseau, l'historique et le journal ne sont jamais inclus.
  static const List<String> exportableKeys = <String>[
    prefThemeMode,
    prefLegacyDark,
    prefHaptic,
    prefLowInk,
    prefProfiles,
    prefCustomAccent,
    prefCustomBg,
    prefCustomText,
    prefTextScale,
    prefKiosk,
  ];

  static const Map<String, String> _labels = <String, String>{
    prefThemeMode: 'Thème',
    prefLegacyDark: 'Ancien réglage sombre',
    prefHaptic: 'Retour haptique',
    prefLowInk: 'Mode faible encre',
    prefProfiles: 'Profils de nettoyage',
    prefCustomAccent: 'Accent personnalisé',
    prefCustomBg: 'Fond personnalisé',
    prefCustomText: 'Texte personnalisé',
    prefTextScale: 'Taille du texte',
    prefKiosk: 'Mode kiosque',
  };

  static String labelFor(String key) => _labels[key] ?? key;

  /// Écrit `Téléchargements/The Golden Clean/reglages_<timestamp>.json`.
  /// Renvoie null s'il n'y a aucun réglage à exporter ou en cas d'erreur.
  static Future<String?> exportSettingsToFile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final Map<String, dynamic> payload = <String, dynamic>{};
      for (final key in exportableKeys) {
        if (!prefs.containsKey(key)) continue;
        final value = prefs.get(key);
        if (value is String || value is bool || value is int || value is double) {
          payload[key] = value;
        }
      }
      if (payload.isEmpty) return null;

      final base = await StatsService.getDownloadsDirectory();
      final dir = Directory('$base${Platform.pathSeparator}The Golden Clean');
      if (!await dir.exists()) await dir.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final file = File(
        '${dir.path}${Platform.pathSeparator}reglages_$stamp.json',
      );
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(payload),
      );
      return file.path;
    } catch (e) {
      debugPrint('exportSettingsToFile: $e');
      return null;
    }
  }

  /// Ouvre le sélecteur Android (ACTION_OPEN_DOCUMENT) via MainActivity.
  /// Renvoie le contenu JSON choisi, ou null si l'utilisateur annule.
  static Future<String?> pickSettingsJson() async {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await _settingsChannel.invokeMethod<String>('pickSettingsJson');
    } on PlatformException catch (e) {
      throw FormatException(
        e.message ?? 'Impossible de lire le fichier choisi.',
      );
    } catch (e) {
      debugPrint('pickSettingsJson: $e');
      return null;
    }
  }

  /// Validation stricte, sans écriture. Les valeurs inconnues sont ignorées
  /// (et donc pas écrasées), les valeurs connues doivent avoir le bon type.
  static SettingsImportPlan parseSettingsJson(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        return SettingsImportPlan.invalid(
          'Format invalide : la racine du fichier doit être un objet JSON.',
        );
      }
      final map = decoded.map(
        (k, v) => MapEntry<String, dynamic>(k.toString(), v),
      );
      final toApply = <String, Object>{};
      final ignored = <String>[];
      final invalid = <String>[];

      for (final entry in map.entries) {
        final key = entry.key;
        final value = entry.value;
        if (!exportableKeys.contains(key)) {
          ignored.add(key);
          continue;
        }
        switch (key) {
          case prefThemeMode:
            if (value is int &&
                (value == ThemeSettings.modeLight ||
                    value == ThemeSettings.modeDarkGold ||
                    value == ThemeSettings.modeNightBlue ||
                    value == ThemeSettings.modeCustom)) {
              toApply[key] = value;
            } else {
              invalid.add(key);
            }
            break;
          case prefLegacyDark:
          case prefHaptic:
          case prefLowInk:
          case prefKiosk:
            if (value is bool) {
              toApply[key] = value;
            } else {
              invalid.add(key);
            }
            break;
          case prefTextScale:
            if (value is num && TextScaleSettings.options.contains(value.toDouble())) {
              toApply[key] = value.toDouble();
            } else {
              invalid.add(key);
            }
            break;
          case prefCustomAccent:
          case prefCustomBg:
          case prefCustomText:
            if (value is String && normalizeHexColor(value) != null) {
              toApply[key] = normalizeHexColor(value)!;
            } else {
              invalid.add(key);
            }
            break;
          case prefProfiles:
            if (value is String && CleanProfiles.parseProfiles(value) != null) {
              toApply[key] = value;
            } else {
              invalid.add(key);
            }
            break;
        }
      }

      if (invalid.isNotEmpty) {
        final names = invalid.map(labelFor).join(', ');
        return SettingsImportPlan.invalid(
          'Valeur invalide pour : $names. Aucun réglage n’a été modifié.',
        );
      }
      if (toApply.isEmpty) {
        return SettingsImportPlan.invalid(
          'Aucun réglage reconnu dans ce fichier. Aucun réglage n’a été modifié.',
        );
      }
      return SettingsImportPlan._(
        ok: true,
        message: '${toApply.length} réglage(s) prêt(s) à être restauré(s).',
        toApply: Map<String, Object>.unmodifiable(toApply),
        ignored: List<String>.unmodifiable(ignored),
      );
    } catch (e) {
      debugPrint('parseSettingsJson: $e');
      return SettingsImportPlan.invalid('Fichier JSON illisible : $e');
    }
  }

  /// Écrit effectivement un plan validé, puis rafraîchit les notifiers pour
  /// que l'interface reflète immédiatement l'import. Les clés absentes du
  /// fichier (connues ou non) restent intactes.
  static Future<String> applySettings(SettingsImportPlan plan) async {
    if (!plan.ok) return plan.message;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in plan.toApply.entries) {
        final value = entry.value;
        if (value is bool) {
          await prefs.setBool(entry.key, value);
        } else if (value is int) {
          await prefs.setInt(entry.key, value);
        } else if (value is double) {
          await prefs.setDouble(entry.key, value);
        } else if (value is String) {
          await prefs.setString(entry.key, value);
        }
      }

      final theme = plan.toApply[prefThemeMode];
      if (theme is int) ThemeSettings.mode.value = theme;
      final haptic = plan.toApply[prefHaptic];
      if (haptic is bool) HapticSettings.enabled.value = haptic;
      final lowInk = plan.toApply[prefLowInk];
      if (lowInk is bool) LowInkSettings.enabled.value = lowInk;
      final kiosk = plan.toApply[prefKiosk];
      if (kiosk is bool) KioskSettings.enabled.value = kiosk;
      final scale = plan.toApply[prefTextScale];
      if (scale is double) TextScaleSettings.scale.value = scale;
      if (plan.toApply.containsKey(prefCustomAccent) ||
          plan.toApply.containsKey(prefCustomBg) ||
          plan.toApply.containsKey(prefCustomText)) {
        final current = CustomThemeSettings.colors.value;
        CustomThemeSettings.colors.value = CustomThemeColors(
          accentHex: (plan.toApply[prefCustomAccent] as String?) ??
              current.accentHex,
          bgHex:
              (plan.toApply[prefCustomBg] as String?) ?? current.bgHex,
          textHex:
              (plan.toApply[prefCustomText] as String?) ?? current.textHex,
        );
      }
      if (plan.toApply.containsKey(prefProfiles)) {
        cleanProfilesRevision.value++;
      }

      final ignored = plan.ignored.isEmpty
          ? ''
          : ' ${plan.ignored.length} clé(s) inconnue(s) ignorée(s) ; '
              'les réglages existants n’ont pas été effacés.';
      return '${plan.toApply.length} réglage(s) restauré(s) : '
          '${plan.summary}.$ignored Les autres préférences ont été conservées.';
    } catch (e) {
      debugPrint('applySettings: $e');
      return 'Import impossible : $e';
    }
  }
}

/// Constantes du pont LAN local (canal dédié, jamais partagé avec les stats).
const String kLanSyncChannel = 'com.youssef.tuto14/lansync';
const int kLanDefaultPort = 8420;
const int kLanMaxPayloadBytes = 2 * 1024 * 1024;
const String kLanPrefPort = 'lansync_port';
const String kLanPrefToken = 'lansync_token';

/// Pont natif LAN exposé ici comme les autres services : chaque appel est
/// protégé par try/catch + debugPrint. Le plugin Kotlin n'accepte que des
/// adresses IPv4 privées, un jeton et 2 Mo maximum ; aucun accès Internet.
class LanSyncService {
  LanSyncService._();

  static const MethodChannel _channel = MethodChannel(kLanSyncChannel);

  /// Accepte uniquement les adresses privées (et la boucle locale pour publier
  /// depuis cet appareil) : aucune adresse publique n'est contactable.
  static bool isLanAddress(String host) {
    final value = host.trim();
    if (value.isEmpty || value.length > 45) return false;
    if (value == 'localhost' || value == '127.0.0.1') return true;
    final parts = value.split('.');
    if (parts.length != 4) return false;
    final octets = <int>[];
    for (final part in parts) {
      final octet = int.tryParse(part);
      if (octet == null || octet < 0 || octet > 255) return false;
      octets.add(octet);
    }
    if (octets[0] == 10) return true;
    if (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) return true;
    if (octets[0] == 192 && octets[1] == 168) return true;
    if (octets[0] == 169 && octets[1] == 254) return true;
    return false;
  }

  static bool isValidPort(int port) => port >= 1024 && port <= 65535;

  static bool isValidToken(String token) =>
      token.trim().length >= 8 && token.trim().length <= 128;

  /// Jeton local généré une seule fois. Il n'est jamais exporté ni synchronisé.
  static Future<String> ensureToken() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getString(kLanPrefToken);
      if (existing != null && isValidToken(existing)) return existing;
      final random = Random.secure();
      final bytes = List<int>.generate(16, (_) => random.nextInt(256));
      final token = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      await prefs.setString(kLanPrefToken, token);
      return token;
    } catch (e) {
      debugPrint('LanSyncService.ensureToken: $e');
      return '';
    }
  }

  static Future<int> loadPort() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getInt(kLanPrefPort) ?? kLanDefaultPort;
      return isValidPort(stored) ? stored : kLanDefaultPort;
    } catch (e) {
      debugPrint('LanSyncService.loadPort: $e');
      return kLanDefaultPort;
    }
  }

  static Future<void> savePort(int port) async {
    if (!isValidPort(port)) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(kLanPrefPort, port);
    } catch (e) {
      debugPrint('LanSyncService.savePort: $e');
    }
  }

  /// Données servies par cet appareil aux pairs du réseau local.
  static Future<bool> setLocalPayload(String payloadJson) async {
    if (utf8.encode(payloadJson).length > kLanMaxPayloadBytes) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'setLocalPayload', {'payloadJson': payloadJson},
          ) ??
          false;
    } catch (e) {
      debugPrint('setLocalPayload: $e');
      return false;
    }
  }

  static Future<bool> startServer({
    required int port,
    required String token,
  }) async {
    if (!isValidPort(port) || !isValidToken(token)) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'startServer', {'port': port, 'token': token},
          ) ??
          false;
    } catch (e) {
      debugPrint('startServer: $e');
      return false;
    }
  }

  static Future<bool> stopServer() async {
    try {
      return await _channel.invokeMethod<bool>('stopServer') ?? false;
    } catch (e) {
      debugPrint('stopServer: $e');
      return false;
    }
  }

  static Future<String> getLocalIp() async {
    try {
      return await _channel.invokeMethod<String>('getLocalIp') ?? '';
    } catch (e) {
      debugPrint('getLocalIp: $e');
      return '';
    }
  }

  static Future<String?> pull({
    required String ip,
    required int port,
    required String token,
  }) async {
    if (!isLanAddress(ip) || !isValidPort(port) || !isValidToken(token)) {
      return null;
    }
    try {
      return await _channel.invokeMethod<String>('pull', <String, Object>{
        'ip': ip,
        'port': port,
        'token': token,
      });
    } catch (e) {
      debugPrint('pull: $e');
      return null;
    }
  }

  static Future<bool> push({
    required String ip,
    required int port,
    required String token,
    required String payloadJson,
  }) async {
    if (!isLanAddress(ip) ||
        !isValidPort(port) ||
        !isValidToken(token) ||
        utf8.encode(payloadJson).length > kLanMaxPayloadBytes) {
      return false;
    }
    try {
      return await _channel.invokeMethod<bool>('push', <String, Object>{
            'ip': ip,
            'port': port,
            'token': token,
            'payloadJson': payloadJson,
          }) ??
          false;
    } catch (e) {
      debugPrint('push: $e');
      return false;
    }
  }
}
