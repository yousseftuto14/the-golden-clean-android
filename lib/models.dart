import 'dart:math';

import 'package:flutter/foundation.dart';

/// Comparateur de versions compatible pré-release (x.y.z-tag.n), sans dépendance.
class AppVersion implements Comparable<AppVersion> {
  final int major;
  final int minor;
  final int patch;

  /// Identifiants de pré-release. Vide = version stable.
  final List<String> pre;

  const AppVersion(this.major, this.minor, this.patch, [this.pre = const <String>[]]);

  bool get isPreRelease => pre.isNotEmpty;

  factory AppVersion.parse(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('v')) cleaned = cleaned.substring(1);
    // Métadonnées de build (+xxx) ignorées dans la comparaison.
    final withoutBuild = cleaned.split('+').first;
    final dash = withoutBuild.split('-');
    final core = dash.first.split('.');
    int at(int i) => i < core.length ? int.tryParse(core[i]) ?? 0 : 0;
    final identifiers = dash.length > 1
        ? dash.sublist(1).join('-').split('.').where((s) => s.isNotEmpty).toList()
        : <String>[];
    return AppVersion(at(0), at(1), at(2), identifiers);
  }

  bool isNewerThan(AppVersion other) => compareTo(other) > 0;

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);

    // Stable > pré-release quand le tronc est identique.
    if (!isPreRelease && other.isPreRelease) return 1;
    if (isPreRelease && !other.isPreRelease) return -1;
    if (!isPreRelease && !other.isPreRelease) return 0;

    final count = pre.length < other.pre.length ? pre.length : other.pre.length;
    for (var i = 0; i < count; i++) {
      final a = pre[i];
      final b = other.pre[i];
      final aNum = int.tryParse(a);
      final bNum = int.tryParse(b);
      if (aNum != null && bNum != null) {
        if (aNum != bNum) return aNum.compareTo(bNum);
      } else if (aNum != null) {
        return -1; // numérique < alphanumérique (règle semver)
      } else if (bNum != null) {
        return 1;
      } else if (a != b) {
        return a.compareTo(b);
      }
    }
    return pre.length.compareTo(other.pre.length);
  }

  @override
  String toString() => '$major.$minor.$patch${isPreRelease ? '-${pre.join('.')}' : ''}';
}

class DeviceStats {
  final double cpuPercent;
  final int totalMemory;
  final int usedMemory;
  final int freeMemory;
  final double memoryPercent;
  final int rxBytes;
  final int txBytes;
  final int totalStorage;
  final int freeStorage;
  final double batteryPercent;
  final bool isCharging;
  final String versionName;
  final String packageName;

  const DeviceStats({
    this.cpuPercent = 0,
    this.totalMemory = 0,
    this.usedMemory = 0,
    this.freeMemory = 0,
    this.memoryPercent = 0,
    this.rxBytes = 0,
    this.txBytes = 0,
    this.totalStorage = 0,
    this.freeStorage = 0,
    this.batteryPercent = -1,
    this.isCharging = false,
    this.versionName = '',
    this.packageName = '',
  });

  factory DeviceStats.fromMap(Map<dynamic, dynamic> m) {
    double d(String k) => (m[k] as num?)?.toDouble() ?? 0.0;
    int i(String k) => (m[k] as num?)?.toInt() ?? 0;
    return DeviceStats(
      cpuPercent: d('cpuPercent').clamp(0.0, 100.0),
      totalMemory: i('totalMemory'),
      usedMemory: i('usedMemory'),
      freeMemory: i('freeMemory'),
      memoryPercent: d('memoryPercent').clamp(0.0, 100.0),
      rxBytes: i('rxBytes'),
      txBytes: i('txBytes'),
      totalStorage: i('totalStorage'),
      freeStorage: i('freeStorage'),
      batteryPercent: (m['batteryPercent'] as num?)?.toDouble() ?? -1.0,
      isCharging: m['isCharging'] as bool? ?? false,
      versionName: (m['versionName'] as String?) ?? '',
      packageName: (m['packageName'] as String?) ?? '',
    );
  }
}

/// Processus/application réellement observé. [label] est le libellé lisible
/// fourni par PackageManager, [packageName] l'identifiant Android et [source]
/// la provenance honnête de l'observation (activity_manager / usage_stats).
class ProcessInfo {
  final int pid;
  final String name;
  final String label;
  final String packageName;
  final double memoryMb;
  final bool isSystem;
  final String source;

  const ProcessInfo({
    required this.pid,
    required this.name,
    required this.memoryMb,
    required this.isSystem,
    this.label = '',
    this.packageName = '',
    this.source = 'activity_manager',
  });

  factory ProcessInfo.fromMap(Map<dynamic, dynamic> m) => ProcessInfo(
        pid: (m['pid'] as num?)?.toInt() ?? 0,
        name: (m['name'] as String?) ?? 'inconnu',
        label: (m['label'] as String?) ?? '',
        packageName: (m['packageName'] as String?) ?? '',
        memoryMb: (m['memoryMb'] as num?)?.toDouble() ?? 0.0,
        isSystem: m['isSystem'] as bool? ?? false,
        source: (m['source'] as String?) ?? 'activity_manager',
      );

  /// Nom affiché : le libellé humain quand Android le fournit, sinon le nom
  /// de processus système. Ne jamais remplacer une donnée absente par un faux.
  String get displayName => label.trim().isEmpty ? name : label.trim();

  bool matches(String rawQuery) {
    final query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    if (displayName.toLowerCase().contains(query)) return true;
    if (name.toLowerCase().contains(query)) return true;
    if (packageName.toLowerCase().contains(query)) return true;
    if (query.length >= 2 && pid.toString().contains(query)) return true;
    if (source.toLowerCase().contains(query)) return true;
    return false;
  }
}

class ReleaseInfo {
  final String version;
  final String notes;
  final String assetName;
  final String downloadUrl;
  final String sha256;
  final int size;
  final String htmlUrl;

  const ReleaseInfo({
    required this.version,
    required this.notes,
    required this.assetName,
    required this.downloadUrl,
    required this.sha256,
    required this.size,
    required this.htmlUrl,
  });
}

class CleanCategory {
  final String id;
  final String title;
  final String description;
  final int fileCount;
  final int bytes;
  final bool requiresStorageAccess;
  final List<String> samples;

  const CleanCategory({
    required this.id,
    required this.title,
    required this.description,
    required this.fileCount,
    required this.bytes,
    required this.requiresStorageAccess,
    required this.samples,
  });

  factory CleanCategory.fromMap(Map<dynamic, dynamic> m) => CleanCategory(
        id: (m['id'] as String?) ?? '',
        title: (m['title'] as String?) ?? '',
        description: (m['description'] as String?) ?? '',
        fileCount: (m['fileCount'] as num?)?.toInt() ?? 0,
        bytes: (m['bytes'] as num?)?.toInt() ?? 0,
        requiresStorageAccess: m['requiresStorageAccess'] as bool? ?? false,
        samples: (m['samples'] as List?)?.whereType<String>().toList() ?? [],
      );
}

class CleanLogEntry {
  final String time;
  final String action;
  final String detail;

  const CleanLogEntry({
    required this.time,
    required this.action,
    required this.detail,
  });

  factory CleanLogEntry.fromMap(Map<dynamic, dynamic> m) => CleanLogEntry(
        time: (m['time'] as String?) ?? '',
        action: (m['action'] as String?) ?? '',
        detail: (m['detail'] as String?) ?? '',
      );
}

class CleanResult {
  final int freedBytes;
  final int deletedFiles;
  final List<CleanLogEntry> entries;

  /// Octets réellement supprimés par catégorie, mesurés côté natif pendant
  /// `cleanSelected`. Map vide sur un ancien plugin : aucune estimation.
  final Map<String, int> categoryBytes;

  const CleanResult({
    required this.freedBytes,
    required this.deletedFiles,
    required this.entries,
    this.categoryBytes = const <String, int>{},
  });

  factory CleanResult.fromMap(Map<dynamic, dynamic> m) {
    final raw = m['categoryBytes'];
    final parsed = <String, int>{};
    if (raw is Map) {
      raw.forEach((key, value) {
        if (key is String && value is num && value >= 0) {
          parsed[key] = value.toInt();
        }
      });
    }
    return CleanResult(
      freedBytes: (m['freedBytes'] as num?)?.toInt() ?? 0,
      deletedFiles: (m['deletedFiles'] as num?)?.toInt() ?? 0,
      entries: (m['entries'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map(CleanLogEntry.fromMap)
              .toList() ??
          [],
      categoryBytes: Map<String, int>.unmodifiable(parsed),
    );
  }
}

/// Élément réellement présent dans la corbeille applicative
/// (`filesDir/quarantine`). Aucune taille ni date n'est inventée ici.
@immutable
class TrashItem {
  final String name;
  final int size;
  final String origin;
  final DateTime? storedAt;

  const TrashItem({
    required this.name,
    required this.size,
    required this.origin,
    this.storedAt,
  });

  factory TrashItem.fromMap(Map<dynamic, dynamic> map) {
    final rawStamp = map['storedAtMs'];
    DateTime? storedAt;
    if (rawStamp is num && rawStamp > 0) {
      storedAt = DateTime.fromMillisecondsSinceEpoch(rawStamp.round());
    }
    return TrashItem(
      name: (map['name'] as String?) ?? '',
      size: (map['size'] as num?)?.toInt() ?? 0,
      origin: (map['origin'] as String?) ?? '',
      storedAt: storedAt,
    );
  }
}

/// Résultat exact du vidage de la corbeille applicative.
@immutable
class TrashEmptyResult {
  final bool ok;
  final int count;
  final int freedBytes;
  final List<String> failed;
  final String? error;

  const TrashEmptyResult({
    required this.ok,
    required this.count,
    required this.freedBytes,
    required this.failed,
    required this.error,
  });

  factory TrashEmptyResult.fromMap(Map<dynamic, dynamic> map) {
    final rawFailed = map['failed'];
    final failed = <String>[];
    if (rawFailed is List) {
      for (final entry in rawFailed) {
        if (entry is Map) {
          final name = (entry['name'] as String?) ?? '';
          final reason = (entry['reason'] as String?) ?? 'raison inconnue';
          failed.add(name.isEmpty ? reason : '$name : $reason');
        }
      }
    }
    return TrashEmptyResult(
      ok: map['ok'] == true,
      count: (map['count'] as num?)?.toInt() ?? 0,
      freedBytes: (map['freedBytes'] as num?)?.toInt() ?? 0,
      failed: List<String>.unmodifiable(failed),
      error: map['error'] as String?,
    );
  }
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 Mo';
  final units = ['octets', 'Ko', 'Mo', 'Go', 'To'];
  final exponent = min(log(bytes) / log(1024), units.length - 1).floor();
  final value = bytes / pow(1024, exponent);
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[exponent]}';
}
