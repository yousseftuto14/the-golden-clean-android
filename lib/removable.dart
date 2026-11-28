import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Pont SAF vers le plugin Android existant (`/permissions`, canal inchangé).
/// Aucune énumération silencieuse des USB n'est possible sur Android :
/// l'utilisateur choisit explicitement un arbre avec ACTION_OPEN_DOCUMENT_TREE.
const MethodChannel kRemovableChannel =
    MethodChannel('com.youssef.tuto14/permissions');

class RemovableException implements Exception {
  const RemovableException(this.message);
  final String message;
  @override
  String toString() => message;
}

class RemovablePick {
  const RemovablePick({
    required this.uri,
    required this.name,
    required this.persisted,
  });

  final String uri;
  final String name;
  final bool persisted;

  static RemovablePick? tryFromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return null;
    final uri = map['uri'] as String?;
    if (uri == null || uri.isEmpty) return null;
    return RemovablePick(
      uri: uri,
      name: (map['name'] as String?) ?? uri,
      persisted: map['persisted'] as bool? ?? false,
    );
  }
}

class RemovableItem {
  const RemovableItem({
    required this.uri,
    required this.name,
    required this.size,
    required this.mime,
    required this.depth,
  });

  final String uri;
  final String name;
  final int size;
  final String mime;
  final int depth;
}

class RemovableScanResult {
  const RemovableScanResult({
    required this.items,
    required this.scanned,
    required this.skipped,
    required this.truncated,
    required this.done,
    this.error,
  });

  final List<RemovableItem> items;
  final int scanned;
  final int skipped;
  final bool truncated;
  final bool done;
  final String? error;

  bool get ok => error == null;
}

class RemovableDeleteResult {
  const RemovableDeleteResult({
    required this.count,
    required this.freedBytes,
    required this.skipped,
    required this.failed,
    required this.trashed,
    required this.deleted,
    this.error,
  });

  final int count;
  final int freedBytes;
  final int skipped;
  final List<Map<dynamic, dynamic>> failed;
  final int trashed;
  final int deleted;
  final String? error;

  bool get ok => error == null;
}

@immutable
class RemovableCopyResult {
  final int count;
  final int bytes;
  final int failed;
  final bool cancelled;
  final String? error;

  const RemovableCopyResult({
    required this.count,
    required this.bytes,
    required this.failed,
    required this.cancelled,
    required this.error,
  });

  bool get ok => error == null && !cancelled;
}

/// État réel de l'hôte USB/OTG, lu via `UsbManager` côté Android.
@immutable
class UsbOtgStatus {
  final bool supported;
  final bool connected;
  final bool massStorage;
  final int count;
  final String message;

  const UsbOtgStatus({
    required this.supported,
    required this.connected,
    required this.massStorage,
    required this.count,
    required this.message,
  });

  factory UsbOtgStatus.fromMap(Map<dynamic, dynamic> map) => UsbOtgStatus(
        supported: map['supported'] == true,
        connected: map['connected'] == true,
        massStorage: map['massStorage'] == true,
        count: (map['count'] as num?)?.toInt() ?? 0,
        message: (map['message'] as String?) ?? 'État USB inconnu.',
      );
}

/// Message honnête, sans jamais prétendre qu'un OTG est présent quand
/// Android ne le signale pas. Fonction pure, testable sans plugin.
String usbOtgMessage(UsbOtgStatus status) {
  if (!status.supported) {
    return 'Cet appareil n’expose pas l’hôte USB (OTG) : aucun OTG détectable. '
        'Le dossier amovible reste choisissable manuellement via SAF.';
  }
  if (!status.connected || status.count <= 0) {
    return 'Aucun OTG connecté. Branche un périphérique puis réactualise.';
  }
  if (status.massStorage) {
    return 'OTG détecté : ${status.count} périphérique(s), dont un stockage de '
        'masse. Choisis le dossier via SAF pour l’analyser ou le nettoyer.';
  }
  return '${status.count} périphérique(s) USB connecté(s), aucun classé '
      'stockage de masse : présence d’un OTG non confirmée.';
}

class RemovableService {
  RemovableService._();

  /// Lecture seule de l'état USB/OTG via UsbManager. En cas d'erreur, le
  /// message natif est conservé : aucun « OTG détecté » inventé.
  static Future<UsbOtgStatus> getUsbOtgStatus() async {
    try {
      final map = await kRemovableChannel.invokeMapMethod<dynamic, dynamic>(
        'getUsbOtgStatus',
      );
      if (map == null) {
        return const UsbOtgStatus(
          supported: false,
          connected: false,
          massStorage: false,
          count: 0,
          message: 'État USB indisponible sur cet appareil.',
        );
      }
      return UsbOtgStatus.fromMap(map);
    } catch (e) {
      debugPrint('getUsbOtgStatus: $e');
      return const UsbOtgStatus(
        supported: false,
        connected: false,
        massStorage: false,
        count: 0,
        message: 'Détection USB impossible : aucune information fiable.',
      );
    }
  }

  /// Renvoie null si l'utilisateur annule le sélecteur système.
  /// Toute erreur est explicite : jamais de faux succès ni de dossier inventé.
  static Future<RemovablePick?> pickTree() async {
    try {
      final map = await kRemovableChannel.invokeMapMethod<dynamic, dynamic>(
        'pickRemovableTree',
      );
      return RemovablePick.tryFromMap(map);
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') return null;
      throw RemovableException(
        e.message ?? 'Sélecteur SAF indisponible.',
      );
    } catch (e) {
      debugPrint('pickRemovableTree: $e');
      throw const RemovableException('Sélecteur SAF indisponible.');
    }
  }

  /// Analyse en lecture seule, par tronces réelles. [onProgress] reçoit le
  /// nombre de fichiers réellement examinés ; [shouldCancel] permet d'arrêter
  /// proprement entre deux tronces.
  static Future<RemovableScanResult> scan({
    required String uri,
    required bool Function() shouldCancel,
    void Function(int scanned, int found)? onProgress,
  }) async {
    final all = <RemovableItem>[];
    var scanned = 0;
    var skipped = 0;
    var truncated = false;
    for (var page = 0; page < 200; page++) {
      if (shouldCancel()) {
        await cancel();
        return RemovableScanResult(
          items: List<RemovableItem>.unmodifiable(all),
          scanned: scanned,
          skipped: skipped,
          truncated: truncated,
          done: false,
          error: 'Analyse annulée par l’utilisateur.',
        );
      }
      final map = await kRemovableChannel.invokeMapMethod<dynamic, dynamic>(
        'scanRemovableTree',
        <String, dynamic>{'uri': uri, 'offset': all.length, 'limit': 60},
      );
      if (map == null) {
        return RemovableScanResult(
          items: List<RemovableItem>.unmodifiable(all),
          scanned: scanned,
          skipped: skipped,
          truncated: truncated,
          done: true,
          error: 'Le plugin SAF n’a renvoyé aucun résultat.',
        );
      }
      final error = map['error'] as String?;
      final raw = (map['items'] as List?) ?? const <dynamic>[];
      for (final entry in raw) {
        if (entry is! Map) continue;
        final documentUri = entry['uri'] as String?;
        if (documentUri == null || documentUri.isEmpty) continue;
        all.add(
          RemovableItem(
            uri: documentUri,
            name: (entry['name'] as String?) ?? documentUri,
            size: (entry['size'] as num?)?.toInt() ?? 0,
            mime: (entry['mime'] as String?) ?? '',
            depth: (entry['depth'] as num?)?.toInt() ?? 0,
          ),
        );
      }
      scanned = (map['scanned'] as num?)?.toInt() ?? scanned;
      skipped = (map['skipped'] as num?)?.toInt() ?? skipped;
      truncated = map['truncated'] as bool? ?? truncated;
      onProgress?.call(scanned, all.length);
      if (error != null && error.isNotEmpty) {
        return RemovableScanResult(
          items: List<RemovableItem>.unmodifiable(all),
          scanned: scanned,
          skipped: skipped,
          truncated: truncated,
          done: true,
          error: error,
        );
      }
      if (map['done'] as bool? ?? true) break;
    }
    return RemovableScanResult(
      items: List<RemovableItem>.unmodifiable(all),
      scanned: scanned,
      skipped: skipped,
      truncated: truncated,
      done: true,
    );
  }

  static Future<void> cancel() async {
    try {
      await kRemovableChannel.invokeMethod<bool>('cancelRemovableScan');
    } catch (e) {
      debugPrint('cancelRemovableScan: $e');
    }
  }

  /// Copie SAF des documents choisis vers un dossier destination choisi par
  /// l'utilisateur. La source n'est jamais modifiée. Résumé exact renvoyé.
  static Future<RemovableCopyResult> copy(List<String> uris) async {
    try {
      final map = await kRemovableChannel.invokeMapMethod<dynamic, dynamic>(
            'copyRemovableDocuments',
            <String, dynamic>{'uris': uris},
          ) ??
          <dynamic, dynamic>{};
      return RemovableCopyResult(
        count: (map['count'] as num?)?.toInt() ?? 0,
        bytes: (map['bytes'] as num?)?.toInt() ?? 0,
        failed: (map['failed'] as num?)?.toInt() ?? 0,
        cancelled: map['cancelled'] == true,
        error: map['error'] as String?,
      );
    } on PlatformException catch (e) {
      if (e.code == 'CANCELLED') {
        return const RemovableCopyResult(
          count: 0,
          bytes: 0,
          failed: 0,
          cancelled: true,
          error: null,
        );
      }
      return RemovableCopyResult(
        count: 0,
        bytes: 0,
        failed: uris.length,
        cancelled: false,
        error: e.message ?? 'Copie SAF impossible.',
      );
    } catch (e) {
      debugPrint('copyRemovableDocuments: $e');
      return RemovableCopyResult(
        count: 0,
        bytes: 0,
        failed: uris.length,
        cancelled: false,
        error: 'Copie SAF impossible : $e',
      );
    }
  }

  /// Suppression via DocumentsContract (corbeille si disponible). Le plugin
  /// renvoie le détail des échecs : aucun succès n'est annoncé à tort.
  static Future<RemovableDeleteResult> delete(List<String> uris) async {
    try {
      final map = await kRemovableChannel.invokeMapMethod<dynamic, dynamic>(
        'deleteRemovableDocuments',
        <String, dynamic>{'uris': uris},
      ) ?? <dynamic, dynamic>{};
      return RemovableDeleteResult(
        count: (map['count'] as num?)?.toInt() ?? 0,
        freedBytes: (map['freedBytes'] as num?)?.toInt() ?? 0,
        skipped: (map['skipped'] as num?)?.toInt() ?? 0,
        failed: (map['failed'] as List?)?.whereType<Map>().toList() ??
            <Map<dynamic, dynamic>>[],
        trashed: (map['trashed'] as num?)?.toInt() ?? 0,
        deleted: (map['deleted'] as num?)?.toInt() ?? 0,
        error: map['error'] as String?,
      );
    } on PlatformException catch (e) {
      return RemovableDeleteResult(
        count: 0,
        freedBytes: 0,
        skipped: uris.length,
        failed: <Map<dynamic, dynamic>>[],
        trashed: 0,
        deleted: 0,
        error: e.message ?? 'Suppression SAF impossible.',
      );
    }
  }
}
