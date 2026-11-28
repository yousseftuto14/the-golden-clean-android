import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Canal distinct : aucun canal existant n'est modifié.
const String kTreeBrowserChannel = 'com.youssef.tuto14/tree-browser';
const String kTreeBrowserProgressChannel =
    'com.youssef.tuto14/tree-browser-progress';

/// Clé locale des déplacements en quarantaine SAF, pour pouvoir les restaurer.
const String kTreeQuarantineKey = 'tree_quarantine_v1';
const String kTreeQuarantineFolderKey = 'tree_quarantine_folder_v1';
const int kTreeQuarantineMaxEntries = 100;

/// Aucun appel natif ne peut rester bloqué indéfiniment. La sélection SAF est
/// volontairement exclue : elle attend une action humaine dans Android.
const Duration kTreeNativeTimeout = Duration(seconds: 60);
const Duration kTreeScanTimeout = Duration(seconds: 90);

Map<String, dynamic> _stringMap(dynamic raw) => raw is Map
    ? raw.map((key, value) => MapEntry<String, dynamic>(key.toString(), value))
    : <String, dynamic>{};

String? _text(dynamic raw) {
  if (raw is! String) return null;
  return raw.isEmpty ? null : raw;
}

int _integer(dynamic raw) => raw is num && raw >= 0 ? raw.round() : 0;

bool _boolean(dynamic raw) => raw == true;

/// Dossier SAF choisi avec ACTION_OPEN_DOCUMENT_TREE.
@immutable
class TreePick {
  const TreePick({
    required this.uri,
    required this.name,
    required this.persisted,
  });

  final String uri;
  final String name;
  final bool persisted;

  factory TreePick.fromMap(Map<String, dynamic> map) => TreePick(
        uri: _text(map['uri']) ?? '',
        name: _text(map['name']) ?? '',
        persisted: _boolean(map['persisted']),
      );

  bool get isValid => uri.isNotEmpty;
}

/// Un nœud réellement renvoyé par le fournisseur SAF (un seul niveau à la fois).
@immutable
class TreeNode {
  const TreeNode({
    required this.uri,
    required this.name,
    required this.isDir,
    required this.size,
    required this.modified,
  });

  final String uri;
  final String name;
  final bool isDir;
  final int size;
  final int modified;

  factory TreeNode.fromMap(Map<String, dynamic> map) => TreeNode(
        uri: _text(map['uri']) ?? '',
        name: _text(map['name']) ?? '',
        isDir: _boolean(map['isDir']),
        size: _integer(map['size']),
        modified: _integer(map['modified']),
      );

  bool get isValid => uri.isNotEmpty && name.isNotEmpty;
}

@immutable
class TreeListResult {
  const TreeListResult({
    required this.items,
    required this.error,
    required this.truncated,
  });

  final List<TreeNode> items;
  final String? error;
  final bool truncated;

  bool get ok => error == null;

  factory TreeListResult.fromMap(Map<String, dynamic> map) {
    final raw = map['items'];
    final items = <TreeNode>[];
    if (raw is List) {
      for (final entry in raw) {
        final node = TreeNode.fromMap(_stringMap(entry));
        if (node.isValid) items.add(node);
      }
    }
    return TreeListResult(
      items: List<TreeNode>.unmodifiable(items),
      error: _text(map['error']),
      truncated: _boolean(map['truncated']),
    );
  }

  factory TreeListResult.failure(String message) => TreeListResult(
        items: const <TreeNode>[],
        error: message,
        truncated: false,
      );
}

/// Taille réelle d'un dossier de premier niveau, calculée hors UI.
@immutable
class TreeFolderSize {
  const TreeFolderSize({
    required this.id,
    required this.name,
    required this.bytes,
    required this.files,
  });

  final String id;
  final String name;
  final int bytes;
  final int files;

  factory TreeFolderSize.fromMap(Map<String, dynamic> map) => TreeFolderSize(
        id: _text(map['id']) ?? '',
        name: _text(map['name']) ?? '',
        bytes: _integer(map['bytes']),
        files: _integer(map['files']),
      );
}

@immutable
class TreeSizeResult {
  const TreeSizeResult({
    required this.items,
    required this.scanned,
    required this.skipped,
    required this.truncated,
    required this.cancelled,
    required this.error,
  });

  final List<TreeFolderSize> items;
  final int scanned;
  final int skipped;
  final bool truncated;
  final bool cancelled;
  final String? error;

  bool get ok => error == null;

  factory TreeSizeResult.fromMap(Map<String, dynamic> map) {
    final raw = map['items'];
    final items = <TreeFolderSize>[];
    if (raw is List) {
      for (final entry in raw) {
        final folder = TreeFolderSize.fromMap(_stringMap(entry));
        if (folder.name.isNotEmpty) items.add(folder);
      }
    }
    return TreeSizeResult(
      items: List<TreeFolderSize>.unmodifiable(items),
      scanned: _integer(map['scanned']),
      skipped: _integer(map['skipped']),
      truncated: _boolean(map['truncated']),
      cancelled: _boolean(map['cancelled']),
      error: _text(map['error']),
    );
  }

  factory TreeSizeResult.failure(String message) => TreeSizeResult(
        items: const <TreeFolderSize>[],
        scanned: 0,
        skipped: 0,
        truncated: false,
        cancelled: false,
        error: message,
      );
}

/// Progression réelle : nombre de documents SAF effectivement examinés.
@immutable
class TreeProgress {
  const TreeProgress({required this.phase, required this.done});

  final String phase;
  final int done;

  factory TreeProgress.fromMap(Map<String, dynamic> map) => TreeProgress(
        phase: _text(map['phase']) ?? 'analyse',
        done: _integer(map['done']),
      );
}

/// Un document déplacé : toutes les valeurs proviennent du plugin SAF.
@immutable
class TreeQuarantined {
  const TreeQuarantined({
    required this.uri,
    required this.parentUri,
    required this.name,
    required this.size,
  });

  final String uri;
  final String parentUri;
  final String name;
  final int size;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'uri': uri,
        'parentUri': parentUri,
        'name': name,
        'size': size,
      };

  factory TreeQuarantined.fromMap(Map<String, dynamic> map) => TreeQuarantined(
        uri: _text(map['uri']) ?? '',
        parentUri: _text(map['parentUri']) ?? '',
        name: _text(map['name']) ?? '',
        size: _integer(map['size']),
      );

  static TreeQuarantined? tryFromJson(dynamic raw) {
    final map = _stringMap(raw);
    final entry = TreeQuarantined.fromMap(map);
    if (entry.uri.isEmpty || entry.parentUri.isEmpty || entry.name.isEmpty) {
      return null;
    }
    return entry;
  }

  bool get isValid =>
      uri.isNotEmpty && parentUri.isNotEmpty && name.isNotEmpty;
}

@immutable
class TreeActionResult {
  const TreeActionResult({
    required this.moved,
    required this.skipped,
    required this.failed,
    required this.quarantineUri,
    required this.rootUri,
    required this.error,
  });

  final List<TreeQuarantined> moved;
  final int skipped;
  final List<String> failed;
  final String quarantineUri;
  final String rootUri;
  final String? error;

  bool get ok => error == null;

  int get movedBytes =>
      moved.fold<int>(0, (sum, entry) => sum + entry.size);

  factory TreeActionResult.fromMap(Map<String, dynamic> map) {
    final rawMoved = map['moved'];
    final moved = <TreeQuarantined>[];
    if (rawMoved is List) {
      for (final entry in rawMoved) {
        final item = TreeQuarantined.fromMap(_stringMap(entry));
        if (item.isValid) moved.add(item);
      }
    }
    final failed = <String>[];
    final rawFailed = map['failed'];
    if (rawFailed is List) {
      for (final entry in rawFailed) {
        final mapEntry = _stringMap(entry);
        final uri = _text(mapEntry['uri']) ?? '';
        final reason = _text(mapEntry['reason']) ?? 'raison inconnue';
        failed.add(uri.isEmpty ? reason : '$uri : $reason');
      }
    }
    return TreeActionResult(
      moved: List<TreeQuarantined>.unmodifiable(moved),
      skipped: _integer(map['skipped']),
      failed: List<String>.unmodifiable(failed),
      quarantineUri: _text(map['quarantineUri']) ?? '',
      rootUri: _text(map['rootUri']) ?? '',
      error: _text(map['error']),
    );
  }

  factory TreeActionResult.failure(String message) => TreeActionResult(
        moved: const <TreeQuarantined>[],
        skipped: 0,
        failed: const <String>[],
        quarantineUri: '',
        rootUri: '',
        error: message,
      );
}

@immutable
class TreeRestoreResult {
  const TreeRestoreResult({
    required this.count,
    required this.failed,
    required this.error,
  });

  final int count;
  final List<String> failed;
  final String? error;

  bool get ok => error == null;

  factory TreeRestoreResult.fromMap(Map<String, dynamic> map) {
    final failed = <String>[];
    final raw = map['failed'];
    if (raw is List) {
      for (final entry in raw) {
        final mapEntry = _stringMap(entry);
        final uri = _text(mapEntry['uri']) ?? '';
        final reason = _text(mapEntry['reason']) ?? 'raison inconnue';
        failed.add(uri.isEmpty ? reason : '$uri : $reason');
      }
    }
    return TreeRestoreResult(
      count: _integer(map['count']),
      failed: List<String>.unmodifiable(failed),
      error: _text(map['error']),
    );
  }

  factory TreeRestoreResult.failure(String message) => TreeRestoreResult(
        count: 0,
        failed: const <String>[],
        error: message,
      );
}

/// Résumé exact d'une sélection : uniquement des tailles SAF réelles.
@immutable
class TreeSelectionSummary {
  const TreeSelectionSummary({required this.count, required this.bytes});

  final int count;
  final int bytes;

  bool get isEmpty => count == 0;
}

TreeSelectionSummary summarizeTreeSelection(Iterable<TreeNode> nodes) {
  var count = 0;
  var bytes = 0;
  for (final node in nodes) {
    count++;
    bytes += node.size;
  }
  return TreeSelectionSummary(count: count, bytes: bytes);
}

/// Whitelist stricte : un élément protégé n'est même pas proposé à l'action.
/// Comparaison insensible à la casse, sur URI complète, chemin absolu ou nom.
bool isTreeItemProtected({
  required String name,
  required String uri,
  required List<String> whitelist,
}) {
  if (name.isEmpty) return false;
  final lowerName = name.toLowerCase();
  final lowerUri = uri.toLowerCase();
  for (final raw in whitelist) {
    final entry = raw.trim().toLowerCase();
    if (entry.isEmpty) continue;
    if (entry == lowerName || entry.endsWith('/$lowerName')) return true;
    if (entry == lowerUri) return true;
    if (entry.startsWith('/') && lowerUri.endsWith(entry)) return true;
  }
  return false;
}

/// Persistance locale des déplacements, pour une restauration honnête.
class TreeQuarantineStore {
  TreeQuarantineStore._();

  static Future<List<TreeQuarantined>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kTreeQuarantineKey);
      if (raw == null || raw.isEmpty) return const <TreeQuarantined>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <TreeQuarantined>[];
      final entries = <TreeQuarantined>[];
      for (final item in decoded) {
        final entry = TreeQuarantined.tryFromJson(item);
        if (entry != null) entries.add(entry);
      }
      if (entries.length > kTreeQuarantineMaxEntries) {
        entries.removeRange(0, entries.length - kTreeQuarantineMaxEntries);
      }
      return List<TreeQuarantined>.unmodifiable(entries);
    } catch (e) {
      debugPrint('TreeQuarantineStore.load: $e');
      return const <TreeQuarantined>[];
    }
  }

  static Future<void> save(List<TreeQuarantined> entries) async {
    final kept = entries.length > kTreeQuarantineMaxEntries
        ? entries.sublist(entries.length - kTreeQuarantineMaxEntries)
        : entries;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kTreeQuarantineKey,
        jsonEncode(kept.map((entry) => entry.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('TreeQuarantineStore.save: $e');
    }
  }

  static Future<int> add(List<TreeQuarantined> entries) async {
    if (entries.isEmpty) return 0;
    final current = await load();
    final next = <TreeQuarantined>[...current, ...entries];
    await save(next);
    return next.length > kTreeQuarantineMaxEntries
        ? kTreeQuarantineMaxEntries
        : next.length;
  }

  static Future<void> remove(Set<String> uris) async {
    if (uris.isEmpty) return;
    final current = await load();
    await save(current.where((entry) => !uris.contains(entry.uri)).toList());
  }

  /// URI du dossier de quarantaine SAF, conservée pour la restauration.
  static Future<String> loadFolderUri() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(kTreeQuarantineFolderKey) ?? '';
    } catch (e) {
      debugPrint('TreeQuarantineStore.loadFolderUri: $e');
      return '';
    }
  }

  static Future<void> saveFolderUri(String uri) async {
    if (uri.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kTreeQuarantineFolderKey, uri);
    } catch (e) {
      debugPrint('TreeQuarantineStore.saveFolderUri: $e');
    }
  }
}

/// Pont Dart vers le plugin SAF. Aucune suppression n'est exposée ici.
class TreeBrowserService {
  TreeBrowserService._();

  static const MethodChannel _channel = MethodChannel(kTreeBrowserChannel);
  static const EventChannel _progressChannel =
      EventChannel(kTreeBrowserProgressChannel);

  static Stream<TreeProgress> get progress =>
      _progressChannel.receiveBroadcastStream().map(
            (event) => TreeProgress.fromMap(_stringMap(event)),
          );

  static Future<TreePick?> pickTree() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('pickTree');
      if (raw == null) return null;
      final pick = TreePick.fromMap(_stringMap(raw));
      return pick.isValid ? pick : null;
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Sélection SAF impossible.');
    } catch (e) {
      debugPrint('TreeBrowserService.pickTree: $e');
      throw FormatException('Sélection SAF impossible : $e');
    }
  }

  static Future<TreeListResult> listChildren(String? documentUri) async {
    try {
      final raw = await _channel
          .invokeMethod<dynamic>(
            'listChildren',
            <String, dynamic>{'uri': documentUri ?? ''},
          )
          .timeout(kTreeNativeTimeout);
      return TreeListResult.fromMap(_stringMap(raw));
    } on PlatformException catch (e) {
      return TreeListResult.failure(e.message ?? 'Lecture SAF refusée.');
    } catch (e) {
      debugPrint('TreeBrowserService.listChildren: $e');
      return TreeListResult.failure('Lecture SAF impossible : $e');
    }
  }

  static Future<TreeSizeResult> scanSizes({
    int limit = 20,
    String? folderUri,
  }) async {
    try {
      final raw = await _channel
          .invokeMethod<dynamic>(
            'scanSizes',
            <String, dynamic>{
              'limit': limit,
              'folderUri': folderUri ?? '',
            },
          )
          .timeout(kTreeScanTimeout);
      return TreeSizeResult.fromMap(_stringMap(raw));
    } on PlatformException catch (e) {
      return TreeSizeResult.failure(e.message ?? 'Calcul SAF refusé.');
    } catch (e) {
      debugPrint('TreeBrowserService.scanSizes: $e');
      return TreeSizeResult.failure('Calcul des tailles impossible : $e');
    }
  }

  static Future<bool> cancelSizes() async {
    try {
      return await _channel.invokeMethod<bool>('cancelSizes') ?? false;
    } catch (e) {
      debugPrint('TreeBrowserService.cancelSizes: $e');
      return false;
    }
  }

  static Future<void> clearTree() async {
    try {
      await _channel.invokeMethod<bool>('clearTree');
    } catch (e) {
      debugPrint('TreeBrowserService.clearTree: $e');
    }
  }

  /// Déplacement dans la quarantaine SAF. Aucune suppression directe.
  static Future<TreeActionResult> quarantineDocuments({
    required List<TreeQuarantined> documents,
    required List<String> whitelist,
  }) async {
    if (documents.isEmpty) return TreeActionResult.failure('Aucune sélection.');
    try {
      final raw = await _channel
          .invokeMethod<dynamic>(
            'quarantineDocuments',
            <String, dynamic>{
              'uris': documents.map((entry) => entry.uri).toList(),
              'parents': documents.map((entry) => entry.parentUri).toList(),
              'whitelist': whitelist,
            },
          )
          .timeout(kTreeNativeTimeout);
      return TreeActionResult.fromMap(_stringMap(raw));
    } on PlatformException catch (e) {
      return TreeActionResult.failure(e.message ?? 'Déplacement SAF refusé.');
    } catch (e) {
      debugPrint('TreeBrowserService.quarantineDocuments: $e');
      return TreeActionResult.failure('Déplacement impossible : $e');
    }
  }

  static Future<TreeRestoreResult> restoreDocuments({
    required List<TreeQuarantined> entries,
    required String quarantineUri,
  }) async {
    if (entries.isEmpty) return TreeRestoreResult.failure('Aucune entrée.');
    try {
      final raw = await _channel
          .invokeMethod<dynamic>(
            'restoreDocuments',
            <String, dynamic>{
              'entries': entries.map((entry) => entry.toJson()).toList(),
              'quarantineUri': quarantineUri,
            },
          )
          .timeout(kTreeNativeTimeout);
      return TreeRestoreResult.fromMap(_stringMap(raw));
    } on PlatformException catch (e) {
      return TreeRestoreResult.failure(e.message ?? 'Restauration SAF refusée.');
    } catch (e) {
      debugPrint('TreeBrowserService.restoreDocuments: $e');
      return TreeRestoreResult.failure('Restauration impossible : $e');
    }
  }
}
