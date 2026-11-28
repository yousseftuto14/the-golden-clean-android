import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';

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
