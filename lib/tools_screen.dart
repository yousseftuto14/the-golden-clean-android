import 'dart:io';

import 'package:flutter/material.dart';

import 'models.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Outils avancés : doublons, gros fichiers, whitelist, quarantaine, export.
class ToolsScreen extends StatefulWidget {
  const ToolsScreen({super.key});

  @override
  State<ToolsScreen> createState() => _ToolsScreenState();
}

class _ToolsScreenState extends State<ToolsScreen> {
  List<dynamic> _duplicates = [];
  List<dynamic> _largeFiles = [];
  final Set<String> _selected = <String>{};
  List<String> _whitelist = [];
  List<String> _quarantine = [];
  final TextEditingController _whitelistController = TextEditingController();
  bool _busy = false;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _loadLists();
  }

  @override
  void dispose() {
    _whitelistController.dispose();
    super.dispose();
  }

  Future<void> _loadLists() async {
    final results = await Future.wait([
      StatsService.getWhitelist(),
      StatsService.getQuarantine(),
    ]);
    if (!mounted) return;
    setState(() {
      _whitelist = List<String>.from(results[0]);
      _quarantine = List<String>.from(results[1]);
    });
  }

  Future<void> _scanDuplicates() async {
    setState(() {
      _busy = true;
      _message = 'Analyse des doublons en cours…';
    });
    final list = await StatsService.scanDuplicates();
    if (!mounted) return;
    setState(() {
      _duplicates = list;
      _busy = false;
      _message = list.isEmpty
          ? 'Aucun doublon trouvé.'
          : '${list.length} groupe(s) de doublons trouvé(s).';
    });
  }

  Future<void> _scanLargeFiles() async {
    setState(() {
      _busy = true;
      _message = 'Analyse des gros fichiers en cours…';
    });
    final list = await StatsService.scanLargeFiles();
    if (!mounted) return;
    setState(() {
      _largeFiles = list;
      _busy = false;
      _message = list.isEmpty
          ? 'Aucun gros fichier récent trouvé.'
          : '${list.length} gros fichier(s) trouvé(s).';
    });
  }

  Future<void> _deleteSelected() async {
    if (_selected.isEmpty) {
      setState(() => _message = 'Sélectionne au moins un fichier.');
      return;
    }
    setState(() {
      _busy = true;
      _message = 'Suppression de ${_selected.length} fichier(s)…';
    });
    final result = await StatsService.deletePaths(_selected.toList());
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.clear();
      _message = '${result['deletedFiles'] ?? 0} fichier(s) supprimé(s), '
          '${formatBytes((result['freedBytes'] as num?)?.toInt() ?? 0)} libérés.';
    });
  }

  Future<void> _addWhitelist() async {
    final path = _whitelistController.text.trim();
    if (path.isEmpty) return;
    final next = List<String>.from(_whitelist)..add(path);
    await StatsService.setWhitelist(next);
    _whitelistController.clear();
    await _loadLists();
  }

  Future<void> _removeWhitelist(String path) async {
    final next = _whitelist.where((p) => p != path).toList();
    await StatsService.setWhitelist(next);
    await _loadLists();
  }

  Future<void> _quarantineSelected() async {
    if (_selected.isEmpty) {
      setState(() => _message = 'Sélectionne au moins un fichier.');
      return;
    }
    final count = _selected.length;
    for (final path in _selected) {
      await StatsService.quarantineFile(path);
    }
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _message = '$count fichier(s) mis en quarantaine.';
    });
    await _loadLists();
  }

  Future<void> _restore(String name) async {
    await StatsService.restoreQuarantine(name);
    await _loadLists();
    if (!mounted) return;
    setState(() => _message = 'Restauré : $name');
  }

  Future<void> _export(String format) async {
    final content = await StatsService.exportLog(format);
    if (content.isEmpty) {
      if (!mounted) return;
      setState(() => _message = 'Journal vide, rien à exporter.');
      return;
    }
    final base = await StatsService.getDownloadsDirectory();
    final dir = Directory('$base/The Golden Clean');
    if (!await dir.exists()) await dir.create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final file = File('${dir.path}/journal_$stamp.$format');
    await file.writeAsString(content);
    if (!mounted) return;
    setState(() => _message = 'Exporté : ${file.path}');
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_message.isNotEmpty)
          SectionCard(
            title: 'Statut',
            icon: Icons.info_outline,
            child: Text(_message, style: const TextStyle(fontSize: 13)),
          ),
        SectionCard(
          title: 'Doublons',
          icon: Icons.copy_all,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccessibleButton(
                label: 'ANALYSER LES DOUBLONS',
                icon: Icons.search,
                onPressed: _busy ? null : _scanDuplicates,
                tooltip: 'Rechercher des fichiers identiques',
              ),
              const SizedBox(height: 12),
              if (_duplicates.isEmpty)
                Text(
                  'Lance une analyse pour voir les groupes de fichiers identiques.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                )
              else
                ..._duplicates.map((raw) {
                  final map = Map<String, dynamic>.from(raw as Map);
                  final paths = List<String>.from(map['paths'] as List? ?? []);
                  final first = paths.isEmpty ? '' : paths.first;
                  return AccessibleCheckboxTile(
                    value: paths.any(_selected.contains),
                    onChanged: (checked) => setState(() {
                      for (final p in paths) {
                        if (checked == true) {
                          _selected.add(p);
                        } else {
                          _selected.remove(p);
                        }
                      }
                    }),
                    title: '${map['count'] ?? paths.length} doublons',
                    subtitle: '${formatBytes((map['size'] as num?)?.toInt() ?? 0)} · $first',
                    icon: Icons.copy_all,
                  );
                }),
            ],
          ),
        ),
        SectionCard(
          title: 'Gros fichiers anciens',
          icon: Icons.data_usage,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AccessibleButton(
                label: 'ANALYSER LES GROS FICHIERS',
                icon: Icons.search,
                onPressed: _busy ? null : _scanLargeFiles,
                tooltip: 'Fichiers de plus de 25 Mo et anciens',
              ),
              const SizedBox(height: 12),
              if (_largeFiles.isEmpty)
                Text(
                  'Aucun résultat. Lance une analyse.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                )
              else
                ..._largeFiles.map((raw) {
                  final map = Map<String, dynamic>.from(raw as Map);
                  final path = (map['path'] as String?) ?? '';
                  return AccessibleCheckboxTile(
                    value: _selected.contains(path),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _selected.add(path);
                      } else {
                        _selected.remove(path);
                      }
                    }),
                    title: (map['name'] as String?) ?? 'Fichier',
                    subtitle: '${formatBytes((map['size'] as num?)?.toInt() ?? 0)} · $path',
                    icon: Icons.insert_drive_file,
                    iconColor: AppColors.sky(context),
                  );
                }),
            ],
          ),
        ),
        SectionCard(
          title: 'Actions sur la sélection',
          icon: Icons.delete_sweep,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${_selected.length} fichier(s) sélectionné(s)',
                style: TextStyle(
                  fontSize: 13,
                  color: AppColors.ink(context),
                ),
              ),
              const SizedBox(height: 12),
              AccessibleButton(
                label: 'SUPPRIMER DÉFINITIVEMENT',
                icon: Icons.delete_forever,
                destructive: true,
                onPressed: _busy || _selected.isEmpty ? null : _deleteSelected,
                tooltip: 'Suppression définitive, irréversible',
              ),
              const SizedBox(height: 8),
              AccessibleButton(
                label: 'METTRE EN QUARANTAINE',
                icon: Icons.inventory_2,
                filled: false,
                onPressed: _busy || _selected.isEmpty ? null : _quarantineSelected,
                tooltip: 'Déplacer les fichiers dans la quarantaine',
              ),
            ],
          ),
        ),
        SectionCard(
          title: 'Whitelist',
          icon: Icons.verified_user,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _whitelistController,
                decoration: InputDecoration(
                  hintText: 'Chemin à protéger',
                  filled: true,
                  fillColor: AppColors.surface(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              AccessibleButton(
                label: 'AJOUTER À LA WHITELIST',
                icon: Icons.add,
                onPressed: _addWhitelist,
                tooltip: 'Ce chemin ne sera jamais supprimé',
              ),
              const SizedBox(height: 12),
              if (_whitelist.isEmpty)
                Text(
                  'Aucun chemin protégé.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                )
              else
                ..._whitelist.map(
                  (p) => ListTile(
                    leading: Icon(
                      Icons.shield,
                      color: AppColors.mint(context),
                      size: 18,
                    ),
                    title: Text(p, style: const TextStyle(fontSize: 12)),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, color: Colors.red),
                      tooltip: 'Retirer de la whitelist',
                      onPressed: () => _removeWhitelist(p),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SectionCard(
          title: 'Quarantaine',
          icon: Icons.restore,
          child: _quarantine.isEmpty
              ? Text(
                  'Aucun fichier en quarantaine.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                )
              : Column(
                  children: _quarantine
                      .map(
                        (name) => ListTile(
                          leading: Icon(
                            Icons.inventory_2,
                            color: AppColors.primary(context),
                          ),
                          title: Text(name, style: const TextStyle(fontSize: 12)),
                          trailing: TextButton(
                            onPressed: () => _restore(name),
                            child: Text('Restaurer'),
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
        SectionCard(
          title: 'Export du journal',
          icon: Icons.file_download,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Le fichier est enregistré dans Téléchargements/The Golden Clean.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  AccessibleButton(
                    label: 'TXT',
                    icon: Icons.description,
                    filled: false,
                    onPressed: () => _export('txt'),
                    tooltip: 'Exporter en texte',
                  ),
                  AccessibleButton(
                    label: 'JSON',
                    icon: Icons.data_object,
                    filled: false,
                    onPressed: () => _export('json'),
                    tooltip: 'Exporter en JSON',
                  ),
                  AccessibleButton(
                    label: 'CSV',
                    icon: Icons.table_chart,
                    filled: false,
                    onPressed: () => _export('csv'),
                    tooltip: 'Exporter en CSV',
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
