import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'config.dart';
import 'download_records.dart';
import 'gpg_card.dart';
import 'i18n.dart';
import 'models.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Entrée d'historique issue d'une source réellement observée : fichier APK
/// présent dans Téléchargements, trace locale vérifiée, ou version signalée
/// par le système. Aucune ligne n'est inventée.
@immutable
class VersionEntry {
  const VersionEntry({
    required this.version,
    required this.path,
    required this.bytes,
    required this.sha256,
    required this.at,
    required this.state,
    required this.source,
  });

  final String version;
  final String path;
  final int bytes;
  final String sha256;
  final DateTime? at;
  final String state;
  final String source;

  bool get hasFile => path.isNotEmpty;

  String? get releaseUrl {
    if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(version)) return null;
    return AppConfig.releaseUrl(version);
  }
}

Future<String> _hashApkFile(String path) async {
  final digest = await sha256.bind(File(path).openRead()).first;
  return digest.toString();
}

/// Reconciliation entre les traces SharedPreferences et le contenu réel du
/// dossier `Téléchargements/The Golden Clean`. Le hachage est déporté dans un
/// isolate : le thread UI reste disponible pendant la lecture des fichiers.
class VersionHistoryService {
  VersionHistoryService._();

  static const String folderName = 'The Golden Clean';
  static const int maxVisibleEntries = 40;
  static const Duration hashTimeout = Duration(seconds: 30);

  /// Extrait une version uniquement depuis un nom de fichier, jamais depuis
  /// une chaîne réseau ou un chemin non vérifié.
  static String? versionFromFileName(String name) {
    final match = RegExp(r'(\d+\.\d+\.\d+(?:\+\d+)?)').firstMatch(name);
    if (match == null) return null;
    final raw = match.group(1) ?? '';
    return RegExp(r'^\d+\.\d+\.\d+(?:\+\d+)?$').hasMatch(raw) ? raw : null;
  }

  static Future<List<VersionEntry>> load() async {
    final records = await DownloadRecordStore.load();
    final byPath = <String, DownloadRecord>{
      for (final record in records) record.path: record,
    };
    final entries = <VersionEntry>[];
    final seenPaths = <String>{};

    final base = await StatsService.getDownloadsDirectory();
    final folder = Directory('$base${Platform.pathSeparator}$folderName');
    if (await folder.exists()) {
      final files = <File>[];
      await for (final entity in folder.list()) {
        if (entity is File && entity.path.toLowerCase().endsWith('.apk')) {
          files.add(entity);
        }
      }
      for (final file in files.take(maxVisibleEntries)) {
        final record = byPath[file.path];
        final name = file.uri.pathSegments.isEmpty
            ? ''
            : file.uri.pathSegments.last;
        final version = versionFromFileName(name) ?? record?.version ?? '';
        try {
          final stat = await file.stat();
          final sha = await compute(_hashApkFile, file.path).timeout(hashTimeout);
          var state = 'APK présent · SHA-256 recalculé';
          if (record != null && record.sha256.toLowerCase() != sha.toLowerCase()) {
            state = 'APK présent mais modifié depuis le téléchargement';
          }
          entries.add(VersionEntry(
            version: version,
            path: file.path,
            bytes: stat.size,
            sha256: sha,
            at: stat.modified,
            state: state,
            source: 'fichier réel',
          ));
        } catch (e) {
          debugPrint('VersionHistoryService.load: lecture ${file.path}: $e');
          entries.add(VersionEntry(
            version: version,
            path: file.path,
            bytes: 0,
            sha256: '',
            at: null,
            state: 'Lecture du fichier impossible',
            source: 'fichier réel',
          ));
        }
        seenPaths.add(file.path);
      }
    }

    for (final record in records) {
      if (seenPaths.contains(record.path)) continue;
      final exists = await File(record.path).exists();
      entries.add(VersionEntry(
        version: record.version,
        path: record.path,
        bytes: record.bytes,
        sha256: record.sha256,
        at: record.downloadedAt,
        state: exists
            ? 'Trace locale conservée · fichier hors du dossier analyse'
            : 'Fichier absent aujourd’hui (trace locale conservée)',
        source: 'préférences locales',
      ));
    }

    final systemLines = await StatsService.getVersionHistory();
    for (final line in systemLines.take(20)) {
      final parts = line.split('|');
      if (parts.length < 2) continue;
      final version = parts.last.trim();
      if (version.isEmpty) continue;
      entries.add(VersionEntry(
        version: version,
        path: '',
        bytes: 0,
        sha256: '',
        at: DateTime.tryParse(parts.first.trim()),
        state: 'Version installée (signalée par l’application)',
        source: 'système local',
      ));
    }

    entries.sort((a, b) {
      final aTime = a.at?.millisecondsSinceEpoch ?? 0;
      final bTime = b.at?.millisecondsSinceEpoch ?? 0;
      return bTime.compareTo(aTime);
    });
    return entries.take(maxVisibleEntries).toList(growable: false);
  }
}

/// Écran d'historique. Les données sont chargées avant la navigation : aucune
/// carte n'apparaît ni ne change de hauteur après le premier frame.
class VersionHistoryScreen extends StatefulWidget {
  const VersionHistoryScreen({super.key, required this.initialEntries});

  final List<VersionEntry> initialEntries;

  @override
  State<VersionHistoryScreen> createState() => _VersionHistoryScreenState();
}

class _VersionHistoryScreenState extends State<VersionHistoryScreen> {
  late List<VersionEntry> _entries;
  bool _busy = false;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _entries = List<VersionEntry>.from(widget.initialEntries);
  }

  Future<void> _refresh() async {
    if (_busy) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _message = 'Relecture du dossier et des traces locales…';
    });
    try {
      final entries = await VersionHistoryService.load();
      if (!mounted) return;
      setState(() {
        _entries = entries;
        _busy = false;
        _message = entries.isEmpty
            ? 'Aucune trace de version trouvée.'
            : '${entries.length} entrée(s) lue(s) sur l’appareil.';
      });
    } catch (e) {
      debugPrint('VersionHistoryScreen._refresh: $e');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'Lecture impossible : $e';
      });
    }
  }

  Future<void> _openApk(VersionEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ouvrir cet APK ?'),
        content: Text(
          '${entry.path}\n\nAndroid affichera sa confirmation '
          'd’installation. Aucune installation silencieuse n’est effectuée.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ANNULER'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('OUVRIR'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final ok = await StatsService.installApk(entry.path);
    if (!context.mounted) return;
    if (!ok) {
      setState(() => _message = 'Ouverture impossible : fichier absent ou '
          'Intent Android refusé.');
    }
  }

  Future<void> _openRelease(VersionEntry entry) async {
    final url = entry.releaseUrl;
    if (url == null) return;
    final ok = await StatsService.openUrl(url);
    if (!context.mounted) return;
    if (!ok) {
      setState(() => _message = 'Ouverture impossible ici : $url');
    }
  }

  Widget _emptyState() => SizedBox(
        height: 220,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.inventory_2_outlined, size: 40),
              const SizedBox(height: 10),
              const Text(
                'Aucune version téléchargée ni installée enregistrée.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              AccessibleButton(
                label: tr('RÉESSAYER'),
                icon: Icons.refresh,
                filled: false,
                tooltip: 'Relire le dossier Téléchargements/The Golden Clean',
                onPressed: _busy ? null : _refresh,
              ),
            ],
          ),
        ),
      );

  Widget _entryTile(VersionEntry entry) {
    return SizedBox(
      height: 136,
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 4),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                entry.version.isEmpty ? 'Version inconnue' : 'v${entry.version}',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              Text(
                entry.state,
                style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
              ),
              Text(
                '${entry.at == null ? 'date inconnue' : entry.at!.toIso8601String()} · '
                '${entry.bytes > 0 ? formatBytes(entry.bytes) : 'taille inconnue'} · '
                '${entry.source}',
                style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
              ),
              Text(
                entry.path.isEmpty ? 'aucun fichier local' : entry.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
              ),
              if (entry.sha256.isNotEmpty)
                Text(
                  'SHA-256 : ${entry.sha256}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10, color: AppColors.muted(context)),
                ),
              const Spacer(),
              Row(
                children: [
                  if (entry.hasFile)
                    AccessibleButton(
                      label: tr('OUVRIR L’APK'),
                      icon: Icons.open_in_new,
                      filled: false,
                      tooltip: 'Ouvrir le fichier APK avec confirmation Android',
                      onPressed: _busy ? null : () => _openApk(entry),
                    ),
                  const SizedBox(width: 8),
                  if (entry.releaseUrl != null)
                    AccessibleButton(
                      label: tr('VOIR LA RELEASE'),
                      icon: Icons.public,
                      filled: false,
                      tooltip: 'Ouvrir la page GitHub de la version ${entry.version}',
                      onPressed: _busy ? null : () => _openRelease(entry),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Historique des versions')),
        actions: [
          AccessibleIconButton(
            icon: Icons.refresh,
            label: tr('Relire les versions présentes'),
            onPressed: _busy ? null : _refresh,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SectionCard(
              title: tr('Versions réellement présentes'),
              icon: Icons.history,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Lecture de Téléchargements/The Golden Clean, des traces '
                    'locales et de la version signalée par l’application. '
                    'Aucune version n’est supposée ni téléchargée ici.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  AccessibleButton(
                    label: tr('RECHARGER'),
                    icon: Icons.refresh,
                    filled: false,
                    tooltip: 'Relire les fichiers et traces locales',
                    onPressed: _busy ? null : _refresh,
                  ),
                ],
              ),
            ),
            if (_message.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(_message, style: const TextStyle(fontSize: 12)),
            ],
            const SizedBox(height: 12),
            const GpgSignatureCard(),
            const SizedBox(height: 12),
            if (_entries.isEmpty)
              _emptyState()
            else
              for (final entry in _entries) _entryTile(entry),
          ],
        ),
      ),
    );
  }
}
