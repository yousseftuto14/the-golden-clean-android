import 'dart:async';

import 'package:flutter/material.dart';

import 'benchmark.dart';
import 'folder_compare.dart';
import 'fuzzy_duplicates.dart';
import 'heatmap.dart';
import 'hibernation.dart';
import 'emergency_stop.dart';
import 'i18n.dart';
import 'lan_sync.dart';
import 'local_repair.dart';
import 'models.dart';
import 'module_map.dart';
import 'permission_history.dart';
import 'removable.dart';
import 'services.dart';
import 'sound_feedback.dart';
import 'trash.dart';
import 'tree_browser_screen.dart';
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
  bool _fuzzyMode = false;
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
  String _progressText = '';
  StreamSubscription<ToolProgress>? _progressSubscription;
  int _operationGeneration = 0;
  bool _hasStorageAccess = true;

  // Benchmark local : aucune valeur n'est affichée avant une mesure réelle.
  int _benchmarkSizeMb = BenchmarkService.sizeOptions.first;
  bool _benchmarkRunning = false;
  bool _benchmarkCancel = false;
  String _benchmarkStage = '';
  int _benchmarkDone = 0;
  String _benchmarkResult = '';

  // Synchronisation locale LAN : données limitées aux réglages, profils et
  // historique. Le jeton reste sur l'appareil et n'est jamais exporté.
  String _lanIp = '';
  String _lanToken = '';
  bool _lanServerRunning = false;
  String _lanMessage = '';

  // Analyse amovible (SAF) : aucun USB n'est énuméré silencieusement.
  RemovablePick? _removablePick;
  List<RemovableItem> _removableItems = <RemovableItem>[];
  final Set<String> _removableSelected = <String>{};
  bool _removableBusy = false;
  bool _removableCancel = false;
  String _removableProgress = '';
  String _removableMessage = '';
  bool _showAdvanced = false;
  UsbOtgStatus _otg = const UsbOtgStatus(
    supported: false,
    connected: false,
    massStorage: false,
    count: 0,
    message: 'État USB en cours de lecture…',
  );
  final TextEditingController _portController = TextEditingController();
  final TextEditingController _peerIpController = TextEditingController();
  final TextEditingController _peerTokenController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _progressSubscription = StatsService.toolProgress.listen((event) {
      if (!mounted) return;
      setState(() {
        final phase = event.phase.isEmpty ? 'analyse' : event.phase;
        _progressText = '$phase : ${event.done} fichier(s) examiné(s)';
      });
    });
    EmergencyStop.register('tools', _emergencyCancel);
    _checkStorageAccess();
    _loadLists();
    _initLan();
    _checkOtg();
  }

  Future<void> _checkOtg() async {
    final status = await RemovableService.getUsbOtgStatus();
    if (!mounted) return;
    setState(() => _otg = status);
  }

  Future<void> _emergencyCancel() async {
    _operationGeneration++;
    await StatsService.cancelFuzzyScan();
    _benchmarkCancel = true;
    _removableCancel = true;
    if (!mounted) return;
    setState(() {
      _busy = false;
      _benchmarkRunning = false;
      _removableBusy = false;
      _progressText = '';
      _removableProgress = '';
    });
  }

  @override
  void dispose() {
    EmergencyStop.unregister('tools');
    _progressSubscription?.cancel();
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
    try {
      final token = await LanSyncService.ensureToken();
      final port = await LanSyncService.loadPort();
      final ip = await LanSyncService.getLocalIp();
      if (!mounted) return;
      setState(() {
        _lanToken = token;
        _lanIp = ip;
        _portController.text = '$port';
      });
    } catch (e, stack) {
      // Un service LAN indisponible ne doit jamais empêcher l'onglet Outils
      // de s'afficher ni bloquer l'analyse des doublons.
      debugPrint('ToolsScreen._initLan: $e\n$stack');
    }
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

  Future<void> _checkStorageAccess() async {
    final granted = await StatsService.hasStorageAccess();
    if (!mounted) return;
    setState(() => _hasStorageAccess = granted);
  }

  Future<void> _loadLists() async {
    try {
      final results = await Future.wait([
        StatsService.getWhitelist(),
        StatsService.getQuarantine(),
      ]);
      if (!mounted) return;
      setState(() {
        _whitelist = List<String>.from(results[0]);
        _quarantine = List<String>.from(results[1]);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Lecture des listes impossible : $e');
    }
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

  /// Lecture défensive : une valeur native inattendue ne doit jamais
  /// provoquer un `cast` fatal pendant le build de l'onglet.
  static int _asInt(dynamic value) => value is num ? value.toInt() : 0;

  static List<String> _asStringList(dynamic value) => value is List
      ? value.map((e) => e.toString()).toList(growable: false)
      : const <String>[];

  Future<void> _scanDuplicates() async {
    // Verrou UI + verrou natif : aucun double clic ne lance deux analyses.
    if (_busy || !mounted) return;
    final generation = ++_operationGeneration;
    EmergencyStop.beginOperation();
    setState(() {
      _busy = true;
      _progressText = _fuzzyMode
          ? 'Analyse des doublons flous (noms proches) en cours…'
          : 'Analyse des doublons (SHA-256) en cours…';
      _message = '';
    });
    try {
      final result = _fuzzyMode
          ? await StatsService.scanFuzzyDuplicates()
          : await StatsService.scanDuplicates();
      if (!mounted || generation != _operationGeneration) return;
      setState(() {
        _duplicates = result.items;
        _busy = false;
        _hasStorageAccess = result.hasAccess;
        _pruneSelection();
        _progressText = '';
        if (result.cancelled) {
          _message = 'Analyse annulée : résultats partiels affichés, aucun '
              'fichier modifié.';
        } else if (!result.ok) {
          _message = result.error ?? 'Analyse impossible.';
        } else if (result.items.isEmpty) {
          _message = result.hasAccess
              ? 'Aucun groupe trouvé parmi ${result.scanned} fichier(s) examiné(s).'
              : 'Aucun dossier public lisible.';
        } else {
          _message = '${result.items.length} groupe(s) trouvé(s) '
              'sur ${result.scanned} fichier(s) examiné(s) '
              '(${_fuzzyMode ? 'noms proches + tailles réelles' : 'SHA-256'}).';
        }
        if (result.skipped > 0) {
          _message += ' ${result.skipped} fichier(s) illisible(s) ignoré(s).';
        }
        if (result.truncated) {
          _message += ' Analyse limitée à la limite de fichiers définie.';
        }
      });
    } catch (e, stack) {
      debugPrint('ToolsScreen._scanDuplicates: $e\n$stack');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressText = '';
        _message = 'Analyse impossible : ${_readableError(e)}. '
            'Aucun fichier n’a été modifié.';
      });
    }
  }

  static String _readableError(Object error) {
    final text = error.toString().trim();
    return text.isEmpty ? 'erreur inconnue' : text;
  }

  Future<void> _cancelDuplicatesScan() async {
    if (!_busy || !mounted) return;
    await StatsService.cancelFuzzyScan();
    if (!mounted) return;
    setState(() => _message = 'Demande d’annulation envoyée : l’analyse '
        's’arrêtera au prochain fichier examiné.');
  }

  Future<void> _scanLargeFiles() async {
    if (_busy || !mounted) return;
    final generation = ++_operationGeneration;
    EmergencyStop.beginOperation();
    setState(() {
      _busy = true;
      _progressText = 'Analyse des gros fichiers en cours…';
      _message = '';
    });
    try {
      final result = await StatsService.scanLargeFiles();
      if (!mounted || generation != _operationGeneration) return;
      setState(() {
        _largeFiles = result.items;
        _busy = false;
        _hasStorageAccess = result.hasAccess;
        _pruneSelection();
        _progressText = '';
        if (!result.ok) {
          _message = result.error ?? 'Analyse impossible.';
        } else if (result.items.isEmpty) {
          _message = 'Aucun gros fichier ancien trouvé '
              'parmi ${result.scanned} fichier(s) examiné(s).';
        } else {
          _message = '${result.items.length} gros fichier(s) trouvé(s) '
              'sur ${result.scanned} fichier(s) examiné(s).';
        }
        if (result.skipped > 0) {
          _message += ' ${result.skipped} fichier(s) illisible(s) ignoré(s).';
        }
        if (result.truncated) {
          _message += ' Analyse limitée à la limite de fichiers définie.';
        }
      });
    } catch (e, stack) {
      debugPrint('ToolsScreen._scanLargeFiles: $e\n$stack');
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progressText = '';
        _message = 'Analyse impossible : ${_readableError(e)}.';
      });
    }
  }

  /// Taille réelle d'un chemin, y compris dans les groupes flous où chaque
  /// fichier a sa propre taille (et non une taille de groupe approximative).
  int _sizeForPath(String path, List<Map<String, dynamic>> duplicates) {
    for (final map in duplicates) {
      final paths = _asStringList(map['paths']);
      final index = paths.indexOf(path);
      if (index < 0) continue;
      final sizes = map['sizes'];
      if (sizes is List && index < sizes.length) {
        final size = _asInt(sizes[index]);
        return size > 0 ? size : _asInt(map['size']);
      }
      return _asInt(map['size']);
    }
    for (final map in _visibleLargeFiles) {
      if (map['path'] == path) return _asInt(map['size']);
    }
    return 0;
  }

  /// Résumé exact, calculé sur la sélection réelle, avant toute suppression.
  Future<void> _deleteSelected() async {
    if (EmergencyStop.actionsSuspended.value) {
      setState(() => _message = 'Actions suspendues par l’arrêt d’urgence : '
          'relance une analyse avant de supprimer.');
      return;
    }
    if (_selected.isEmpty) {
      setState(() => _message = 'Sélectionne au moins un fichier.');
      return;
    }
    final paths = _selected.toList();
    final visibleDuplicates = _visibleDuplicates;
    final bytes = paths.fold<int>(
      0,
      (sum, path) => sum + _sizeForPath(path, visibleDuplicates),
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer la suppression'),
        content: Text(
          '${paths.length} fichier(s) vont être supprimés définitivement, '
          'soit ${formatBytes(bytes)} affichés. '
          'Cette action est irréversible. Aucun autre fichier ne sera touché.',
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
      _message = 'Suppression de ${paths.length} fichier(s)…';
    });
    final result = await StatsService.deletePaths(paths);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.clear();
      _message = result.ok
          ? '${result.count} fichier(s) supprimé(s), '
              '${formatBytes(result.freedBytes)} libérés.'
              '${result.skipped > 0 ? ' ${result.skipped} fichier(s) ignoré(s) (whitelist ou inaccessible).' : ''}'
          : 'Suppression impossible : ${result.error}';
    });
    await _rescanAfterAction();
  }

  /// Après une action, les listes sont relues : aucune donnée affichée n'est obsolète.
  Future<void> _rescanAfterAction() async {
    if (!mounted) return;
    try {
      final duplicates = _fuzzyMode
          ? await StatsService.scanFuzzyDuplicates()
          : await StatsService.scanDuplicates();
      final large = await StatsService.scanLargeFiles();
      if (!mounted) return;
      setState(() {
        _duplicates = duplicates.items;
        _largeFiles = large.items;
        _pruneSelection();
      });
      await _loadLists();
    } catch (e, stack) {
      debugPrint('ToolsScreen._rescanAfterAction: $e\n$stack');
      if (!mounted) return;
      setState(() => _message = 'Relecture après action impossible : '
          '${_readableError(e)}. Aucune autre modification effectuée.');
    }
  }

  Future<void> _addWhitelist() async {
    final path = _whitelistController.text.trim();
    if (path.isEmpty) return;
    final next = List<String>.from(_whitelist)..add(path);
    try {
      final ok = await StatsService.setWhitelist(next);
      if (!mounted) return;
      _whitelistController.clear();
      setState(() => _message = ok
          ? 'Chemin ajouté à la whitelist : $path'
          : 'Ajout à la whitelist refusé.');
      await _loadLists();
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Ajout à la whitelist impossible : $e');
    }
  }

  Future<void> _removeWhitelist(String path) async {
    final next = _whitelist.where((p) => p != path).toList();
    try {
      final ok = await StatsService.setWhitelist(next);
      if (!mounted) return;
      setState(() => _message = ok
          ? 'Chemin retiré de la whitelist : $path'
          : 'Retrait de la whitelist refusé.');
      await _loadLists();
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Retrait de la whitelist impossible : $e');
    }
  }

  Future<void> _quarantineSelected() async {
    if (EmergencyStop.actionsSuspended.value) {
      setState(() => _message = 'Actions suspendues par l’arrêt d’urgence.');
      return;
    }
    if (_selected.isEmpty) {
      setState(() => _message = 'Sélectionne au moins un fichier.');
      return;
    }
    final paths = _selected.toList();
    setState(() {
      _busy = true;
      _message = 'Mise en quarantaine de ${paths.length} fichier(s)…';
    });
    var okCount = 0;
    final failures = <String>[];
    for (final path in paths) {
      final result = await StatsService.quarantineFile(path);
      if (result.ok) {
        okCount++;
      } else {
        failures.add(result.error ?? 'raison inconnue');
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _selected.clear();
      _message = '$okCount fichier(s) mis en quarantaine.'
          '${failures.isEmpty ? '' : ' Échecs : ${failures.join(' ; ')}'}';
    });
    await _rescanAfterAction();
  }

  Future<void> _restore(String name) async {
    setState(() => _busy = true);
    final result = await StatsService.restoreQuarantine(name);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = result.ok
          ? 'Restauré : $name'
          : 'Restauration impossible : ${result.error}';
    });
    await _loadLists();
  }

  Future<void> _export(String format) async {
    HapticSettings.tap();
    try {
      final path = await StatsService.exportLogToFile(format);
      if (!mounted) return;
      setState(() => _message = path == null
          ? 'Journal vide, rien à exporter.'
          : 'Exporté : $path');
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Export impossible : $e');
    }
  }

  Future<void> _runBenchmark() async {
    if (_benchmarkRunning) return;
    final generation = ++_operationGeneration;
    EmergencyStop.beginOperation();
    setState(() {
      _benchmarkRunning = true;
      _benchmarkCancel = false;
      _benchmarkStage = '';
      _benchmarkDone = 0;
      _benchmarkResult = '';
    });
    try {
      final result = await BenchmarkService.run(
        sizeMb: _benchmarkSizeMb,
        isCancelled: () => _benchmarkCancel,
        onProgress: (stage, done) {
          if (!mounted) return;
          setState(() {
            _benchmarkStage = switch (stage) {
              BenchmarkStage.write => 'Écriture',
              BenchmarkStage.read => 'Lecture',
              BenchmarkStage.cpu => 'CPU',
            };
            _benchmarkDone = done;
          });
        },
      );
      if (!mounted || generation != _operationGeneration) return;
      setState(() => _benchmarkResult = result.summary);
    } on BenchmarkCancelled catch (e) {
      if (!mounted) return;
      setState(() => _benchmarkResult = e.toString());
    } catch (e) {
      if (!mounted) return;
      setState(() => _benchmarkResult = 'Benchmark impossible : $e');
    } finally {
      if (mounted) setState(() => _benchmarkRunning = false);
    }
  }

  Future<void> _openHibernation() async {
    HapticSettings.tap();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const HibernationScreen(),
      ),
    );
  }

  // ---------- Scan USB / amovible via SAF ----------

  Future<void> _pickRemovable() async {
    HapticSettings.tap();
    if (_removableBusy) return;
    try {
      final picked = await RemovableService.pickTree();
      if (!mounted) return;
      setState(() {
        _removablePick = picked;
        _removableItems = <RemovableItem>[];
        _removableSelected.clear();
        _removableProgress = '';
        _removableMessage = picked == null
            ? 'Sélection annulée : aucun dossier modifié ni analysé.'
            : 'Dossier choisi : ${picked.name}. '
                '${picked.persisted ? 'Accès conservé par Android.' : 'Accès valable pour cette session uniquement.'}';
      });
    } on RemovableException catch (e) {
      if (!mounted) return;
      setState(() => _removableMessage = e.message);
    }
  }

  Future<void> _scanRemovable() async {
    final pick = _removablePick;
    if (pick == null || _removableBusy) {
      setState(() => _removableMessage = tr('Aucun dossier amovible choisi'));
      return;
    }
    HapticSettings.tap();
    final generation = ++_operationGeneration;
    EmergencyStop.beginOperation();
    setState(() {
      _removableBusy = true;
      _removableCancel = false;
      _removableItems = <RemovableItem>[];
      _removableSelected.clear();
      _removableProgress = 'Analyse en lecture seule…';
    });
    try {
      final result = await RemovableService.scan(
        uri: pick.uri,
        shouldCancel: () => _removableCancel,
        onProgress: (scanned, found) {
          if (!mounted) return;
          setState(
            () => _removableProgress =
                '$scanned fichier(s) examiné(s) · $found candidat(s)',
          );
        },
      );
      if (!mounted || generation != _operationGeneration) return;
      setState(() {
        _removableBusy = false;
        _removableProgress = '';
        _removableItems = result.items;
        _removableSelected.clear();
        if (result.error != null) {
          _removableMessage = result.error!;
        } else if (result.items.isEmpty) {
          _removableMessage = 'Aucun résidu autorisé trouvé parmi '
              '${result.scanned} fichier(s) examiné(s). '
              'Aucun fichier n’a été modifié.';
        } else {
          _removableMessage = '${result.items.length} candidat(s) trouvé(s) '
              'sur ${result.scanned} fichier(s) examiné(s). '
              'Aucun fichier n’a été supprimé.';
        }
        if (result.skipped > 0) {
          _removableMessage += ' ${result.skipped} élément(s) illisible(s) '
              'ou hors limite ignoré(s).';
        }
        if (result.truncated) {
          _removableMessage += ' Analyse arrêtée à la limite de 2000 fichiers.';
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _removableBusy = false;
        _removableProgress = '';
        _removableMessage = 'Analyse SAF impossible : $e';
      });
    }
  }

  void _cancelRemovable() {
    HapticSettings.tap();
    setState(() {
      _removableCancel = true;
      _removableProgress = 'Annulation en cours…';
    });
    RemovableService.cancel();
  }

  /// Résumé exact avant toute suppression. Les cases ne sont jamais cochées
  /// automatiquement et la confirmation reste explicite.
  Future<void> _deleteRemovableSelected() async {
    if (EmergencyStop.actionsSuspended.value) {
      setState(() => _removableMessage =
          'Actions suspendues par l’arrêt d’urgence : relance une analyse.');
      return;
    }
    if (_removableSelected.isEmpty) {
      setState(() => _removableMessage = tr('Sélectionne au moins un fichier.'));
      return;
    }
    final chosen = _removableItems
        .where((item) => _removableSelected.contains(item.uri))
        .toList();
    final bytes = chosen.fold<int>(0, (sum, item) => sum + item.size);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Confirmer la suppression')),
        content: Text(
          '${chosen.length} fichier(s) du dossier amovible vont être '
          'supprimés, soit ${formatBytes(bytes)} au total.\n\n'
          '${chosen.take(8).map((e) => '• ${e.name}').join('\n')}'
          '${chosen.length > 8 ? '\n… et ${chosen.length - 8} autre(s)' : ''}\n\n'
          'La corbeille SAF sera utilisée si Android la propose ; sinon la '
          'suppression sera définitive. Aucun autre fichier ne sera touché.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          AccessibleButton(
            label: tr('ANNULER'),
            icon: Icons.close,
            filled: false,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          AccessibleButton(
            label: tr('SUPPRIMER'),
            icon: Icons.delete_forever,
            destructive: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _removableBusy = true;
      _removableMessage = 'Suppression SAF de ${chosen.length} fichier(s)…';
    });
    final result = await RemovableService.delete(
      chosen.map((e) => e.uri).toList(),
    );
    if (!mounted) return;
    setState(() {
      _removableBusy = false;
      _removableSelected.clear();
      _removableItems.removeWhere(
        (item) => chosen.any((c) => c.uri == item.uri),
      );
      if (!result.ok) {
        _removableMessage = result.error!;
      } else {
        _removableMessage = '${result.count} fichier(s) traité(s) · '
            '${formatBytes(result.freedBytes)} libérés '
            '(${result.trashed} corbeille, ${result.deleted} suppression définitive).'
            '${result.skipped > 0 ? ' ${result.skipped} échec(s) : aucun fichier supplémentaire supprimé.' : ''}';
      }
    });
  }

  /// Transfert SAF : le dossier de destination est choisi par l'utilisateur,
  /// jamais deviné. Résumé exact avant confirmation, aucun fichier source modifié.
  Future<void> _transferRemovableSelected() async {
    if (_removableSelected.isEmpty ||
        _removableBusy ||
        EmergencyStop.actionsSuspended.value) {
      return;
    }
    final chosen = _removableItems
        .where((item) => _removableSelected.contains(item.uri))
        .toList();
    final bytes = chosen.fold<int>(0, (sum, item) => sum + item.size);
    HapticSettings.light();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Confirmer le transfert'),
        content: Text(
          '$chosen fichier(s) · ${formatBytes(bytes)} vont être copiés.\n\n'
          'Tu choisiras le dossier de destination dans le sélecteur Android. '
          'Les fichiers sources ne sont ni déplacés ni supprimés.',
          style: const TextStyle(fontSize: 13),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        actions: [
          AccessibleButton(
            label: 'ANNULER',
            icon: Icons.close,
            filled: false,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          const SizedBox(width: 12),
          AccessibleButton(
            label: 'COPIER',
            icon: Icons.copy,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _removableBusy = true;
      _removableMessage = 'Transfert SAF en cours…';
    });
    final result = await RemovableService.copy(chosen.map((e) => e.uri).toList());
    if (!mounted) return;
    setState(() {
      _removableBusy = false;
      if (result.cancelled) {
        _removableMessage = 'Transfert annulé : aucun fichier copié.';
      } else if (!result.ok) {
        _removableMessage = result.error ?? 'Transfert impossible.';
      } else {
        _removableMessage = '${result.count} fichier(s) copié(s) · '
            '${formatBytes(result.bytes)} transférés'
            '${result.failed > 0 ? ' · ${result.failed} échec(s)' : ''}.';
      }
    });
    SoundFeedback.scanCompleted();
    await PermissionHistory.record(
      'SAF (fichiers amovibles)',
      result.ok ? 'copie terminée' : 'copie non terminée',
      detail: '${result.count} fichier(s), ${result.bytes} octets',
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Carte et réparation locales',
          icon: Icons.dashboard_customize,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Voir les catégories et outils réels avec leur état, '
                'ou détecter et réparer une préférence corrompue depuis une '
                'sauvegarde locale datée.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              AccessibleButton(
                label: 'CARTE DES MODULES',
                icon: Icons.dashboard_customize,
                filled: false,
                tooltip: 'Ouvrir la carte des catégories et outils réels',
                onPressed: () {
                  HapticSettings.tap();
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const ModuleMapScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              AccessibleButton(
                label: 'RÉPARATION LOCALE',
                icon: Icons.healing,
                filled: false,
                tooltip: 'Détecter une préférence corrompue et restaurer',
                onPressed: () {
                  HapticSettings.tap();
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const LocalRepairScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        if (_message.isNotEmpty)
          SectionCard(
            title: 'Statut',
            icon: Icons.info_outline,
            child: Text(_message, style: const TextStyle(fontSize: 13)),
          ),
        SectionCard(
          title: tr('Comparateur de dossiers'),
          icon: Icons.compare_arrows,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Deux sélections SAF, comparaison en lecture seule : noms, '
                'tailles, dates et hash pour tailles égales. Aucune suppression '
                'sans résumé exact et confirmation.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              AccessibleButton(
                label: tr('OUVRIR LE COMPARATEUR'),
                icon: Icons.folder_open,
                filled: false,
                tooltip: 'Ouvrir l’écran de comparaison SAF à deux dossiers',
                onPressed: () {
                  HapticSettings.tap();
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const FolderCompareScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        SectionCard(
          title: tr('Arborescence SAF et carte thermique'),
          icon: Icons.account_tree,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Navigation dossier par dossier avec tailles réelles, '
                'mesure hors thread UI avec progression et annulation. '
                'Aucune suppression directe : seule la mise en quarantaine '
                'par déplacement est possible après confirmation.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              AccessibleButton(
                label: tr('OUVRIR L’ARBORESCENCE'),
                icon: Icons.account_tree,
                filled: false,
                tooltip: tr('Explorer un dossier choisi avec SAF'),
                onPressed: () {
                  HapticSettings.tap();
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const TreeBrowserScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
              AccessibleButton(
                label: tr('OUVRIR LA CARTE THERMIQUE'),
                icon: Icons.grid_on,
                filled: false,
                tooltip: tr('Voir les dossiers réellement les plus lourds'),
                onPressed: () {
                  HapticSettings.tap();
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const HeatmapScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        if (!_hasStorageAccess)
          SectionCard(
            title: 'Autorisation « Tous les fichiers » manquante',
            icon: Icons.lock_outline,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Sans cette autorisation Android, les dossiers publics ne '
                  'sont pas lisibles : les analyses ne renvoient aucun résultat. '
                  'Aucune autorisation n’est demandée automatiquement.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
                const SizedBox(height: 10),
                AccessibleButton(
                  label: 'OUVRIR LES RÉGLAGES ANDROID',
                  icon: Icons.open_in_new,
                  filled: false,
                  tooltip: 'Ouvrir le réglage officiel « Tous les fichiers »',
                  onPressed: () async {
                    HapticSettings.tap();
                    await StatsService.requestStorageAccess();
                    await _checkStorageAccess();
                  },
                ),
              ],
            ),
          ),
        if (_busy)
          SectionCard(
            title: 'Analyse en cours…',
            icon: Icons.hourglass_top,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  label: _progressText.isEmpty
                      ? 'Analyse en cours, lecture des dossiers publics autorisés'
                      : 'Progression réelle : $_progressText',
                  child: const LinearProgressIndicator(minHeight: 4),
                ),
                const SizedBox(height: 10),
                Text(
                  _progressText.isEmpty
                      ? 'Lecture des dossiers publics autorisés…'
                      : _progressText,
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
              ],
            ),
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
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AccessibleButton(
                    label: 'MODE HASH',
                    icon: Icons.fingerprint,
                    filled: !_fuzzyMode,
                    tooltip: 'Doublons identiques par SHA-256 (mode d’origine)',
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _fuzzyMode = false;
                            _duplicates = [];
                            _selected.clear();
                            _message = 'Mode hash sélectionné.';
                          }),
                  ),
                  AccessibleButton(
                    label: 'MODE NOMS PROCHES',
                    icon: Icons.text_fields,
                    filled: _fuzzyMode,
                    tooltip: 'Doublons flous : noms normalisés et similarité de Levenshtein',
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _fuzzyMode = true;
                            _duplicates = [];
                            _selected.clear();
                            _message =
                                'Mode noms proches : score, tailles et whitelist réels.';
                          }),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Le mode hash reste disponible. Le mode noms proches ajoute la '
                'similarité de Levenshtein sans jamais cocher de case '
                'automatiquement. Whitelist et résumé exact avant suppression.',
                style: TextStyle(fontSize: 11),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AccessibleButton(
                    label: _fuzzyMode
                        ? 'ANALYSER LES DOUBLONS FLOUS'
                        : 'ANALYSER LES DOUBLONS',
                    icon: Icons.search,
                    onPressed: _busy ? null : _scanDuplicates,
                    tooltip: _fuzzyMode
                        ? 'Rechercher des noms proches avec score et tailles réelles'
                        : 'Rechercher des fichiers identiques par SHA-256',
                  ),
                  AccessibleButton(
                    label: tr('ANNULER L’ANALYSE'),
                    icon: Icons.stop_circle,
                    filled: false,
                    tooltip: 'Demander l’arrêt de l’analyse en cours '
                        '(hash ou noms proches)',
                    onPressed: _busy ? _cancelDuplicatesScan : null,
                  ),
                ],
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
                  final paths = _asStringList(map['paths']);
                  final names = _asStringList(map['names']);
                  final first = paths.isEmpty ? '' : paths.first;
                  final score = _fuzzyMode && names.length > 1
                      ? scoreLabel(groupSimilarity(names))
                      : null;
                  final sizes = map['sizes'] is List
                      ? (map['sizes'] as List).map(_asInt).toList(growable: false)
                      : <int>[];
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
                    title: '${map['count'] ?? paths.length} doublons'
                        '${score == null ? '' : ' · similarité $score'}',
                    subtitle: sizes.isEmpty
                        ? '${formatBytes(_asInt(map['size']))} · $first'
                        : '${sizes.map(formatBytes).join(' · ')} · $first',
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
                  final path = map['path']?.toString() ?? '';
                  return AccessibleCheckboxTile(
                    value: _selected.contains(path),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _selected.add(path);
                      } else {
                        _selected.remove(path);
                      }
                    }),
                    title: map['name']?.toString() ?? 'Fichier',
                    subtitle: '${formatBytes(_asInt(map['size']))} · $path',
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
          title: 'Corbeille / quarantaine',
          icon: Icons.restore,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Android n’a pas de corbeille globale. Cette corbeille liste '
                'les fichiers réellement conservés dans la quarantaine locale '
                'de l’application.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 10),
              AccessibleButton(
                label: tr('OUVRIR LA CORBEILLE'),
                icon: Icons.delete_sweep,
                filled: false,
                tooltip: tr('Lister, restaurer ou vider la quarantaine locale'),
                onPressed: () {
                  HapticSettings.tap();
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const TrashScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              _quarantine.isEmpty
                  ? Text(
                      'Aucun fichier en quarantaine.',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.muted(context),
                      ),
                    )
                  : Column(
                      children: _quarantine
                          .map(
                            (name) => ListTile(
                              leading: Icon(
                                Icons.inventory_2,
                                color: AppColors.primary(context),
                              ),
                              title: Text(
                                name,
                                style: const TextStyle(fontSize: 12),
                              ),
                              trailing: TextButton(
                                onPressed: () => _restore(name),
                                child: Text('Restaurer'),
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ],
          ),
        ),
        SectionCard(
          title: 'Avancé',
          icon: Icons.tune,
          child: AccessibleButton(
            label: _showAdvanced
                ? 'MASQUER LES OUTILS AVANCÉS'
                : 'AFFICHER LES OUTILS AVANCÉS',
            icon: _showAdvanced ? Icons.expand_less : Icons.expand_more,
            filled: false,
            tooltip: 'La synchronisation LAN n’est plus affichée dans la liste principale',
            onPressed: () => setState(() => _showAdvanced = !_showAdvanced),
          ),
        ),
        if (_showAdvanced)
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
        SectionCard(
          title: 'Benchmark local (annulable)',
          icon: Icons.speed,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Écrit puis relit un fichier temporaire de 8 ou 32 Mo dans '
                'Téléchargements/The Golden Clean/benchmark, puis exécute une '
                'boucle CPU via compute(). Durées et débits réels uniquement, '
                'aucun score comparatif. Le fichier est supprimé à la fin.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final size in BenchmarkService.sizeOptions)
                    AccessibleButton(
                      label: '$size Mo',
                      icon: Icons.storage,
                      filled: _benchmarkSizeMb == size,
                      tooltip: 'Taille du fichier de test : $size Mo',
                      onPressed: _benchmarkRunning
                          ? null
                          : () => setState(() => _benchmarkSizeMb = size),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  AccessibleButton(
                    label: 'LANCER',
                    icon: Icons.play_arrow,
                    busy: _benchmarkRunning,
                    onPressed: _runBenchmark,
                    tooltip: 'Mesurer écriture, lecture et CPU sur cet appareil',
                  ),
                  AccessibleButton(
                    label: 'ANNULER',
                    icon: Icons.stop,
                    filled: false,
                    onPressed: _benchmarkRunning
                        ? () => setState(() => _benchmarkCancel = true)
                        : null,
                    tooltip: 'Arrêter le benchmark et supprimer le fichier temporaire',
                  ),
                ],
              ),
              if (_benchmarkRunning) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: _benchmarkStage == 'CPU'
                      ? (_benchmarkDone / 8).clamp(0.0, 1.0)
                      : null,
                  minHeight: 4,
                ),
                const SizedBox(height: 8),
                Text(
                  '$_benchmarkStage · '
                  '${_benchmarkStage == 'CPU' ? '$_benchmarkDone/8 blocs' : '$_benchmarkDone octets'}',
                  style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
                ),
              ],
              if (_benchmarkResult.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  _benchmarkResult,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ],
          ),
        ),
        SectionCard(
          title: tr('Analyse USB / OTG / amovible (SAF)'),
          icon: Icons.usb,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                label: usbOtgMessage(_otg),
                child: Text(
                  usbOtgMessage(_otg),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _otg.massStorage
                        ? AppColors.mint(context)
                        : AppColors.muted(context),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              AccessibleButton(
                label: 'RÉACTUALISER L’ÉTAT OTG',
                icon: Icons.refresh,
                filled: false,
                tooltip: 'Relire l’état USB via UsbManager',
                onPressed: _checkOtg,
              ),
              const SizedBox(height: 12),
              Text(
                tr('Android n’autorise pas l’énumération silencieuse des clés USB. '
                    'Choisis toi-même un dossier amovible (SD, USB) via le '
                    'sélecteur Android. Analyse en lecture seule, whitelist '
                    'stricte des résidus, limite 2000 fichiers, annulation '
                    'possible. Aucune suppression sans résumé exact et '
                    'confirmation.'),
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AccessibleButton(
                    label: tr('CHOISIR UN DOSSIER AMOVIBLE'),
                    icon: Icons.folder_open,
                    filled: false,
                    tooltip: tr('Ouvrir le sélecteur Android SAF'),
                    onPressed: _removableBusy ? null : _pickRemovable,
                  ),
                  AccessibleButton(
                    label: tr('ANALYSER'),
                    icon: Icons.search,
                    filled: false,
                    tooltip: tr('Analyser le dossier choisi en lecture seule'),
                    onPressed: _removableBusy || _removablePick == null
                        ? null
                        : _scanRemovable,
                  ),
                  AccessibleButton(
                    label: tr('ANNULER L’ANALYSE'),
                    icon: Icons.cancel,
                    filled: false,
                    tooltip: tr('Arrêter l’analyse en cours'),
                    onPressed: _removableBusy ? _cancelRemovable : null,
                  ),
                  AccessibleButton(
                    label: tr('TRANSFÉRER LA SÉLECTION'),
                    icon: Icons.copy,
                    filled: false,
                    tooltip: tr('Copier via SAF après résumé exact et confirmation'),
                    onPressed: _removableBusy || _removableSelected.isEmpty
                        ? null
                        : _transferRemovableSelected,
                  ),
                  AccessibleButton(
                    label: tr('SUPPRIMER LA SÉLECTION'),
                    icon: Icons.delete_forever,
                    destructive: true,
                    tooltip: tr('Supprimer après résumé exact et confirmation'),
                    onPressed: _removableBusy || _removableSelected.isEmpty
                        ? null
                        : _deleteRemovableSelected,
                  ),
                ],
              ),
              if (_removablePick != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Dossier : ${_removablePick!.name}'
                  '${_removablePick!.persisted ? '' : ' (accès session uniquement)'}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink(context),
                  ),
                ),
              ],
              if (_removableProgress.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _removableProgress,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.primary(context),
                  ),
                ),
              ],
              if (_removableItems.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final item in _removableItems)
                  AccessibleCheckboxTile(
                    value: _removableSelected.contains(item.uri),
                    onChanged: (checked) => setState(() {
                      if (checked == true) {
                        _removableSelected.add(item.uri);
                      } else {
                        _removableSelected.remove(item.uri);
                      }
                    }),
                    title: item.name,
                    subtitle: '${formatBytes(item.size)} · SAF',
                    icon: Icons.insert_drive_file,
                  ),
              ],
              if (_removableMessage.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _removableMessage,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ],
          ),
        ),
        SectionCard(
          title: tr('Hibernation des applications'),
          icon: Icons.apps,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Liste réelle des processus en arrière-plan et, si tu actives '
                'l’accès aux usages, des applications récemment actives. '
                'Sans root, l’arrêt est best-effort : Android peut refuser. '
                'Aucun processus système ni application de sécurité n’est touché.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              AccessibleButton(
                label: 'OUVRIR L’HIBERNATION',
                icon: Icons.open_in_new,
                filled: false,
                tooltip: 'Ouvrir l’écran de suivi en temps réel',
                onPressed: _openHibernation,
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
