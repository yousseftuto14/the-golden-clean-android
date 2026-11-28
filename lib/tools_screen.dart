import 'package:flutter/material.dart';

import 'lan_sync.dart';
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
  final TextEditingController _includeController = TextEditingController();
  final TextEditingController _excludeController = TextEditingController();
  final TextEditingController _minSizeController = TextEditingController();
  final TextEditingController _maxAgeController = TextEditingController();
  _FileFilters _filters = const _FileFilters();
  bool _busy = false;
  String _message = '';

  // Synchronisation locale LAN : données limitées aux réglages, profils et
  // historique. Le jeton reste sur l'appareil et n'est jamais exporté.
  String _lanIp = '';
  String _lanToken = '';
  bool _lanServerRunning = false;
  String _lanMessage = '';
  final TextEditingController _portController = TextEditingController();
  final TextEditingController _peerIpController = TextEditingController();
  final TextEditingController _peerTokenController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadLists();
    _initLan();
  }

  @override
  void dispose() {
    _whitelistController.dispose();
    _includeController.dispose();
    _excludeController.dispose();
    _minSizeController.dispose();
    _maxAgeController.dispose();
    _portController.dispose();
    _peerIpController.dispose();
    _peerTokenController.dispose();
    super.dispose();
  }

  Future<void> _initLan() async {
    final token = await LanSyncService.ensureToken();
    final port = await LanSyncService.loadPort();
    final ip = await LanSyncService.getLocalIp();
    if (!mounted) return;
    setState(() {
      _lanToken = token;
      _lanIp = ip;
      _portController.text = '$port';
    });
  }

  int get _lanPort => int.tryParse(_portController.text.trim()) ?? kLanDefaultPort;

  Future<bool> _publishLocal() async {
    final payload = await LanSyncData.buildLocal();
    return LanSyncService.setLocalPayload(payload.encode());
  }

  Future<void> _toggleServer() async {
    if (_lanServerRunning) {
      final ok = await LanSyncService.stopServer();
      if (!mounted) return;
      setState(() {
        _lanServerRunning = false;
        _lanMessage = ok
            ? 'Serveur LAN arrêté.'
            : 'Arrêt du serveur impossible (voir le journal de debug).';
      });
      return;
    }
    final port = _lanPort;
    if (!LanSyncService.isValidPort(port) ||
        !LanSyncService.isValidToken(_lanToken)) {
      setState(() => _lanMessage = 'Port (1024-65535) ou jeton invalide.');
      return;
    }
    final published = await _publishLocal();
    if (!published) {
      if (!mounted) return;
      setState(() => _lanMessage = 'Données locales trop volumineuses (2 Mo max).');
      return;
    }
    await LanSyncService.savePort(port);
    final started = await LanSyncService.startServer(
      port: port,
      token: _lanToken,
    );
    if (!mounted) return;
    setState(() {
      _lanServerRunning = started;
      _lanMessage = started
          ? 'Serveur LAN actif sur $_lanIp:$port. Jeton requis pour les pairs.'
          : 'Démarrage impossible : port occupé ou plugin indisponible.';
    });
  }

  Future<void> _pullFromPeer() async {
    final ip = _peerIpController.text.trim();
    final token = _peerTokenController.text.trim();
    final port = _lanPort;
    if (!LanSyncService.isLanAddress(ip) ||
        !LanSyncService.isValidPort(port) ||
        !LanSyncService.isValidToken(token)) {
      setState(() => _lanMessage =
          'Adresse LAN privée, port (1024-65535) et jeton requis.');
      return;
    }
    final raw = await LanSyncService.pull(ip: ip, port: port, token: token);
    if (!mounted) return;
    if (raw == null) {
      setState(() => _lanMessage = 'Récupération impossible : pair injoignable, '
          'jeton incorrect ou données trop volumineuses.');
      return;
    }
    final payload = LanSyncPayload.tryParse(raw);
    if (payload == null) {
      setState(() => _lanMessage = 'Données du pair invalides : rien n’a été '
          'modifié.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer le remplacement'),
        content: Text(
          'Le pair propose ${payload.settings.length} réglage(s), '
          '${payload.profiles.length} profil(s) et '
          '${payload.history.length} entrée(s) d’historique.\n\n'
          'Ces données vont remplacer les tiennes. Le journal, les caches '
          'et les secrets ne sont pas concernés.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ANNULER'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('REMPLACER'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final message = await LanSyncData.apply(payload);
    await _publishLocal();
    if (!mounted) return;
    setState(() => _lanMessage = message);
  }

  Future<void> _pushToPeer() async {
    final ip = _peerIpController.text.trim();
    final token = _peerTokenController.text.trim();
    final port = _lanPort;
    if (!LanSyncService.isLanAddress(ip) ||
        !LanSyncService.isValidPort(port) ||
        !LanSyncService.isValidToken(token)) {
      setState(() => _lanMessage =
          'Adresse LAN privée, port (1024-65535) et jeton requis.');
      return;
    }
    final payload = await LanSyncData.buildLocal();
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer l’envoi LAN'),
        content: Text(
          '${payload.settings.length} réglage(s), '
          '${payload.profiles.length} profil(s) et '
          '${payload.history.length} entrée(s) d’historique vont remplacer '
          'les données exposées par le pair. Celui-ci devra confirmer un '
          'PULL pour les appliquer sur son appareil.\n\n'
          'Aucun journal, cache ou secret n’est envoyé.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ANNULER'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ENVOYER'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ok = await LanSyncService.push(
      ip: ip,
      port: port,
      token: token,
      payloadJson: payload.encode(),
    );
    if (!mounted) return;
    setState(() => _lanMessage = ok
        ? 'Données envoyées au pair $ip:$port.'
        : 'Envoi impossible : pair injoignable, jeton incorrect ou 2 Mo dépassés.');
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

  List<Map<String, dynamic>> get _visibleDuplicates =>
      _filters.applyTo(_duplicates);

  List<Map<String, dynamic>> get _visibleLargeFiles =>
      _filters.applyTo(_largeFiles);

  /// La sélection ne peut jamais contenir un fichier masqué par les filtres :
  /// le résumé avant suppression reste donc exact.
  void _pruneSelection() {
    final visible = <String>{};
    for (final map in _visibleDuplicates) {
      final paths = map['paths'];
      if (paths is List) {
        for (final p in paths) {
          visible.add(p.toString());
        }
      }
    }
    for (final map in _visibleLargeFiles) {
      final path = map['path'];
      if (path != null) visible.add(path.toString());
    }
    _selected.removeWhere((path) => !visible.contains(path));
  }

  void _applyFilters() {
    setState(() {
      _filters = _FileFilters(
        include: _includeController.text,
        exclude: _excludeController.text,
        minSizeMb: double.tryParse(_minSizeController.text.trim()) ?? 0,
        maxAgeDays: int.tryParse(_maxAgeController.text.trim()),
      );
      _pruneSelection();
      _message = 'Filtres appliqués aux résultats affichés.';
    });
  }

  void _resetFilters() {
    setState(() {
      _filters = const _FileFilters();
      _includeController.clear();
      _excludeController.clear();
      _minSizeController.clear();
      _maxAgeController.clear();
      _pruneSelection();
      _message = 'Filtres réinitialisés : tous les résultats sont affichés.';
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
      _pruneSelection();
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
      _pruneSelection();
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
    HapticSettings.tap();
    final path = await StatsService.exportLogToFile(format);
    if (!mounted) return;
    setState(() => _message = path == null
        ? 'Journal vide, rien à exporter.'
        : 'Exporté : $path');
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
          title: 'Filtres des résultats',
          icon: Icons.filter_alt,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Filtrent les analyses déjà effectuées. Les extensions sont '
                'séparées par des virgules (ex. jpg, png). Laisser vide = '
                'aucune restriction. L’ancienneté ne s’applique qu’aux '
                'fichiers dont la date est connue.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _includeController,
                decoration: const InputDecoration(
                  labelText: 'Extensions à inclure',
                  hintText: 'jpg, png, mp4',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _excludeController,
                decoration: const InputDecoration(
                  labelText: 'Extensions à exclure',
                  hintText: 'tmp, log',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _minSizeController,
                keyboardType: TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Taille minimale (Mo)',
                  hintText: '0 = toutes',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _maxAgeController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Ancienneté maximale (jours)',
                  hintText: 'vide = toutes',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AccessibleButton(
                    label: 'APPLIQUER LES FILTRES',
                    icon: Icons.filter_alt,
                    filled: false,
                    onPressed: _applyFilters,
                    tooltip: 'Filtrer les résultats affichés',
                  ),
                  AccessibleButton(
                    label: 'RÉINITIALISER',
                    icon: Icons.restart_alt,
                    filled: false,
                    onPressed: _resetFilters,
                    tooltip: 'Afficher tous les résultats',
                  ),
                ],
              ),
            ],
          ),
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
              Text(
                'Affichés : ${_visibleDuplicates.length} / ${_duplicates.length}',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 10),
              if (_duplicates.isEmpty)
                Text(
                  'Aucun doublon à afficher. Lance une analyse pour voir les '
                  'groupes de fichiers identiques.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                )
              else if (_visibleDuplicates.isEmpty)
                Text(
                  'Aucun doublon ne correspond aux filtres : '
                  '${_duplicates.length} groupe(s) masqué(s) sur '
                  '${_duplicates.length}.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                )
              else
                ..._visibleDuplicates.map((map) {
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
              Text(
                'Affichés : ${_visibleLargeFiles.length} / ${_largeFiles.length}',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 10),
              if (_largeFiles.isEmpty)
                Text(
                  'Aucun résultat à afficher. Lance une analyse.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                )
              else if (_visibleLargeFiles.isEmpty)
                Text(
                  'Aucun gros fichier ne correspond aux filtres : '
                  '${_largeFiles.length} fichier(s) masqué(s) sur '
                  '${_largeFiles.length}.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                )
              else
                ..._visibleLargeFiles.map((map) {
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
          title: 'Synchronisation locale (LAN)',
          icon: Icons.sync,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Uniquement sur le réseau local : aucun accès Internet. '
                'Seuls les réglages d’interface, les profils et l’historique '
                'réel des nettoyages circulent — jamais le journal, les '
                'caches ni les secrets. Le jeton protège l’accès (2 Mo max).',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              Text(
                'IP locale : ${_lanIp.isEmpty ? 'indisponible' : _lanIp}',
                style: TextStyle(fontSize: 13, color: AppColors.ink(context)),
              ),
              const SizedBox(height: 4),
              Text(
                'Jeton : $_lanToken',
                style: TextStyle(fontSize: 12, color: AppColors.ink(context)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _portController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Port (défaut 8420)',
                  hintText: '8420',
                ),
              ),
              const SizedBox(height: 12),
              AccessibleButton(
                label: _lanServerRunning
                    ? 'ARRÊTER LE SERVEUR LAN'
                    : 'ACTIVER LE SERVEUR LAN',
                icon: _lanServerRunning ? Icons.stop : Icons.play_arrow,
                filled: !_lanServerRunning,
                onPressed: _toggleServer,
                tooltip: _lanServerRunning
                    ? 'Arrêter l’écoute sur le réseau local'
                    : 'Publier les données locales et écouter sur le LAN',
              ),
              const SizedBox(height: 16),
              Text(
                'Appareil pair',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink(context),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _peerIpController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'IP du pair (privée)',
                  hintText: '192.168.1.10',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _peerTokenController,
                decoration: const InputDecoration(
                  labelText: 'Jeton du pair',
                  hintText: 'Jeton partagé',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AccessibleButton(
                    label: 'PULL',
                    icon: Icons.download,
                    filled: false,
                    onPressed: _pullFromPeer,
                    tooltip: 'Récupérer puis confirmer avant remplacement',
                  ),
                  AccessibleButton(
                    label: 'PUSH',
                    icon: Icons.upload,
                    filled: false,
                    onPressed: _pushToPeer,
                    tooltip: 'Envoyer après confirmation explicite',
                  ),
                ],
              ),
              if (_lanMessage.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _lanMessage,
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
              ],
            ],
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

/// Filtres applicables aux résultats réels des analyses. Aucune valeur n'est
/// calculée ici : seules les données renvoyées par le plugin sont filtrées.
@immutable
class _FileFilters {
  const _FileFilters({
    this.include = '',
    this.exclude = '',
    this.minSizeMb = 0,
    this.maxAgeDays,
  });

  final String include;
  final String exclude;
  final double minSizeMb;
  final int? maxAgeDays;

  static Set<String> _parseExtensions(String raw) => raw
      .split(',')
      .map((part) =>
          part.trim().toLowerCase().replaceFirst(RegExp(r'^\.'), ''))
      .where((part) => part.isNotEmpty)
      .toSet();

  static String _extensionOf(String path) {
    final name = path.split(RegExp(r'[\\/]')).last;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  }

  List<Map<String, dynamic>> applyTo(List<dynamic> raw) {
    final includeSet = _parseExtensions(include);
    final excludeSet = _parseExtensions(exclude);
    final minBytes = minSizeMb > 0 ? minSizeMb * 1024 * 1024 : 0.0;
    final maxDays = maxAgeDays != null && maxAgeDays! >= 0 ? maxAgeDays : null;
    final now = DateTime.now();

    return raw.whereType<Map>().map((m) {
      return m.map((k, v) => MapEntry<String, dynamic>(k.toString(), v));
    }).where((map) {
      final paths = map['paths'];
      final path = paths is List && paths.isNotEmpty
          ? paths.first.toString()
          : (map['path'] as String?) ?? '';
      final ext = _extensionOf(path);
      if (includeSet.isNotEmpty && !includeSet.contains(ext)) return false;
      if (excludeSet.isNotEmpty && excludeSet.contains(ext)) return false;

      final size = map['size'];
      if (size is num && minBytes > 0 && size < minBytes) return false;

      final modified = map['modified'];
      if (maxDays != null && modified is num) {
        final date = DateTime.fromMillisecondsSinceEpoch(modified.toInt());
        if (now.difference(date).inDays > maxDays) return false;
      }
      return true;
    }).toList(growable: false);
  }
}
