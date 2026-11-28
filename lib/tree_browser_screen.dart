import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'i18n.dart';
import 'models.dart';
import 'services.dart';
import 'tree_browser.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Arborescence SAF en navigation lazy. Aucune suppression n'est exposée :
/// la seule action est un déplacement réversible en quarantaine, précédé d'un
/// récapitulatif exact et d'une confirmation explicite.
class TreeBrowserScreen extends StatefulWidget {
  const TreeBrowserScreen({super.key});

  @override
  State<TreeBrowserScreen> createState() => _TreeBrowserScreenState();
}

class _TreeBrowserScreenState extends State<TreeBrowserScreen> {
  StreamSubscription<TreeProgress>? _progressSubscription;
  TreePick? _pick;
  final List<TreeNode> _path = <TreeNode>[];
  List<TreeNode> _nodes = const <TreeNode>[];
  List<TreeQuarantined> _quarantine = const <TreeQuarantined>[];
  List<String> _whitelist = const <String>[];
  final Set<String> _selected = <String>{};
  int _focusIndex = 0;
  int _progressDone = 0;
  TreeSizeResult? _measurement;
  bool _loading = false;
  bool _picking = false;
  bool _measuring = false;
  bool _busy = false;
  int _hiddenByWhitelist = 0;
  String? _error;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _progressSubscription = TreeBrowserService.progress.listen((event) {
      if (!mounted) return;
      setState(() => _progressDone = event.done);
    });
    _loadContext();
  }

  @override
  void dispose() {
    _progressSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadContext() async {
    final whitelistFuture = StatsService.getWhitelist();
    final quarantine = await TreeQuarantineStore.load();
    List<String> paths;
    try {
      paths = await whitelistFuture;
    } catch (e) {
      debugPrint('TreeBrowserScreen whitelist: $e');
      paths = const <String>[];
    }
    if (!mounted) return;
    setState(() {
      _whitelist = paths;
      _quarantine = quarantine;
    });
  }

  String? get _currentFolderUri =>
      _path.isEmpty ? null : _path.last.uri;

  List<TreeNode> get _visibleNodes => _nodes.where((node) {
        return !isTreeItemProtected(
          name: node.name,
          uri: node.uri,
          whitelist: _whitelist,
        );
      }).toList(growable: false);

  List<TreeNode> get _selectedNodes {
    final visible = _visibleNodes;
    return visible.where((node) => _selected.contains(node.uri)).toList();
  }

  void _toggleSelection(TreeNode node) {
    if (node.isDir || _busy) return;
    HapticSettings.tap();
    setState(() {
      if (_selected.contains(node.uri)) {
        _selected.remove(node.uri);
      } else {
        _selected.add(node.uri);
      }
    });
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
        _picking = false;
        _pick = pick;
        _path.clear();
        _nodes = const <TreeNode>[];
        _selected.clear();
        _measurement = null;
        _focusIndex = 0;
        _message = pick == null ? 'Sélection SAF annulée.' : '';
      });
      if (pick != null) await _loadChildren();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = 'Sélection SAF impossible : $e';
      });
    }
  }

  Future<void> _loadChildren() async {
    if (_pick == null) return;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _selected.clear();
      _focusIndex = 0;
    });
    final result = await TreeBrowserService.listChildren(_currentFolderUri);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _nodes = result.items;
      _hiddenByWhitelist = result.items
          .where(
            (node) => isTreeItemProtected(
              name: node.name,
              uri: node.uri,
              whitelist: _whitelist,
            ),
          )
          .length;
      if (!result.ok) _error = result.error;
      if (result.truncated) {
        _message = 'Lecture limitée à 200 éléments par dossier par le plugin.';
      }
    });
  }

  Future<void> _enter(TreeNode node) async {
    if (!node.isDir) return;
    setState(() {
      _path.add(node);
      _measurement = null;
    });
    await _loadChildren();
  }

  Future<void> _goUp() async {
    if (_path.isEmpty) return;
    setState(() {
      _path.removeLast();
      _measurement = null;
    });
    await _loadChildren();
  }

  Future<void> _measureCurrent() async {
    if (_pick == null || _measuring) return;
    setState(() {
      _measuring = true;
      _progressDone = 0;
      _error = null;
      _message = '';
    });
    final result = await TreeBrowserService.scanSizes(
      limit: 12,
      folderUri: _currentFolderUri,
    );
    if (!mounted) return;
    setState(() {
      _measuring = false;
      _measurement = result;
      _message = result.cancelled
          ? 'Mesure annulée après $_progressDone document(s).'
          : !result.ok
              ? result.error ?? 'Mesure impossible.'
              : '${result.scanned} document(s) examiné(s)'
                  '${result.truncated ? ' · limite atteinte' : ''}'
                  ' · ${result.items.length} dossier(s) mesuré(s).';
    });
  }

  Future<void> _cancelMeasure() async {
    final accepted = await TreeBrowserService.cancelSizes();
    if (!mounted) return;
    setState(() {
      _message = accepted
          ? 'Annulation demandée : la mesure s’arrêtera au prochain contrôle.'
          : 'Aucune mesure en cours à annuler.';
    });
  }

  Future<void> _confirmQuarantine() async {
    if (_busy) return;
    final selected = _selectedNodes;
    if (selected.isEmpty) {
      setState(() => _message = 'Sélectionne au moins un fichier.');
      return;
    }
    // Les fichiers protégés sont retirés avant le résumé : le texte affiché
    // correspond exactement à ce qui sera déplacé.
    final documents = selected
        .map(
          (node) => TreeQuarantined(
            uri: node.uri,
            parentUri: _currentFolderUri ?? _pick!.uri,
            name: node.name,
            size: node.size,
          ),
        )
        .where(
          (entry) => !isTreeItemProtected(
            name: entry.name,
            uri: entry.uri,
            whitelist: _whitelist,
          ),
        )
        .toList();
    if (documents.isEmpty) {
      setState(() => _message = 'Tous les fichiers sélectionnés sont protégés.');
      return;
    }
    final summary = summarizeTreeSelection(
      selected.where((node) => documents.any((d) => d.uri == node.uri)),
    );
    HapticSettings.tap();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Mettre en quarantaine ?')),
        content: SingleChildScrollView(
          child: Text(
            '${summary.count} fichier(s), ${formatBytes(summary.bytes)}.\n\n'
            '${documents.take(8).map((d) => d.name).join('\n')}'
            '${documents.length > 8 ? '\n…' : ''}\n\n'
            'Les fichiers seront déplacés dans le dossier de quarantaine '
            'du dossier SAF choisi. Aucune suppression directe n’est '
            'effectuée. Android n’a pas de corbeille globale : la '
            'restauration dépend du fournisseur SAF et des permissions '
            'conservées.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('ANNULER')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('METTRE EN QUARANTAINE')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    final result = await TreeBrowserService.quarantineDocuments(
      documents: documents,
      whitelist: _whitelist,
    );
    if (!mounted) return;
    if (!result.ok || result.moved.isEmpty) {
      setState(() {
        _busy = false;
        _message = result.error ??
            'Déplacement refusé${result.failed.isNotEmpty ? ' : ${result.failed.join(' ; ')}' : ''}.';
      });
      return;
    }
    await TreeQuarantineStore.add(result.moved);
    if (result.quarantineUri.isNotEmpty) {
      await TreeQuarantineStore.saveFolderUri(result.quarantineUri);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.clear();
      _quarantine = const <TreeQuarantined>[];
      _message = '${result.moved.length} fichier(s) déplacé(s) en quarantaine · '
          '${formatBytes(result.movedBytes)}'
          '${result.skipped > 0 ? ' · ${result.skipped} ignoré(s)' : ''}'
          '${result.failed.isNotEmpty ? ' · ${result.failed.length} échec(s)' : ''}.';
    });
    await Future.wait(<Future<void>>[_loadChildren(), _loadContext()]);
  }

  Future<void> _restore(TreeQuarantined entry) async {
    if (_busy) return;
    final folderUri = await TreeQuarantineStore.loadFolderUri();
    if (folderUri.isEmpty) {
      if (!mounted) return;
      setState(() => _message = 'Dossier de quarantaine introuvable.');
      return;
    }
    setState(() => _busy = true);
    final result = await TreeBrowserService.restoreDocuments(
      entries: <TreeQuarantined>[entry],
      quarantineUri: folderUri,
    );
    if (!mounted) return;
    if (result.ok && result.count > 0) {
      await TreeQuarantineStore.remove(<String>{entry.uri});
    }
    setState(() {
      _busy = false;
      _message = result.ok && result.count > 0
          ? 'Restauré : ${entry.name}'
          : 'Restauration impossible : '
              '${result.error ?? (result.failed.isEmpty ? 'raison inconnue' : result.failed.join(' ; '))}';
    });
    await _loadContext();
    if (_pick != null) await _loadChildren();
  }

  void _moveFocus(int delta) {
    final count = _visibleNodes.length;
    if (count == 0) return;
    setState(() {
      _focusIndex = (_focusIndex + delta).clamp(0, count - 1);
    });
  }

  void _activateFocus() {
    final nodes = _visibleNodes;
    if (_focusIndex < 0 || _focusIndex >= nodes.length) return;
    _toggleSelection(nodes[_focusIndex]);
  }

  void _escape() {
    if (_selected.isNotEmpty) {
      setState(() => _selected.clear());
      return;
    }
    _goUp();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleNodes;
    final summary = summarizeTreeSelection(_selectedNodes);
    final measurement = _measurement;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Arborescence SAF')),
        actions: [
          AccessibleIconButton(
            icon: Icons.folder_open,
            label: tr('Choisir un dossier SAF'),
            onPressed: _picking || _measuring ? null : _pickFolder,
          ),
        ],
      ),
      body: SafeArea(
        child: FocusTraversalGroup(
          child: Focus(
            autofocus: true,
            child: CallbackShortcuts(
              bindings: <ShortcutActivator, VoidCallback>{
                const SingleActivator(LogicalKeyboardKey.escape): _escape,
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _moveFocus(1),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _moveFocus(-1),
                const SingleActivator(LogicalKeyboardKey.enter): _activateFocus,
                const SingleActivator(LogicalKeyboardKey.space): _activateFocus,
              },
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  SectionCard(
                    title: tr('Limites honnêtes'),
                    icon: Icons.info_outline,
                    child: Text(
                      'Navigation lazy via ACTION_OPEN_DOCUMENT_TREE : un '
                      'dossier à la fois, avec les tailles réelles rapportées '
                      'par le fournisseur SAF. Sans root, Android interdit '
                      'l’accès aux dossiers privés des autres applications. '
                      'Aucune suppression n’est possible ici : seule la '
                      'mise en quarantaine par déplacement est proposée, '
                      'après résumé exact et confirmation.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.muted(context),
                      ),
                    ),
                  ),
                  SectionCard(
                    title: tr('Dossier courant'),
                    icon: Icons.folder,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _pick == null
                              ? 'Aucun dossier SAF choisi.'
                              : _path.isEmpty
                                  ? 'Racine : ${_pick!.name}'
                                  : 'Racine : ${_pick!.name}\n'
                                      'Dossier : ${_path.last.name}',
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
                              tooltip: tr('Ouvrir le sélecteur de dossier Android'),
                              onPressed: _measuring ? null : _pickFolder,
                            ),
                            AccessibleButton(
                              label: tr('DOSSIER PARENT'),
                              icon: Icons.arrow_upward,
                              filled: false,
                              tooltip: tr('Remonter d’un niveau'),
                              onPressed: _path.isEmpty || _busy ? null : _goUp,
                            ),
                            AccessibleButton(
                              label: tr('MESURER CE DOSSIER'),
                              icon: Icons.calculate,
                              filled: false,
                              busy: _measuring,
                              tooltip: tr('Calculer les tailles hors du thread UI'),
                              onPressed: _pick == null || _measuring
                                  ? null
                                  : _measureCurrent,
                            ),
                            AccessibleButton(
                              label: tr('ANNULER LA MESURE'),
                              icon: Icons.stop,
                              filled: false,
                              destructive: true,
                              tooltip: tr('Arrêter la mesure en cours'),
                              onPressed: _measuring ? _cancelMeasure : null,
                            ),
                          ],
                        ),
                        if (_measuring)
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
                        if (_hiddenByWhitelist > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              '$_hiddenByWhitelist élément(s) masqué(s) '
                              'par la whitelist.',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.muted(context),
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
                            tooltip: tr('Relire le dossier courant'),
                            onPressed: _loadChildren,
                          ),
                        ],
                      ),
                    ),
                  SectionCard(
                    title: tr('Contenu du dossier'),
                    icon: Icons.list,
                    child: _pick == null
                        ? Text(
                            tr('Choisis un dossier pour commencer.'),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.muted(context),
                            ),
                          )
                        : _loading
                            ? const Padding(
                                padding: EdgeInsets.all(20),
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              )
                            : visible.isEmpty
                                ? Text(
                                    tr('Ce dossier est vide ou inaccessible.'),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppColors.muted(context),
                                    ),
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      for (var index = 0;
                                          index < visible.length;
                                          index++)
                                        _nodeTile(visible[index], index),
                                    ],
                                  ),
                  ),
                  SectionCard(
                    title: tr('Sélection'),
                    icon: Icons.checklist,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${summary.count} fichier(s) sélectionné(s) · '
                          '${formatBytes(summary.bytes)}',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.ink(context),
                          ),
                        ),
                        const SizedBox(height: 10),
                        AccessibleButton(
                          label: tr('METTRE EN QUARANTAINE'),
                          icon: Icons.inventory_2,
                          destructive: true,
                          busy: _busy,
                          tooltip: tr('Déplacer la sélection après confirmation'),
                          onPressed: summary.isEmpty || _busy
                              ? null
                              : _confirmQuarantine,
                        ),
                      ],
                    ),
                  ),
                  if (measurement != null)
                    SectionCard(
                      title: tr('Mesure réelle du dossier'),
                      icon: Icons.bar_chart,
                      child: measurement.items.isEmpty
                          ? Text(
                              measurement.cancelled
                                  ? 'Mesure annulée avant tout résultat.'
                                  : 'Aucun dossier mesurable.',
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.muted(context),
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: measurement.items
                                  .map(
                                    (folder) => ListTile(
                                      minTileHeight: kMinTouchTarget,
                                      title: Text(
                                        folder.name,
                                        style: const TextStyle(fontSize: 13),
                                      ),
                                      subtitle: Text(
                                        '${formatBytes(folder.bytes)} · '
                                        '${folder.files} fichier(s)',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: AppColors.muted(context),
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                  SectionCard(
                    title: tr('Quarantaine SAF'),
                    icon: Icons.restore,
                    child: _quarantine.isEmpty
                        ? Text(
                            tr('Aucun déplacement en quarantaine.'),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.muted(context),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: _quarantine
                                .map(
                                  (entry) => ListTile(
                                    minTileHeight: kMinTouchTarget,
                                    title: Text(
                                      entry.name,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                    subtitle: Text(
                                      formatBytes(entry.size),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: AppColors.muted(context),
                                      ),
                                    ),
                                    trailing: Tooltip(
                                      message: 'Restaurer ${entry.name}',
                                      child: SizedBox(
                                        width: kMinTouchTarget,
                                        height: kMinTouchTarget,
                                        child: IconButton(
                                          icon: const Icon(Icons.restore),
                                          onPressed:
                                              _busy ? null : () => _restore(entry),
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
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
        ),
      ),
    );
  }

  Widget _nodeTile(TreeNode node, int index) {
    final focused = index == _focusIndex;
    return Container(
      decoration: BoxDecoration(
        border: focused
            ? Border.all(color: AppColors.primary(context), width: 2)
            : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Semantics(
        label: '${node.name}, '
            '${node.isDir ? 'dossier' : formatBytes(node.size)}'
            '${_selected.contains(node.uri) ? ', sélectionné' : ''}',
        child: ListTile(
          minTileHeight: kMinTouchTarget,
          leading: SizedBox(
            width: kMinTouchTarget,
            height: kMinTouchTarget,
            child: node.isDir
                ? IconButton(
                    tooltip: 'Ouvrir le dossier ${node.name}',
                    icon: const Icon(Icons.folder),
                    onPressed: () => _enter(node),
                  )
                : Checkbox(
                    value: _selected.contains(node.uri),
                    // Aucune case n'est cochée automatiquement.
                    onChanged: _busy ? null : (_) => _toggleSelection(node),
                  ),
          ),
          title: Text(node.name, style: const TextStyle(fontSize: 13)),
          subtitle: Text(
            node.isDir
                ? 'Dossier · toucher pour ouvrir'
                : formatBytes(node.size),
            style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
          ),
          trailing: node.isDir
              ? Tooltip(
                  message: 'Ouvrir ${node.name}',
                  child: SizedBox(
                    width: kMinTouchTarget,
                    height: kMinTouchTarget,
                    child: IconButton(
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: () => _enter(node),
                    ),
                  ),
                )
              : null,
          onTap: node.isDir ? () => _enter(node) : () => _toggleSelection(node),
        ),
      ),
    );
  }
}
