import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'config.dart';
import 'download_records.dart';
import 'models.dart';
import 'offline_mode.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'version_compare.dart';
import 'widgets.dart';

/// Comparateur de deux releases. Toutes les valeurs proviennent soit de
/// l'API GitHub lue par [UpdateService], soit des téléchargements réellement
/// enregistrés localement. Aucune donnée n'est fabriquée pour remplir un champ.
class VersionCompareScreen extends StatefulWidget {
  const VersionCompareScreen({super.key});

  @override
  State<VersionCompareScreen> createState() => _VersionCompareScreenState();
}

class _VersionCompareScreenState extends State<VersionCompareScreen> {
  ReleaseSnapshot? _left;
  ReleaseSnapshot? _right;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool explicit = false}) async {
    final offline = OfflineModeSettings.enabled.value;
    if (offline && !explicit) {
      if (!mounted) return;
      setState(() {
        _left = null;
        _right = null;
        _message =
            'Mode hors ligne forcé : aucune lecture réseau automatique. '
            'Seules les versions installée et téléchargée localement sont '
            'affichées.';
      });
      // Les sources locales restent lisibles sans réseau.
      await _loadLocalOnly();
      return;
    }
    if (offline && explicit) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Mode hors ligne forcé'),
          content: const Text(
            'Une lecture HTTPS de l’API GitHub va être effectuée. '
            'Aucun téléchargement automatique.',
            style: TextStyle(fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ANNULER'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('VÉRIFIER QUAND MÊME'),
            ),
          ],
        ),
      );
      if (accepted != true) return;
    }
    final results = await Future.wait([
      UpdateService.checkLatest(
        android: defaultTargetPlatform == TargetPlatform.android,
        explicit: explicit,
      ),
      DownloadRecordStore.load(),
      StatsService.getAppInfo(),
    ]);
    if (!mounted) return;
    final release = results[0] as ReleaseInfo?;
    final records = results[1] as List<DownloadRecord>;
    final info = results[2] as Map<String, dynamic>;

    final installed = ReleaseSnapshot(
      version: (info['versionName'] as String?)?.trim().isNotEmpty == true
          ? (info['versionName'] as String).trim()
          : AppConfig.version,
      notes: 'Version installée sur cet appareil',
      sizeBytes: 0,
      sha256: '',
      source: 'Application installée',
    );
    final left = release == null ? installed : ReleaseSnapshot.fromRelease(release);
    ReleaseSnapshot? right;
    for (final record in records) {
      if (record.version == left.version) continue;
      right = ReleaseSnapshot(
        version: record.version,
        notes: 'APK téléchargé localement',
        sizeBytes: record.bytes,
        sha256: record.sha256,
        source: 'Téléchargement local',
      );
      break;
    }
    setState(() {
      _left = left;
      _right = right ?? installed;
      _message = release == null
          ? 'Aucune release GitHub récente lue : comparaison entre la version '
              'installée et un téléchargement local si disponible.'
          : 'Release GitHub lue et comparée à la version installée.';
    });
  }

  /// Comparaison strictement locale, utilisée en mode hors ligne.
  Future<void> _loadLocalOnly() async {
    final results = await Future.wait([
      DownloadRecordStore.load(),
      StatsService.getAppInfo(),
    ]);
    if (!mounted) return;
    final records = results[0] as List<DownloadRecord>;
    final info = results[1] as Map<String, dynamic>;
    final installed = ReleaseSnapshot(
      version: (info['versionName'] as String?)?.trim().isNotEmpty == true
          ? (info['versionName'] as String).trim()
          : AppConfig.version,
      notes: 'Version installée sur cet appareil',
      sizeBytes: 0,
      sha256: '',
      source: 'Application installée',
    );
    ReleaseSnapshot? local;
    for (final record in records) {
      if (record.version == installed.version) continue;
      local = ReleaseSnapshot(
        version: record.version,
        notes: 'APK téléchargé localement',
        sizeBytes: record.bytes,
        sha256: record.sha256,
        source: 'Téléchargement local',
      );
      break;
    }
    setState(() {
      _left = installed;
      _right = local;
      _message = 'Mode hors ligne forcé : comparaison locale uniquement.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final left = _left;
    final right = _right;
    final rows = left == null || right == null
        ? <VersionComparisonRow>[]
        : compareReleases(left, right);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comparateur de versions'),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: OfflineModeSettings.enabled,
            builder: (context, offline, _) => offline
                ? AccessibleIconButton(
                    icon: Icons.wifi_off,
                    label: 'Vérifier explicitement malgré le mode hors ligne',
                    tooltip:
                        'Afficher l’avertissement puis lire l’API une fois',
                    onPressed: () => _load(explicit: true),
                  )
                : const SizedBox.shrink(),
          ),
          AccessibleIconButton(
            icon: Icons.refresh,
            label: 'Relire les versions disponibles',
            tooltip: 'Relire les versions disponibles',
            onPressed: _load,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Sources réelles',
            icon: Icons.source,
            child: Text(
              _message.isEmpty ? 'Lecture des versions…' : _message,
              style: const TextStyle(fontSize: 12),
            ),
          ),
          if (rows.isEmpty)
            const SectionCard(
              title: 'Aucune donnée',
              icon: Icons.info_outline,
              child: Text(
                'Aucune version exploitable n’est disponible : aucune valeur '
                'n’est inventée.',
                style: TextStyle(fontSize: 12),
              ),
            )
          else
            SectionCard(
              title: '${left!.version}  ↔  ${right!.version}',
              icon: Icons.compare_arrows,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final row in rows) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 86,
                          child: Text(
                            row.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary(context),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            row.left,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            row.right,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}
