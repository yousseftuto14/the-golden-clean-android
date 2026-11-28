import 'dart:math';

/// Comparateur de versions simple (x.y.z), sans dépendance externe.
class AppVersion implements Comparable<AppVersion> {
  final int major;
  final int minor;
  final int patch;

  const AppVersion(this.major, this.minor, this.patch);

  factory AppVersion.parse(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^v'), '');
    final parts = cleaned.split(RegExp(r'[.+\-]'));
    int at(int i) => i < parts.length ? int.tryParse(parts[i]) ?? 0 : 0;
    return AppVersion(at(0), at(1), at(2));
  }

  bool isNewerThan(AppVersion other) => compareTo(other) > 0;

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    return patch.compareTo(other.patch);
  }

  @override
  String toString() => '$major.$minor.$patch';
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

class ProcessInfo {
  final int pid;
  final String name;
  final double memoryMb;
  final bool isSystem;

  const ProcessInfo({
    required this.pid,
    required this.name,
    required this.memoryMb,
    required this.isSystem,
  });

  factory ProcessInfo.fromMap(Map<dynamic, dynamic> m) => ProcessInfo(
        pid: (m['pid'] as num?)?.toInt() ?? 0,
        name: (m['name'] as String?) ?? 'inconnu',
        memoryMb: (m['memoryMb'] as num?)?.toDouble() ?? 0.0,
        isSystem: m['isSystem'] as bool? ?? false,
      );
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

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 Mo';
  final units = ['octets', 'Ko', 'Mo', 'Go', 'To'];
  final exponent = min(log(bytes) / log(1024), units.length - 1).floor();
  final value = bytes / pow(1024, exponent);
  return '${value.toStringAsFixed(value >= 100 ? 0 : 1)} ${units[exponent]}';
}
