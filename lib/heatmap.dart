import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'i18n.dart';
import 'models.dart';
import 'services.dart';
import 'tree_browser.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Nombre maximal de dossiers dessinés : limite stricte, aucune dérive visuelle.
const int kHeatmapMaxTiles = 12;

/// Une tuile de la carte thermique. Toutes les valeurs sont réelles.
@immutable
class HeatTile {
  const HeatTile({
    required this.id,
    required this.name,
    required this.bytes,
    required this.files,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final String id;
  final String name;
  final int bytes;
  final int files;
  final double x;
  final double y;
  final double width;
  final double height;
}

/// Treemap déterministe en bandes : chaque tuile est proportionnelle aux
/// octets réellement mesurés. Aucune valeur n'est complétée ni estimée.
List<HeatTile> buildHeatmapTiles(
  List<TreeFolderSize> folders, {
  required double width,
  required double height,
  int maxTiles = kHeatmapMaxTiles,
}) {
  if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
    return const <HeatTile>[];
  }
  final limit = maxTiles.clamp(1, kHeatmapMaxTiles);
  final sorted = folders.where((folder) => folder.bytes > 0).toList()
    ..sort((a, b) => b.bytes.compareTo(a.bytes));
  final chosen = sorted.take(limit).toList(growable: false);
  if (chosen.isEmpty) return const <HeatTile>[];
  final total = chosen.fold<int>(0, (sum, folder) => sum + folder.bytes);
  if (total <= 0) return const <HeatTile>[];

  final columns = math.max(
    1,
    math.min(chosen.length, math.sqrt(chosen.length).ceil()),
  );
  final tiles = <HeatTile>[];
  var offset = 0;
  var top = 0.0;
  while (offset < chosen.length) {
    final end = math.min(offset + columns, chosen.length);
    final row = chosen.sublist(offset, end);
    final rowBytes = row.fold<int>(0, (sum, folder) => sum + folder.bytes);
    final rowHeight = height * rowBytes / total;
    var left = 0.0;
    for (final folder in row) {
      final tileWidth = width * folder.bytes / rowBytes;
      tiles.add(
        HeatTile(
          id: folder.id,
          name: folder.name,
          bytes: folder.bytes,
          files: folder.files,
          x: left,
          y: top,
          width: tileWidth,
          height: rowHeight,
        ),
      );
      left += tileWidth;
    }
    top += rowHeight;
    offset = end;
  }
  return List<HeatTile>.unmodifiable(tiles);
}

/// Somme réelle des tuiles affichées, pour un résumé exact.
int heatmapTotalBytes(List<HeatTile> tiles) =>
    tiles.fold<int>(0, (sum, tile) => sum + tile.bytes);

class _HeatmapPainter extends CustomPainter {
  const _HeatmapPainter({
    required this.tiles,
    required this.accent,
    required this.lowInk,
  });

  final List<HeatTile> tiles;
  final Color accent;
  final bool lowInk;

  @override
  void paint(Canvas canvas, Size size) {
    final maxBytes = tiles.fold<int>(
      0,
      (maxValue, tile) => math.max(maxValue, tile.bytes),
    );
    if (maxBytes <= 0) return;
    for (var index = 0; index < tiles.length; index++) {
      final tile = tiles[index];
      final intensity = tile.bytes / maxBytes;
      final paint = Paint()
        ..color = Color.lerp(
              accent.withAlpha(lowInk ? 255 : 70),
              accent,
              0.25 + 0.75 * intensity,
            ) ??
            accent
        ..style = PaintingStyle.fill;
      final rect = Rect.fromLTWH(
        tile.x,
        tile.y,
        math.max(0.0, tile.width - 2),
        math.max(0.0, tile.height - 2),
      );
      if (rect.width <= 0 || rect.height <= 0) continue;
      canvas.drawRect(rect, paint);
      if (!lowInk) {
        canvas.drawRect(
          rect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = accent.withAlpha(160),
        );
      }
      if (rect.width < 72 || rect.height < 34) continue;
      final text = TextPainter(
        text: TextSpan(
          text: '${tile.name}\n${formatBytes(tile.bytes)}',
          style: TextStyle(
            fontSize: 11,
            color: Colors.white,
            fontWeight: FontWeight.w700,
            shadows: lowInk
                ? null
                : const <Shadow>[
                    Shadow(offset: Offset(1, 1), color: Colors.black54),
                  ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: rect.width - 12);
      if (text.height + 8 <= rect.height) {
        text.paint(canvas, Offset(rect.left + 6, rect.top + 5));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HeatmapPainter oldDelegate) =>
      oldDelegate.tiles != tiles ||
      oldDelegate.accent != accent ||
      oldDelegate.lowInk != lowInk;
}

/// Carte dessinée en Dart pur. Aucun geste de suppression n'est exposé.
class HeatmapView extends StatelessWidget {
  final List<TreeFolderSize> folders;
  final Color accent;
  final double height;

  const HeatmapView({
    super.key,
    required this.folders,
    required this.accent,
    this.height = 320,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final tiles = buildHeatmapTiles(
          folders,
          width: constraints.maxWidth.isFinite ? constraints.maxWidth : 320,
          height: height,
        );
        final label = tiles.isEmpty
            ? 'Aucune taille réelle à afficher.'
            : 'Carte thermique : ${tiles.length} dossier(s), '
                '${formatBytes(heatmapTotalBytes(tiles))} mesurés sur l’appareil';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: label,
              child: Tooltip(
                message: label,
                child: SizedBox(
                  height: height,
                  child: CustomPaint(
                    painter: _HeatmapPainter(
                      tiles: tiles,
                      accent: accent,
                      lowInk: AppColors.lowInk(context),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // Détails accessibles : la couleur seule ne porte jamais l'info.
            for (final tile in tiles)
              Semantics(
                label: '${tile.name}, ${formatBytes(tile.bytes)}, '
                    '${tile.files} fichier(s)',
                child: Tooltip(
                  message: '${tile.name} · ${formatBytes(tile.bytes)}',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '${tile.name} · ${formatBytes(tile.bytes)} · '
                      '${tile.files} fichier(s)',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.muted(context),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Écran carte thermique : calcul hors UI, progression réelle et annulation.
class HeatmapScreen extends StatefulWidget {
  const HeatmapScreen({super.key});

  @override
  State<HeatmapScreen> createState() => _HeatmapScreenState();
}

class _HeatmapScreenState extends State<HeatmapScreen> {
  StreamSubscription<TreeProgress>? _progressSubscription;
  TreePick? _pick;
  TreeSizeResult? _result;
  List<String> _whitelist = const <String>[];
  int _progressDone = 0;
  bool _scanning = false;
  bool _picking = false;
  String? _error;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _progressSubscription = TreeBrowserService.progress.listen((event) {
      if (!mounted) return;
      setState(() => _progressDone = event.done);
    });
    _loadWhitelist();
  }

  @override
  void dispose() {
    _progressSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadWhitelist() async {
    try {
      final paths = await StatsService.getWhitelist();
      if (!mounted) return;
      setState(() => _whitelist = paths);
    } catch (e) {
      debugPrint('HeatmapScreen whitelist: $e');
    }
  }

  Future<void> _pickFolder() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _error = null;
      _message = '';
    });
    try {
      final pick = await TreeBrowserService.pickTree();
      if (!mounted) return;
      setState(() {
        _pick = pick;
        _result = null;
        _picking = false;
        _message = pick == null
            ? 'Sélection SAF annulée.'
            : 'Dossier choisi : ${pick.name}. '
                '${pick.persisted ? 'Accès conservé par Android.' : 'Accès valable pour cette session uniquement.'}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = 'Sélection SAF impossible : $e';
      });
    }
  }

  Future<void> _scan() async {
    if (_scanning || _pick == null) return;
    setState(() {
      _scanning = true;
      _progressDone = 0;
      _error = null;
      _message = '';
    });
    final result = await TreeBrowserService.scanSizes(limit: kHeatmapMaxTiles);
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _result = result;
      _message = result.cancelled
          ? 'Calcul annulé : ${result.scanned} document(s) examiné(s) avant arrêt.'
          : !result.ok
              ? result.error ?? 'Calcul impossible.'
              : '${result.scanned} document(s) examiné(s) · '
                  '${result.items.length} dossier(s) affiché(s)'
                  '${result.truncated ? ' · limite de lecture atteinte' : ''}'
                  '${result.skipped > 0 ? ' · ${result.skipped} lecture(s) ignorée(s)' : ''}';
    });
  }

  Future<void> _cancel() async {
    final accepted = await TreeBrowserService.cancelSizes();
    if (!mounted) return;
    setState(() {
      _message = accepted
          ? 'Annulation demandée : le calcul s’arrêtera au prochain contrôle.'
          : 'Aucun calcul en cours à annuler.';
    });
  }

  List<TreeFolderSize> get _visibleFolders {
    final result = _result;
    if (result == null || !result.ok) return const <TreeFolderSize>[];
    return result.items
        .where(
          (folder) => !isTreeItemProtected(
            name: folder.name,
            uri: folder.id,
            whitelist: _whitelist,
          ),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleFolders;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Carte thermique'))),
      body: SafeArea(
        child: FocusTraversalGroup(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SectionCard(
                title: tr('Limites honnêtes'),
                icon: Icons.info_outline,
                child: Text(
                  'Les tailles proviennent uniquement des valeurs réelles '
                  'renvoyées par le fournisseur SAF. Le calcul est borné '
                  '(1200 documents, profondeur 6, $kHeatmapMaxTiles dossiers '
                  'affichés) et s’exécute hors du thread de l’interface. '
                  'Aucune suppression n’est possible depuis cette carte. '
                  'Android n’autorise pas la lecture des dossiers privés '
                  'des autres applications sans SAF.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
              ),
              SectionCard(
                title: tr('Dossier SAF'),
                icon: Icons.folder_open,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _pick == null
                          ? 'Aucun dossier choisi.'
                          : 'Dossier : ${_pick!.name}',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.ink(context),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        AccessibleButton(
                          label: tr('CHOISIR UN DOSSIER'),
                          icon: Icons.folder_open,
                          busy: _picking,
                          tooltip: tr('Ouvrir le sélecteur de dossier Android SAF'),
                          onPressed: _scanning ? null : _pickFolder,
                        ),
                        AccessibleButton(
                          label: tr('CALCULER LES TAILLES'),
                          icon: Icons.calculate,
                          filled: false,
                          busy: _scanning,
                          tooltip: tr('Mesurer les dossiers hors du thread UI'),
                          onPressed: _pick == null || _scanning ? null : _scan,
                        ),
                        AccessibleButton(
                          label: tr('ANNULER LE CALCUL'),
                          icon: Icons.stop,
                          filled: false,
                          destructive: true,
                          tooltip: tr('Arrêter le calcul en cours'),
                          onPressed: _scanning ? _cancel : null,
                        ),
                      ],
                    ),
                    if (_scanning)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          'Progression réelle : $_progressDone document(s) '
                          'examiné(s)…',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.primary(context),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (_error != null)
                SectionCard(
                  title: tr('Erreur'),
                  icon: Icons.error_outline,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _error!,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.destructive(context),
                        ),
                      ),
                      const SizedBox(height: 10),
                      AccessibleButton(
                        label: tr('RÉESSAYER'),
                        icon: Icons.refresh,
                        onPressed: _pickFolder,
                        tooltip: tr('Réouvrir le sélecteur SAF'),
                      ),
                    ],
                  ),
                ),
              SectionCard(
                title: tr('Carte thermique réelle'),
                icon: Icons.grid_on,
                child: visible.isEmpty
                    ? Text(
                        _result == null
                            ? tr('Aucune mesure effectuée pour le moment.')
                            : tr('Aucun dossier mesurable affiché.'),
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.muted(context),
                        ),
                      )
                    : HeatmapView(
                        folders: visible,
                        accent: AppColors.primary(context),
                      ),
              ),
              if (_message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    _message,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
