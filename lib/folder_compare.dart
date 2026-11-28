import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'i18n.dart';
import 'models.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

const String kFolderCompareChannel = 'com.youssef.tuto14/folder-compare';
const int kFolderCompareLimit = 2000;

class ComparePick {
  final String uri;
  final String name;
  final bool persisted;

  const ComparePick({
    required this.uri,
    required this.name,
    required this.persisted,
  });

  static ComparePick? tryFromMap(Map<dynamic, dynamic>? map) {
    final uri = map?['uri'];
    if (uri is! String || uri.isEmpty) return null;
    return ComparePick(
      uri: uri,
      name: (map?['name'] as String?) ?? uri,
      persisted: map?['persisted'] == true,
    );
  }
}

class CompareFile {
  final String uri;
  final String name;
  final int size;
  final int modified;
  final String reason;
  final String? rightUri;
  final int? rightSize;
  final String hash;
  final bool hashChecked;

  const CompareFile({
    required this.uri,
    required this.name,
    required this.size,
    required this.modified,
    required this.reason,
    this.rightUri,
    this.rightSize,
    this.hash = '',
    this.hashChecked = false,
  });

  static CompareFile fromMap(Map<dynamic, dynamic> map) => CompareFile(
        uri: (map['uri'] as String?) ?? '',
        name: (map['name'] as String?) ?? '',
        size: (map['size'] as num?)?.toInt() ?? 0,
        modified: (map['modified'] as num?)?.toInt() ?? 0,
        reason: (map['reason'] as String?) ?? '',
        rightUri: map['rightUri'] as String?,
        rightSize: (map['rightSize'] as num?)?.toInt(),
        hash: (map['hash'] as String?) ?? '',
        hashChecked: map['hashChecked'] == true,
      );
}

class CompareResult {
  final List<CompareFile> onlyLeft;
  final List<CompareFile> onlyRight;
  final List<CompareFile> different;
  final List<CompareFile> identical;
  final int leftScanned;
  final int rightScanned;
  final bool leftTruncated;
  final bool rightTruncated;
  final int hashesComputed;
  final String? error;

  const CompareResult({
    required this.onlyLeft,
    required this.onlyRight,
    required this.different,
    required this.identical,
    required this.leftScanned,
    required this.rightScanned,
    required this.leftTruncated,
    required this.rightTruncated,
    required this.hashesComputed,
    required this.error,
  });

  factory CompareResult.fromMap(Map<dynamic, dynamic> map) {
    List<CompareFile> parse(String key) =>
        (map[key] as List?)?.whereType<Map<dynamic, dynamic>>()
                .map(CompareFile.fromMap)
                .toList() ??
            <CompareFile>[];
    return CompareResult(
      onlyLeft: parse('onlyLeft'),
      onlyRight: parse('onlyRight'),
      different: parse('different'),
      identical: parse('identical'),
      leftScanned: (map['leftScanned'] as num?)?.toInt() ?? 0,
      rightScanned: (map['rightScanned'] as num?)?.toInt() ?? 0,
      leftTruncated: map['leftTruncated'] == true,
      rightTruncated: map['rightTruncated'] == true,
      hashesComputed: (map['hashesComputed'] as num?)?.toInt() ?? 0,
      error: (map['error'] as String?)?.trim().isEmpty ?? true
          ? null
          : map['error'] as String,
    );
  }
}

/// Pont Dart du plugin SAF dédié. Aucun canal existant n'est réutilisé.
class FolderCompareService {
  FolderCompareService._();

  static const MethodChannel _channel = MethodChannel(kFolderCompareChannel);

  static Future<ComparePick?> pickTree(String side) async {
    try {
      return ComparePick.tryFromMap(
        await _channel.invokeMapMethod<dynamic, dynamic>('pickCompareTree', {'side': side}),
      );
    } on PlatformException catch (e) {
      throw PlatformException(
        code: e.code,
        message: e.message ?? 'Sélection SAF impossible.',
      );
    }
  }

  static Future<Map<dynamic, dynamic>> scanChunk(String side, {int limit = 60}) async {
    try {
      return await _channel.invokeMapMethod<dynamic, dynamic>(
            'scanCompareChunk',
            {'side': side, 'limit': limit},
          ) ??
          <dynamic, dynamic>{};
    } catch (e) {
      return <dynamic, dynamic>{'error': 'Lecture SAF impossible : $e', 'done': true};
    }
  }

  static Future<bool> clear(String? side) async {
    try {
      return await _channel.invokeMethod<bool>('clearCompare', {'side': side}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Relit un dossier déjà choisi sans perdre les permissions SAF.
  static Future<bool> resetScan(String side) async {
    try {
      return await _channel.invokeMethod<bool>('resetCompareScan', {'side': side}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<CompareResult> compare() async {
    try {
      return CompareResult.fromMap(
        await _channel.invokeMapMethod<dynamic, dynamic>('compareResults') ??
            <dynamic, dynamic>{},
      );
    } catch (e) {
      return CompareResult(
        onlyLeft: const [],
        onlyRight: const [],
        different: const [],
        identical: const [],
        leftScanned: 0,
        rightScanned: 0,
        leftTruncated: false,
        rightTruncated: false,
        hashesComputed: 0,
        error: 'Comparaison impossible : $e',
      );
    }
  }

  static Future<Map<dynamic, dynamic>> delete(List<String> uris) async {
    try {
      return await _channel.invokeMapMethod<dynamic, dynamic>(
            'deleteCompareDocuments',
            {'uris': uris},
          ) ??
          <dynamic, dynamic>{};
    } catch (e) {
      return {
        'count': 0,
        'freedBytes': 0,
        'skipped': uris.length,
        'trashed': 0,
        'deleted': 0,
        'failed': <dynamic>[],
        'error': 'Suppression SAF impossible : $e',
      };
    }
  }
}

/// Écran de comparaison. Deux sélections SAF explicites, lecture seule,
/// listes réelles, suppression uniquement après résumé exact et confirmation.
class FolderCompareScreen extends StatefulWidget {
  const FolderCompareScreen({super.key});

  @override
  State<FolderCompareScreen> createState() => _FolderCompareScreenState();
}

class _FolderCompareScreenState extends State<FolderCompareScreen> {
  ComparePick? _left;
  ComparePick? _right;
  CompareResult? _result;
  final Set<String> _selected = <String>{};
  List<String> _whitelist = <String>[];
  bool _busy = false;
  bool _cancel = false;
  String _progress = '';
  String _message = '';

  @override
  void initState() {
    super.initState();
    _loadWhitelist();
  }

  Future<void> _loadWhitelist() async {
    final entries = await StatsService.getWhitelist();
    if (!mounted) return;
    setState(() => _whitelist = entries);
  }

  bool _excluded(CompareFile file) {
    final needle = file.uri.toLowerCase();
    final name = file.name.toLowerCase();
    return _whitelist.any((entry) {
      final value = entry.trim().toLowerCase();
      if (value.isEmpty) return false;
      return needle.contains(value) || name == value || name.endsWith(value);
    });
  }

  List<CompareFile> _visible(List<CompareFile> files) =>
      files.where((file) => !_excluded(file)).toList();

  Future<void> _pick(String side) async {
    HapticSettings.tap();
    await FolderCompareService.clear(side);
    try {
      final pick = await FolderCompareService.pickTree(side);
      if (!mounted) return;
      setState(() {
        if (side == 'left') {
          _left = pick;
        } else {
          _right = pick;
        }
        _result = null;
        _selected.clear();
        _message = pick == null
            ? 'Sélection annulée : aucun dossier ${
                side == 'left' ? 'gauche' : 'droit'
              } choisi.'
            : 'Dossier ${side == 'left' ? 'gauche' : 'droit'} choisi : ${pick.name}'
                '${pick.persisted ? '' : ' (accès non persistant après redémarrage)'}.';
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Sélection impossible : ${e.message}');
    }
  }

  Future<void> _scanSide(String side) async {
    var offset = 0;
    while (!_cancel) {
      final chunk = await FolderCompareService.scanChunk(side, limit: 60);
      if (!mounted) return;
      final error = chunk['error'];
      if (error is String && error.isNotEmpty) {
        setState(() {
          _busy = false;
          _message = error;
        });
        return;
      }
      offset = (chunk['scanned'] as num?)?.toInt() ?? offset;
      setState(() {
        _progress = '${side == 'left' ? 'Gauche' : 'Droite'} : $offset fichier(s) '
            'examiné(s), limite $kFolderCompareLimit par dossier.';
      });
      if (chunk['done'] == true) return;
      // File d'attente vidée mais page partielle : on revient chercher la suite.
      final items = (chunk['items'] as List?)?.length ?? 0;
      if (items == 0) return;
    }
  }

  Future<void> _compare() async {
    if (_left == null || _right == null) {
      setState(() => _message = 'Choisis les deux dossiers SAF avant de comparer.');
      return;
    }
    setState(() {
      _busy = true;
      _cancel = false;
      _result = null;
      _selected.clear();
      _message = '';
      _progress = 'Analyse en lecture seule des deux dossiers…';
    });
    // On relit les deux dossiers depuis la racine sans effacer les URI SAF.
    await FolderCompareService.resetScan('left');
    await FolderCompareService.resetScan('right');
    await _scanSide('left');
    if (_cancel) {
      _finishCancel();
      return;
    }
    await _scanSide('right');
    if (_cancel) {
      _finishCancel();
      return;
    }
    final result = await FolderCompareService.compare();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _progress = '';
      _result = result;
      _pruneSelection();
      if (result.error != null) {
        _message = result.error!;
      } else {
        _message = '${result.leftScanned} fichier(s) à gauche, '
            '${result.rightScanned} à droite · '
            '${result.hashesComputed} hash(s) calculé(s) pour tailles égales.';
        if (result.leftTruncated || result.rightTruncated) {
          _message += ' Limite de $kFolderCompareLimit fichiers atteinte : '
              'résultat partiel.';
        }
      }
    });
  }

  void _finishCancel() {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _cancel = false;
      _progress = '';
      _message = 'Analyse annulée : aucun fichier modifié.';
    });
  }

  void _pruneSelection() {
    final result = _result;
    if (result == null) {
      _selected.clear();
      return;
    }
    final allowed = <String>{
      for (final file in [
        ...result.onlyLeft,
        ...result.onlyRight,
        ...result.different,
      ])
        file.uri,
    };
    _selected.removeWhere((uri) => !allowed.contains(uri) || _excluded(
          [...result.onlyLeft, ...result.onlyRight, ...result.different]
              .firstWhere((file) => file.uri == uri, orElse: () => const CompareFile(
                    uri: '', name: '', size: 0, modified: 0, reason: '',
                  )),
        ));
  }

  Map<String, CompareFile> get _allFiles {
    final result = _result;
    if (result == null) return <String, CompareFile>{};
    return <String, CompareFile>{
      for (final file in [
        ...result.onlyLeft,
        ...result.onlyRight,
        ...result.different,
        ...result.identical,
      ])
        file.uri: file,
    };
  }

  Future<void> _deleteSelected() async {
    final uris = _selected.toList();
    if (uris.isEmpty) {
      setState(() => _message = 'Sélectionne au moins un fichier.');
      return;
    }
    final files = _allFiles;
    final bytes = uris.fold<int>(
      0,
      (sum, uri) => sum + (files[uri]?.size ?? 0),
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer la suppression'),
        content: Text(
          '${uris.length} fichier(s) sélectionné(s) dans les dossiers SAF, '
          'soit ${formatBytes(bytes)} exactement.\n\n'
          'Seuls ces fichiers seront concernés. Android placera le fichier '
          'dans la corbeille du fournisseur SAF si elle existe ; sinon la '
          'suppression définitive sera tentée et le résultat sera indiqué '
          'précisément. La whitelist est exclue de la sélection.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ANNULER'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('SUPPRIMER'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _message = 'Suppression SAF de ${uris.length} fichier(s)…';
    });
    final result = await FolderCompareService.delete(uris);
    if (!mounted) return;
    final count = (result['count'] as num?)?.toInt() ?? 0;
    final trashed = (result['trashed'] as num?)?.toInt() ?? 0;
    final deleted = (result['deleted'] as num?)?.toInt() ?? 0;
    final skipped = (result['skipped'] as num?)?.toInt() ?? 0;
    final error = result['error'];
    setState(() {
      _busy = false;
      _selected.clear();
      _message = error is String && error.isNotEmpty
          ? error
          : '$count fichier(s) traité(s) : $trashed dans la corbeille SAF, '
              '$deleted supprimé(s) définitivement, $skipped ignoré(s). '
              'Aucune action hors des dossiers choisis.';
    });
    await _compare();
  }

  Widget _fileTile(CompareFile file) {
    final excluded = _excluded(file);
    return AccessibleCheckboxTile(
      value: _selected.contains(file.uri) && !excluded,
      onChanged: excluded
          ? null
          : (checked) => setState(() {
              if (checked == true) {
                _selected.add(file.uri);
              } else {
                _selected.remove(file.uri);
              }
            }),
      title: file.name,
      subtitle: excluded
          ? 'Whitelist · ${formatBytes(file.size)} · exclu'
          : '${formatBytes(file.size)} · ${file.reason}',
      icon: Icons.insert_drive_file,
    );
  }

  Widget _group(String title, List<CompareFile> files) {
    final visible = _visible(files);
    return SectionCard(
      title: '$title (${visible.length}/${files.length})',
      icon: title == tr('Identiques') ? Icons.check_circle : Icons.folder_open,
      child: visible.isEmpty
          ? Text(
              'Aucun fichier dans cette liste.',
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: visible.map(_fileTile).toList(),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Comparateur de dossiers'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: tr('Comparateur de dossiers'),
            icon: Icons.compare_arrows,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Android interdit l’accès arbitraire aux dossiers. Choisis '
                      'deux dossiers avec le sélecteur Android (SAF) : la lecture '
                      'est en lecture seule, limitée à 2000 fichiers par dossier, '
                      'annulable. Aucune suppression sans résumé exact.'),
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                Text(
                  'Gauche : ${_left?.name ?? 'non choisi'}',
                  style: const TextStyle(fontSize: 13),
                ),
                AccessibleButton(
                  label: tr('CHOISIR LE DOSSIER GAUCHE'),
                  icon: Icons.folder_open,
                  filled: false,
                  tooltip: 'Ouvrir le sélecteur Android pour le dossier gauche',
                  onPressed: _busy ? null : () => _pick('left'),
                ),
                const SizedBox(height: 8),
                Text(
                  'Droite : ${_right?.name ?? 'non choisi'}',
                  style: const TextStyle(fontSize: 13),
                ),
                AccessibleButton(
                  label: tr('CHOISIR LE DOSSIER DROIT'),
                  icon: Icons.folder_open,
                  filled: false,
                  tooltip: 'Ouvrir le sélecteur Android pour le dossier droit',
                  onPressed: _busy ? null : () => _pick('right'),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AccessibleButton(
                      label: tr('COMPARER'),
                      icon: Icons.compare,
                      tooltip: 'Lire les deux dossiers puis afficher les différences',
                      onPressed: _busy ? null : _compare,
                    ),
                    AccessibleButton(
                      label: tr('ANNULER L’ANALYSE'),
                      icon: Icons.stop_circle,
                      filled: false,
                      tooltip: 'Arrêter la lecture en cours sans modifier les fichiers',
                      onPressed: _busy ? () => _cancel = true : null,
                    ),
                  ],
                ),
                if (_progress.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_progress, style: const TextStyle(fontSize: 12)),
                ],
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_message, style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
          ),
          if (result != null) ...[
            const SizedBox(height: 14),
            _group(tr('Seulement à gauche'), result.onlyLeft),
            const SizedBox(height: 14),
            _group(tr('Seulement à droite'), result.onlyRight),
            const SizedBox(height: 14),
            _group(tr('Différents'), result.different),
            const SizedBox(height: 14),
            _group(tr('Identiques'), result.identical),
            const SizedBox(height: 14),
            SectionCard(
              title: tr('Actions sur la sélection'),
              icon: Icons.delete_sweep,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${_selected.length} fichier(s) sélectionné(s)',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  AccessibleButton(
                    label: tr('SUPPRIMER LA SÉLECTION'),
                    icon: Icons.delete_forever,
                    destructive: true,
                    tooltip: 'Résumé exact puis confirmation avant suppression SAF',
                    onPressed: _busy || _selected.isEmpty ? null : _deleteSelected,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
