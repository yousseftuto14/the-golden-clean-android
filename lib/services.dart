import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'clean_profiles.dart';
import 'compact_mode.dart';
import 'config.dart';
import 'custom_labels.dart';
import 'download_records.dart';
import 'i18n.dart';
import 'models.dart';
import 'offline_mode.dart';
import 'settings_history.dart';
import 'theme.dart';
import 'ui_kit.dart';

/// Résultat d'une analyse d'outils. Les erreurs sont explicites : aucune
/// liste vide n'est renvoyée pour masquer un échec natif.
@immutable
class ToolScanResult {
  final List<Map<String, dynamic>> items;
  final int scanned;
  final int skipped;
  final bool truncated;
  final bool hasAccess;
  final bool cancelled;
  final String? error;

  const ToolScanResult({
    required this.items,
    required this.scanned,
    required this.skipped,
    required this.truncated,
    required this.hasAccess,
    required this.error,
    this.cancelled = false,
  });

  factory ToolScanResult.failure(String message) => ToolScanResult(
    items: const <Map<String, dynamic>>[],
    scanned: 0,
    skipped: 0,
    truncated: false,
    hasAccess: false,
    error: message,
  );

  bool get ok => error == null;
}

/// Résultat d'une action (suppression, quarantaine, restauration, réglage).
@immutable
class ToolActionResult {
  final bool ok;
  final int count;
  final int skipped;
  final int freedBytes;
  final String? error;

  const ToolActionResult({
    required this.ok,
    required this.count,
    required this.skipped,
    required this.freedBytes,
    required this.error,
  });

  factory ToolActionResult.failure(String message) => ToolActionResult(
    ok: false,
    count: 0,
    skipped: 0,
    freedBytes: 0,
    error: message,
  );

  factory ToolActionResult.success({
    int count = 0,
    int skipped = 0,
    int freedBytes = 0,
  }) => ToolActionResult(
    ok: true,
    count: count,
    skipped: skipped,
    freedBytes: freedBytes,
    error: null,
  );
}

/// Événement de progression réelle émis par le plugin pendant une analyse.
@immutable
class ToolProgress {
  final String phase;
  final int done;

  const ToolProgress({required this.phase, required this.done});
}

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

  /// Liste réelle des observations Android (processus propre + applications
  /// récentes si PACKAGE_USAGE_STATS est accordé). En cas d'erreur native, on
  /// renvoie une liste vide ET un état séparé : l'UI affiche alors un message
  /// explicite, jamais une liste inventée.
  static Future<List<ProcessInfo>> getProcesses() async {
    try {
      final list =
          await _channel.invokeListMethod<dynamic>('getProcesses') ?? [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map(ProcessInfo.fromMap)
          .toList();
    } catch (e) {
      debugPrint('getProcesses: $e');
      return <ProcessInfo>[];
    }
  }

  /// État réel de PACKAGE_USAGE_STATS, lu via AppOpsManager côté Android.
  static Future<bool> hasUsageStatsAccess() async {
    try {
      final map = stringMap(
        await _channel.invokeMapMethod<dynamic, dynamic>('getUsageStatsState'),
      );
      return map['granted'] == true;
    } catch (e) {
      debugPrint('hasUsageStatsAccess: $e');
      return false;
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
      final list =
          await _channel.invokeListMethod<dynamic>('scanCleanables') ?? [];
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
      final list =
          await _channel.invokeListMethod<dynamic>('getCleanLog') ?? [];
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
      final ok = await _channel.invokeMethod<bool>('installApk', {
        'path': path,
      });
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

  /// Progression réelle des analyses (nombre de fichiers examinés).
  static const EventChannel _progressChannel = EventChannel(
    'com.youssef.tuto14/tools-progress',
  );

  static Stream<ToolProgress> get toolProgress =>
      _progressChannel.receiveBroadcastStream().map((raw) {
        final map = raw is Map
            ? raw.map((k, v) => MapEntry<String, dynamic>(k.toString(), v))
            : <String, dynamic>{};
        return ToolProgress(
          phase: (map['phase'] as String?) ?? '',
          done: (map['done'] as num?)?.toInt() ?? 0,
        );
      });

  static Map<String, dynamic> stringMap(dynamic raw) => raw is Map
      ? raw.map((k, v) => MapEntry<String, dynamic>(k.toString(), v))
      : <String, dynamic>{};

  static String? _errorText(dynamic raw) {
    final value = raw is String ? raw.trim() : '';
    return value.isEmpty ? null : value;
  }

  /// Analyze une réponse native sans jamais faire confiance à son type.
  /// Une map absente, une liste d'objets inattendus ou un compteur invalide
  /// produisent un résultat lisible : aucune exception ne remonte à l'UI.
  static ToolScanResult parseScanResult(dynamic raw) {
    if (raw is! Map) {
      return ToolScanResult.failure(
        'Réponse native invalide pendant l’analyse.',
      );
    }
    final map = stringMap(raw);
    final rawItems = map['items'];
    final items = <Map<String, dynamic>>[];
    if (rawItems is List) {
      for (final entry in rawItems) {
        final item = stringMap(entry);
        if (item.isNotEmpty) items.add(item);
      }
    }
    final error = _errorText(map['error']);
    if (error != null) {
      return ToolScanResult.failure(error);
    }
    return ToolScanResult(
      items: items,
      scanned: (map['scanned'] is num ? map['scanned'] as num : 0).toInt(),
      skipped: (map['skipped'] is num ? map['skipped'] as num : 0).toInt(),
      truncated: map['truncated'] == true,
      hasAccess: map['hasAccess'] == true,
      cancelled: map['cancelled'] == true,
      error: null,
    );
  }

  static Future<ToolScanResult> scanDuplicates() async {
    try {
      return parseScanResult(
        await _channel.invokeMapMethod<dynamic, dynamic>('scanDuplicates'),
      );
    } on PlatformException catch (e) {
      return ToolScanResult.failure(
        e.message ?? 'Analyse des doublons impossible.',
      );
    } catch (e) {
      debugPrint('scanDuplicates: $e');
      return ToolScanResult.failure('Analyse des doublons impossible : $e');
    }
  }

  /// Doublons flous (noms proches, Levenshtein côté natif). Le mode hash
  /// reste disponible via scanDuplicates().
  static Future<ToolScanResult> scanFuzzyDuplicates() async {
    try {
      return parseScanResult(
        await _channel.invokeMapMethod<dynamic, dynamic>('scanFuzzyDuplicates'),
      );
    } on PlatformException catch (e) {
      return ToolScanResult.failure(
        e.message ?? 'Analyse des doublons flous impossible.',
      );
    } catch (e) {
      debugPrint('scanFuzzyDuplicates: $e');
      return ToolScanResult.failure(
        'Analyse des doublons flous impossible : $e',
      );
    }
  }

  static Future<bool> cancelFuzzyScan() async {
    try {
      return await _channel.invokeMethod<bool>('cancelFuzzyScan') ?? false;
    } catch (e) {
      debugPrint('cancelFuzzyScan: $e');
      return false;
    }
  }

  /// Notification locale du minuteur : canal distinct de celui des mises à jour.
  static Future<bool> showSessionNotification(String title, String body) async {
    try {
      return await _channel.invokeMethod<bool>('showSessionNotification', {
            'title': title,
            'body': body,
          }) ??
          false;
    } catch (e) {
      debugPrint('showSessionNotification: $e');
      return false;
    }
  }

  /// Écrit un événement dans le Journal, sans rien supprimer.
  static Future<bool> logEvent(String action, String detail) async {
    try {
      return await _channel.invokeMethod<bool>('logEvent', {
            'action': action,
            'detail': detail,
          }) ??
          false;
    } catch (e) {
      debugPrint('logEvent: $e');
      return false;
    }
  }

  static Future<ToolScanResult> scanLargeFiles() async {
    try {
      return parseScanResult(
        await _channel.invokeMapMethod<dynamic, dynamic>('scanLargeFiles'),
      );
    } on PlatformException catch (e) {
      return ToolScanResult.failure(
        e.message ?? 'Analyse des gros fichiers impossible.',
      );
    } catch (e) {
      debugPrint('scanLargeFiles: $e');
      return ToolScanResult.failure(
        'Analyse des gros fichiers impossible : $e',
      );
    }
  }

  static Future<ToolActionResult> deletePaths(List<String> paths) async {
    try {
      final map = stringMap(
        await _channel.invokeMapMethod<dynamic, dynamic>('deletePaths', {
          'paths': paths,
        }),
      );
      final error = _errorText(map['error']);
      if (error != null) return ToolActionResult.failure(error);
      return ToolActionResult.success(
        count: (map['count'] as num?)?.toInt() ?? 0,
        skipped: (map['skipped'] as num?)?.toInt() ?? 0,
        freedBytes: (map['freed'] as num?)?.toInt() ?? 0,
      );
    } on PlatformException catch (e) {
      return ToolActionResult.failure(e.message ?? 'Suppression impossible.');
    } catch (e) {
      debugPrint('deletePaths: $e');
      return ToolActionResult.failure('Suppression impossible : $e');
    }
  }

  static Future<List<String>> getWhitelist() async {
    try {
      final list =
          await _channel.invokeListMethod<dynamic>('getWhitelist') ?? [];
      return list.map((e) => e.toString()).toList();
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Lecture de la whitelist impossible.');
    }
  }

  static Future<bool> setWhitelist(List<String> paths) async {
    try {
      return await _channel.invokeMethod<bool>('setWhitelist', {
            'paths': paths,
          }) ??
          false;
    } on PlatformException catch (e) {
      throw FormatException(
        e.message ?? 'Écriture de la whitelist impossible.',
      );
    }
  }

  static Future<ToolActionResult> quarantineFile(String path) async {
    try {
      final map = stringMap(
        await _channel.invokeMapMethod<dynamic, dynamic>('quarantineFile', {
          'path': path,
        }),
      );
      final error = _errorText(map['error']);
      if (error != null) return ToolActionResult.failure(error);
      return map['ok'] == true
          ? ToolActionResult.success(count: 1)
          : ToolActionResult.failure('Mise en quarantaine refusée.');
    } on PlatformException catch (e) {
      return ToolActionResult.failure(e.message ?? 'Quarantaine impossible.');
    } catch (e) {
      debugPrint('quarantineFile: $e');
      return ToolActionResult.failure('Quarantaine impossible : $e');
    }
  }

  static Future<ToolActionResult> restoreQuarantine(String name) async {
    try {
      final map = stringMap(
        await _channel.invokeMapMethod<dynamic, dynamic>('restoreQuarantine', {
          'name': name,
        }),
      );
      final error = _errorText(map['error']);
      if (error != null) return ToolActionResult.failure(error);
      return map['ok'] == true
          ? ToolActionResult.success(count: 1)
          : ToolActionResult.failure('Restauration refusée.');
    } on PlatformException catch (e) {
      return ToolActionResult.failure(e.message ?? 'Restauration impossible.');
    } catch (e) {
      debugPrint('restoreQuarantine: $e');
      return ToolActionResult.failure('Restauration impossible : $e');
    }
  }

  static Future<List<String>> getQuarantine() async {
    try {
      final list =
          await _channel.invokeListMethod<String>('getQuarantine') ?? [];
      return list;
    } on PlatformException catch (e) {
      throw FormatException(
        e.message ?? 'Lecture de la quarantaine impossible.',
      );
    }
  }

  /// Contenu réel de la corbeille applicative (quarantaine locale).
  static Future<List<TrashItem>> getTrashItems() async {
    try {
      final list =
          await _channel
              .invokeListMethod<dynamic>('listTrash')
              .timeout(const Duration(seconds: 20)) ??
          [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map(TrashItem.fromMap)
          .toList(growable: false);
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Lecture de la corbeille impossible.');
    } catch (e) {
      debugPrint('getTrashItems: $e');
      throw FormatException('Lecture de la corbeille impossible : $e');
    }
  }

  /// Vide UNIQUEMENT les fichiers de filesDir/quarantine, jamais un document SAF.
  static Future<TrashEmptyResult> emptyTrash() async {
    try {
      final map = stringMap(
        await _channel
            .invokeMapMethod<dynamic, dynamic>('emptyTrash')
            .timeout(const Duration(seconds: 20)),
      );
      return TrashEmptyResult.fromMap(map);
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Vidage de la corbeille impossible.');
    } catch (e) {
      debugPrint('emptyTrash: $e');
      throw FormatException('Vidage de la corbeille impossible : $e');
    }
  }

  /// Renvoie le contenu brut, ou lève une [FormatException] lisible :
  /// plus jamais de chaîne vide silencieuse en cas d'erreur native.
  static Future<String> exportLog(String format) async {
    try {
      return await _channel.invokeMethod<String>('exportLog', {
            'format': format,
          }) ??
          '';
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Export du journal impossible.');
    } catch (e) {
      debugPrint('exportLog: $e');
      throw FormatException('Export du journal impossible : $e');
    }
  }

  /// Exporte le journal via le plugin natif puis écrit le fichier dans
  /// Téléchargements/The Golden Clean, comme pour les mises à jour.
  /// Retourne le chemin du fichier, ou null si le journal est vide.
  static Future<String?> exportLogToFile(String format) async {
    final content = await exportLog(format);
    final normalized = format.toLowerCase();
    final lines = content
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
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
      throw FormatException('Écriture de l’export impossible : $e');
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
  /// [client] est optionnel : il permet de tester le flux sans réseau réel.
  /// [explicit] doit être vrai uniquement quand l'utilisateur a demandé
  /// lui-même la vérification et a vu l'avertissement du mode hors ligne.
  static Future<ReleaseInfo?> checkLatest({
    required bool android,
    http.Client? client,
    bool explicit = false,
  }) async {
    final decision = decideNetworkAccess(
      offlineForced: OfflineModeSettings.enabled.value,
      explicitRequest: explicit,
    );
    if (!decision.allowed) {
      debugPrint('checkLatest: ${decision.reason}');
      return null;
    }
    if (AppConfig.githubRepo.startsWith('TON_PSEUDO')) return null;
    final uri = Uri.parse(
      'https://api.github.com/repos/${AppConfig.githubRepo}/releases/latest',
    );
    final ownedClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .get(
            uri,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'TheGoldenClean-Updater',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;
      final data = decoded;
      // Sécurité : on ne propose que des releases stables et publiques.
      if (data['draft'] == true || data['prerelease'] == true) return null;
      final tag = (data['tag_name'] as String?) ?? '';
      final latest = AppVersion.parse(tag);
      final current = AppVersion.parse(AppConfig.version);
      if (!latest.isNewerThan(current)) return null;
      return parseReleaseInfo(data, android: android, fallbackUri: uri);
    } catch (e) {
      debugPrint('checkLatest: $e');
      return null;
    } finally {
      if (ownedClient) httpClient.close();
    }
  }

  /// Transforme une entrée de l'API GitHub en données réellement publiées.
  /// Aucune taille ni empreinte n'est calculée ou inventée ici.
  static ReleaseInfo? parseReleaseInfo(
    Map<String, dynamic> data, {
    required bool android,
    required Uri fallbackUri,
  }) {
    if (data['draft'] == true || data['prerelease'] == true) return null;
    final tag = (data['tag_name'] as String?) ?? '';
    final suffix = android
        ? AppConfig.apkAssetSuffix
        : AppConfig.exeAssetSuffix;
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
      htmlUrl: (data['html_url'] as String?) ?? fallbackUri.toString(),
    );
  }

  /// Deux dernières releases STABLES pour l'assistant de mise à jour.
  /// En cas d'absence de réseau, de réponse invalide ou d'assets manquants,
  /// la liste est vide : l'interface affiche alors un état vide explicite.
  static Future<List<ReleaseInfo>> fetchRecentStableReleases({
    int limit = 2,
    http.Client? client,
    bool explicit = false,
  }) async {
    if (limit <= 0) return const <ReleaseInfo>[];
    final decision = decideNetworkAccess(
      offlineForced: OfflineModeSettings.enabled.value,
      explicitRequest: explicit,
    );
    if (!decision.allowed) {
      debugPrint('fetchRecentStableReleases: ${decision.reason}');
      return const <ReleaseInfo>[];
    }
    if (AppConfig.githubRepo.startsWith('TON_PSEUDO')) {
      return const <ReleaseInfo>[];
    }
    final perPage = (limit + 5).clamp(1, 20);
    final uri = Uri.parse(
      'https://api.github.com/repos/${AppConfig.githubRepo}/releases'
      '?per_page=$perPage',
    );
    final ownedClient = client == null;
    final httpClient = client ?? http.Client();
    try {
      final response = await httpClient
          .get(
            uri,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'TheGoldenClean-Updater',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return const <ReleaseInfo>[];
      final decoded = jsonDecode(response.body);
      if (decoded is! List) return const <ReleaseInfo>[];
      final releases = <ReleaseInfo>[];
      for (final raw in decoded) {
        if (raw is! Map<String, dynamic>) continue;
        final release = parseReleaseInfo(raw, android: true, fallbackUri: uri);
        if (release == null) continue;
        releases.add(release);
        if (releases.length == limit) break;
      }
      return List<ReleaseInfo>.unmodifiable(releases);
    } catch (e) {
      debugPrint('fetchRecentStableReleases: $e');
      return const <ReleaseInfo>[];
    } finally {
      if (ownedClient) httpClient.close();
    }
  }

  /// Hachage en flux : un APK volumineux n'est jamais chargé en mémoire.
  static Future<String> sha256OfFile(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  static Future<bool> _isValid(File file, ReleaseInfo release) async {
    if (!await file.exists()) return false;
    final length = await file.length();
    if (length == 0) return false;
    if (release.size > 0 && length != release.size) return false;
    if (release.sha256.isNotEmpty) {
      final actual = await sha256OfFile(file);
      if (actual.toLowerCase() != release.sha256.toLowerCase()) return false;
    }
    return true;
  }

  static Future<String> download(
    ReleaseInfo release, {
    void Function(double progress)? onProgress,
    http.Client? client,
  }) async {
    // On écrit dans le dossier Téléchargements public pour que le fichier
    // apparaisse directement dans le gestionnaire de fichiers Android.
    final downloads = await StatsService.getDownloadsDirectory();
    final folder = Directory(
      '$downloads${Platform.pathSeparator}The Golden Clean',
    );
    if (!await folder.exists()) await folder.create(recursive: true);
    final file = File(
      '${folder.path}${Platform.pathSeparator}${release.assetName}',
    );

    // Déjà téléchargé et vérifié ? On ne retélécharge pas (utile après une
    // erreur d'installation ou un redémarrage).
    if (await _isValid(file, release)) {
      onProgress?.call(1.0);
      await DownloadRecordStore.record(
        DownloadRecord(
          path: file.path,
          version: release.version,
          bytes: await file.length(),
          sha256: await sha256OfFile(file),
          downloadedAt: DateTime.now(),
        ),
      );
      return file.path;
    }

    if (!release.downloadUrl.startsWith('https://')) {
      throw const FormatException('URL de mise à jour invalide.');
    }
    // Le mode hors ligne forcé interdit tout téléchargement réseau, y compris
    // après une vérification explicitement demandée : l'UI l'indique avant.
    if (OfflineModeSettings.enabled.value) {
      throw const FormatException(
        'Mode hors ligne forcé : téléchargement réseau refusé. '
        'Désactive le mode hors ligne pour télécharger.',
      );
    }
    final part = File('${file.path}.part');
    if (await part.exists()) await part.delete();

    final ownedClient = client == null;
    final httpClient = client ?? http.Client();
    final request = http.Request('GET', Uri.parse(release.downloadUrl));
    late final http.StreamedResponse response;
    try {
      response = await httpClient
          .send(request)
          .timeout(const Duration(minutes: 5));
    } catch (e) {
      if (ownedClient) httpClient.close();
      rethrow;
    }
    if (response.statusCode != 200) {
      if (ownedClient) httpClient.close();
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
      // Le client n'est fermé qu'après consommation complète du flux.
      if (ownedClient) httpClient.close();
    }
    onProgress?.call(1.0);

    if (release.size > 0 && await part.length() != release.size) {
      await part.delete();
      throw const FormatException(
        'Taille de téléchargement incorrecte : mise à jour refusée.',
      );
    }
    // SHA-256 toujours calculé en flux, même si la release ne publie pas
    // de digest : l'historique local n'affiche qu'une valeur réellement mesurée.
    final actual = await sha256OfFile(part);
    if (release.sha256.isNotEmpty &&
        actual.toLowerCase() != release.sha256.toLowerCase()) {
      await part.delete();
      throw const FormatException(
        'Signature SHA-256 invalide : mise à jour refusée.',
      );
    }
    final savedBytes = await part.length();
    if (await file.exists()) await file.delete();
    await part.rename(file.path);
    await DownloadRecordStore.record(
      DownloadRecord(
        path: file.path,
        version: release.version,
        bytes: savedBytes,
        sha256: actual,
        downloadedAt: DateTime.now(),
      ),
    );
    return file.path;
  }
}

/// Écrit un document HTML autonome dans
/// `Téléchargements/The Golden Clean/rapport_<timestamp>.html`.
/// Aucun réseau : le contenu est généré localement puis simplement enregistré.
class ReportService {
  ReportService._();

  static Future<String?> exportHtmlToFile(String html) async {
    try {
      final base = await StatsService.getDownloadsDirectory();
      final dir = Directory('$base${Platform.pathSeparator}The Golden Clean');
      if (!await dir.exists()) await dir.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final file = File(
        '${dir.path}${Platform.pathSeparator}rapport_$stamp.html',
      );
      await file.writeAsString(html);
      return file.path;
    } catch (e) {
      debugPrint('exportHtmlToFile: $e');
      return null;
    }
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

  /// Vrai uniquement pour un ancien export non signé : l'interface doit alors
  /// demander une confirmation explicite avant toute écriture.
  final bool unsignedWarning;

  const SettingsImportPlan._({
    required this.ok,
    required this.message,
    required this.toApply,
    required this.ignored,
    required this.unsignedWarning,
  });

  factory SettingsImportPlan.invalid(String message) => SettingsImportPlan._(
    ok: false,
    message: message,
    toApply: const <String, Object>{},
    ignored: const <String>[],
    unsignedWarning: false,
  );

  String get summary => toApply.keys.map(SettingsService.labelFor).join(', ');
}

/// Import/export des préférences locales. Le journal, l'historique de
/// nettoyage, les caches et les secrets sont volontairement exclus.
class SettingsService {
  SettingsService._();

  /// Canal séparé du canal natif des stats : le plugin existant n'est pas
  /// modifié et ne peut pas être écrasé par un second gestionnaire.
  static const MethodChannel _settingsChannel = MethodChannel(
    'com.youssef.tuto14/settings',
  );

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
  static const String prefHighContrast = HighContrastSettings.prefKey;
  static const String prefLanguage = LanguageSettings.prefKey;
  static const String prefCustomLabels = kCustomLabelsKey;
  static const String prefCompactMode = CompactModeSettings.prefKey;

  /// Clé HMAC locale, générée une seule fois avec `Random.secure()`.
  /// Stockée dans les SharedPreferences de l'application : ce n'est PAS un
  /// keystore matériel (Android Keystore / hardware-backed). Elle n'est
  /// jamais affichée, exportée ni synchronisée, mais une personne ayant accès
  /// aux données de l'application peut la lire : la signature protège contre
  /// une modification accidentelle du fichier, pas contre un attaquant local.
  static const String prefExportSigningKey = 'export_hmac_key_v1';
  static const String signatureAlgorithm = 'HMAC-SHA256';
  static const int _signingKeyBytes = 32;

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
    prefHighContrast,
    prefLanguage,
    prefCustomLabels,
    prefCompactMode,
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
    prefHighContrast: 'Contraste élevé',
    prefLanguage: 'Langue',
    prefCustomLabels: 'Étiquettes personnalisées',
    prefCompactMode: 'Mode compact',
  };

  static String labelFor(String key) => _labels[key] ?? key;

  static String _hexEncode(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static List<int>? _hexDecode(String raw) {
    if (!RegExp(r'^[0-9A-Fa-f]+$').hasMatch(raw) || raw.length.isOdd) {
      return null;
    }
    final result = <int>[];
    for (var i = 0; i < raw.length; i += 2) {
      final byte = int.tryParse(raw.substring(i, i + 2), radix: 16);
      if (byte == null) return null;
      result.add(byte);
    }
    return result;
  }

  /// Clé locale persistée. Voir le commentaire de [prefExportSigningKey] :
  /// ce n'est volontairement pas présenté comme un keystore matériel.
  static Future<List<int>> _signingKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(prefExportSigningKey);
      if (stored != null) {
        final decoded = _hexDecode(stored);
        if (decoded != null && decoded.length == _signingKeyBytes) {
          return decoded;
        }
      }
      final random = Random.secure();
      final key = List<int>.generate(
        _signingKeyBytes,
        (_) => random.nextInt(256),
        growable: false,
      );
      await prefs.setString(prefExportSigningKey, _hexEncode(key));
      return key;
    } catch (e) {
      debugPrint('_signingKey: $e');
      rethrow;
    }
  }

  static String _sign(List<int> key, String payloadJson) =>
      Hmac(sha256, key).convert(utf8.encode(payloadJson)).toString();

  /// Comparaison en temps constant : aucune fuite par temps de réponse.
  static bool _sameSignature(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }

  /// Écrit `Téléchargements/The Golden Clean/reglages_<timestamp>.json`.
  /// Le fichier est une enveloppe signée HMAC-SHA256 ; la clé reste locale et
  /// n'apparaît jamais dans le fichier.
  /// Renvoie null s'il n'y a aucun réglage à exporter ou en cas d'erreur.
  static Future<String?> exportSettingsToFile() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final Map<String, dynamic> payload = <String, dynamic>{};
      for (final key in exportableKeys) {
        if (!prefs.containsKey(key)) continue;
        final value = prefs.get(key);
        if (value is String ||
            value is bool ||
            value is int ||
            value is double) {
          payload[key] = value;
        }
      }
      if (payload.isEmpty) return null;

      final key = await _signingKey();
      final envelope = <String, dynamic>{
        'algorithm': signatureAlgorithm,
        'signature': _sign(key, jsonEncode(payload)),
        'payload': payload,
      };

      final base = await StatsService.getDownloadsDirectory();
      final dir = Directory('$base${Platform.pathSeparator}The Golden Clean');
      if (!await dir.exists()) await dir.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final file = File(
        '${dir.path}${Platform.pathSeparator}reglages_$stamp.json',
      );
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(envelope),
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

  /// Vérifie l'enveloppe signée puis valide le contenu, sans aucune écriture.
  /// Un ancien export non signé reste lisible mais est signalé à l'interface :
  /// celle-ci doit demander une confirmation explicite avant import.
  static Future<SettingsImportPlan> parseImport(String raw) async {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      return SettingsImportPlan.invalid(
        'Format invalide : la racine du fichier doit être un objet JSON.',
      );
    }
    final map = decoded.map(
      (k, v) => MapEntry<String, dynamic>(k.toString(), v),
    );

    final isSignedEnvelope =
        map['algorithm'] == signatureAlgorithm &&
        map.containsKey('signature') &&
        map.containsKey('payload');
    if (!isSignedEnvelope) {
      return _parsePayload(map, unsigned: true);
    }

    final signature = map['signature'];
    final payload = map['payload'];
    if (signature is! String || signature.isEmpty || payload is! Map) {
      return SettingsImportPlan.invalid(
        'Enveloppe signée invalide : données de signature manquantes. '
        'Aucun réglage n’a été modifié.',
      );
    }
    final inner = payload.map(
      (k, v) => MapEntry<String, dynamic>(k.toString(), v),
    );
    try {
      final key = await _signingKey();
      final expected = _sign(key, jsonEncode(inner));
      if (!_sameSignature(signature, expected)) {
        return SettingsImportPlan.invalid(
          'Signature HMAC-SHA256 invalide : fichier modifié ou signé par une '
          'autre installation. Aucun réglage n’a été modifié.',
        );
      }
    } catch (e) {
      return SettingsImportPlan.invalid(
        'Vérification de signature impossible : $e. Aucun réglage n’a été modifié.',
      );
    }
    return _parsePayload(inner, unsigned: false);
  }

  /// Validation synchrone utilisée par la synchronisation LAN interne : cette
  /// source ne produit pas d'ancien export de fichier, donc aucun avertissement.
  static SettingsImportPlan parseSettingsJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      return SettingsImportPlan.invalid(
        'Format invalide : la racine du fichier doit être un objet JSON.',
      );
    }
    return _parsePayload(
      decoded.map((k, v) => MapEntry<String, dynamic>(k.toString(), v)),
      unsigned: false,
    );
  }

  /// Validation stricte, sans écriture. Les valeurs inconnues sont ignorées
  /// (et donc pas écrasées), les valeurs connues doivent avoir le bon type.
  static SettingsImportPlan _parsePayload(
    Map<String, dynamic> map, {
    required bool unsigned,
  }) {
    try {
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
          case prefHighContrast:
          case prefCompactMode:
            if (value is bool) {
              toApply[key] = value;
            } else {
              invalid.add(key);
            }
            break;
          case prefTextScale:
            if (value is num &&
                TextScaleSettings.options.contains(value.toDouble())) {
              toApply[key] = value.toDouble();
            } else {
              invalid.add(key);
            }
            break;
          case prefLanguage:
            if (value == LanguageSettings.french ||
                value == LanguageSettings.arabic) {
              toApply[key] = value;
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
          case prefCustomLabels:
            if (value is String) {
              final parsed = CustomLabels.parse(value);
              final canonical = jsonEncode(
                parsed.values.map((label) => label.toJson()).toList(),
              );
              toApply[key] = canonical;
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
        unsignedWarning: unsigned,
      );
    } catch (e) {
      debugPrint('_parsePayload: $e');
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
        final old = prefs.get(entry.key);
        if (value is bool) {
          await prefs.setBool(entry.key, value);
        } else if (value is int) {
          await prefs.setInt(entry.key, value);
        } else if (value is double) {
          await prefs.setDouble(entry.key, value);
        } else if (value is String) {
          await prefs.setString(entry.key, value);
        }
        await settingsHistory.record(
          key: entry.key,
          oldValue: old,
          newValue: value,
          source: 'import de réglages',
        );
      }

      final theme = plan.toApply[prefThemeMode];
      if (theme is int) ThemeSettings.mode.value = theme;
      final haptic = plan.toApply[prefHaptic];
      if (haptic is bool) HapticSettings.enabled.value = haptic;
      final lowInk = plan.toApply[prefLowInk];
      if (lowInk is bool) LowInkSettings.enabled.value = lowInk;
      final kiosk = plan.toApply[prefKiosk];
      if (kiosk is bool) KioskSettings.enabled.value = kiosk;
      final contrast = plan.toApply[prefHighContrast];
      if (contrast is bool) HighContrastSettings.enabled.value = contrast;
      final compact = plan.toApply[prefCompactMode];
      if (compact is bool) CompactModeSettings.enabled.value = compact;
      final language = plan.toApply[prefLanguage];
      if (language is String) LanguageSettings.code.value = language;
      final scale = plan.toApply[prefTextScale];
      if (scale is double) TextScaleSettings.scale.value = scale;
      if (plan.toApply.containsKey(prefCustomAccent) ||
          plan.toApply.containsKey(prefCustomBg) ||
          plan.toApply.containsKey(prefCustomText)) {
        final current = CustomThemeSettings.colors.value;
        CustomThemeSettings.colors.value = CustomThemeColors(
          accentHex:
              (plan.toApply[prefCustomAccent] as String?) ?? current.accentHex,
          bgHex: (plan.toApply[prefCustomBg] as String?) ?? current.bgHex,
          textHex: (plan.toApply[prefCustomText] as String?) ?? current.textHex,
        );
      }
      if (plan.toApply.containsKey(prefProfiles)) {
        cleanProfilesRevision.value++;
      }
      final importedLabels = plan.toApply[prefCustomLabels];
      if (importedLabels is String) {
        await CustomLabels.replace(CustomLabels.parse(importedLabels));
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
      final token = bytes
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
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
      return await _channel.invokeMethod<bool>('setLocalPayload', {
            'payloadJson': payloadJson,
          }) ??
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
      return await _channel.invokeMethod<bool>('startServer', {
            'port': port,
            'token': token,
          }) ??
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
