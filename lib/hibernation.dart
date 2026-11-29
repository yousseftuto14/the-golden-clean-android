import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'emergency_stop.dart';
import 'ui_kit.dart';
import 'widgets.dart';

const String kHibernationIgnoredKey = 'hibernation_ignored_v1';
const String kHibernationSelectedKey = 'hibernation_selected_v1';
const int kHibernationMaxIgnored = 100;
const Duration kHibernationRefreshInterval = Duration(seconds: 5);

/// Métadonnées légères : aucune icône, aucun bitmap, aucune donnée inventée.
@immutable
class HibernationApp {
  final String packageName;
  final String label;
  final double memoryMb;
  final String state;
  final int pid;
  final String source;
  final int lastUsed;
  final bool isSystemApp;
  final bool isRunningCandidate;
  final bool isProtected;
  final bool stopped;
  final String category;

  const HibernationApp({
    required this.packageName,
    required this.label,
    required this.memoryMb,
    required this.state,
    required this.pid,
    required this.source,
    required this.lastUsed,
    required this.isSystemApp,
    required this.isRunningCandidate,
    required this.isProtected,
    required this.stopped,
    required this.category,
  });

  factory HibernationApp.fromMap(Map<String, dynamic> map) => HibernationApp(
        packageName: (map['packageName'] as String?) ?? '',
        label: (map['appName'] as String?) ?? (map['label'] as String?) ?? '',
        memoryMb: (map['memoryMb'] as num?)?.toDouble() ?? 0.0,
        state: (map['state'] as String?) ?? 'inconnu',
        pid: (map['pid'] as num?)?.toInt() ?? 0,
        source: (map['source'] as String?) ?? 'inconnu',
        lastUsed: (map['lastUsed'] as num?)?.toInt() ?? 0,
        isSystemApp: map['isSystemApp'] == true,
        isRunningCandidate: map['isRunningCandidate'] == true,
        isProtected: map['isProtected'] == true,
        stopped: map['stopped'] == true,
        category: (map['category'] as String?) ?? 'inconnue',
      );

  bool get selectable => isRunningCandidate && !isProtected && !stopped;
}

/// « Tout sélectionner » : fonction pure, sans limite arbitraire, qui écarte
/// strictement les applications protégées et la liste « Ignorer ».
List<String> selectAllEligible(
  Iterable<HibernationApp> apps,
  Iterable<String> ignored,
) {
  final excluded = ignored.toSet();
  return apps
      .where((app) => app.selectable && !excluded.contains(app.packageName))
      .map((app) => app.packageName)
      .toList();
}

@immutable
class MemoryStatus {
  final int totalMb;
  final int availableMb;
  final int thresholdMb;
  final int percentUsed;
  final bool lowMemory;

  const MemoryStatus({
    required this.totalMb,
    required this.availableMb,
    required this.thresholdMb,
    required this.percentUsed,
    required this.lowMemory,
  });

  factory MemoryStatus.fromMap(Map<String, dynamic> map) => MemoryStatus(
        totalMb: (map['totalMb'] as num?)?.toInt() ?? 0,
        availableMb: (map['availableMb'] as num?)?.toInt() ?? 0,
        thresholdMb: (map['thresholdMb'] as num?)?.toInt() ?? 0,
        percentUsed: (map['percentUsed'] as num?)?.toInt() ?? 0,
        lowMemory: map['lowMemory'] == true,
      );
}

@immutable
class HibernationAutoConfig {
  final bool accessibilityGranted;
  final bool overlayGranted;
  final bool auto;
  final bool running;
  final bool canTurnScreenOff;
  final bool adbMode;
  final List<String> selected;
  final List<String> ignored;
  final String journal;

  const HibernationAutoConfig({
    required this.accessibilityGranted,
    required this.overlayGranted,
    required this.auto,
    required this.running,
    required this.canTurnScreenOff,
    required this.adbMode,
    required this.selected,
    required this.ignored,
    required this.journal,
  });

  factory HibernationAutoConfig.fromMap(Map<String, dynamic> map) =>
      HibernationAutoConfig(
        accessibilityGranted: map['accessibilityGranted'] == true,
        overlayGranted: map['overlayGranted'] == true,
        auto: map['auto'] == true,
        running: map['running'] == true,
        canTurnScreenOff: map['canTurnScreenOff'] == true,
        adbMode: map['adbMode'] == true,
        selected: (map['selected'] as List?)?.map((e) => e.toString()).toList() ??
            <String>[],
        ignored: (map['ignored'] as List?)?.map((e) => e.toString()).toList() ??
            <String>[],
        journal: (map['journal'] as String?) ?? '',
      );
}

@immutable
class ForceStopResult {
  final String packageName;
  final String status;
  final String message;

  const ForceStopResult({
    required this.packageName,
    required this.status,
    required this.message,
  });

  factory ForceStopResult.fromMap(Map<String, dynamic> map) => ForceStopResult(
        packageName: (map['packageName'] as String?) ?? '',
        status: (map['status'] as String?) ?? 'inconnu',
        message: (map['message'] as String?) ?? '',
      );
}

/// Pont natif dédié. Aucun canal existant n'est modifié.
class HibernationService {
  HibernationService._();

  static const MethodChannel _channel =
      MethodChannel('com.youssef.tuto14/hibernation');
  static const EventChannel _progress =
      EventChannel('com.youssef.tuto14/force-stop-progress');

  static Map<String, dynamic> _stringMap(dynamic raw) => raw is Map
      ? raw.map((k, v) => MapEntry<String, dynamic>(k.toString(), v))
      : <String, dynamic>{};

  static Stream<Map<String, dynamic>> get forceStopProgress =>
      _progress.receiveBroadcastStream().map(_stringMap);

  static Future<List<HibernationApp>> getApps() async {
    try {
      final map = _stringMap(
        await _channel.invokeMapMethod<dynamic, dynamic>('getBackgroundApps'),
      );
      final apps = (map['items'] as List?)
              ?.whereType<Map<dynamic, dynamic>>()
              .map((m) => HibernationApp.fromMap(_stringMap(m)))
              .toList() ??
          <HibernationApp>[];
      return List<HibernationApp>.unmodifiable(apps);
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? 'Analyse impossible.');
    }
  }

  static Future<MemoryStatus> getMemoryInfo() async {
    try {
      return MemoryStatus.fromMap(
        _stringMap(
          await _channel.invokeMapMethod<dynamic, dynamic>('getMemoryInfo'),
        ),
      );
    } catch (e) {
      return const MemoryStatus(
        totalMb: 0,
        availableMb: 0,
        thresholdMb: 0,
        percentUsed: 0,
        lowMemory: false,
      );
    }
  }

  static Future<HibernationAutoConfig> getAutoConfig() async {
    try {
      return HibernationAutoConfig.fromMap(
        _stringMap(
          await _channel.invokeMapMethod<dynamic, dynamic>('getAutoConfig'),
        ),
      );
    } catch (e) {
      return const HibernationAutoConfig(
        accessibilityGranted: false,
        overlayGranted: false,
        auto: false,
        running: false,
        canTurnScreenOff: false,
        adbMode: false,
        selected: <String>[],
        ignored: <String>[],
        journal: '',
      );
    }
  }

  static Future<bool> hasUsageAccess() async {
    try {
      return await _channel.invokeMethod<bool>('hasUsageAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> isAccessibilityGranted() async {
    try {
      return await _channel.invokeMethod<bool>('isAccessibilityGranted') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAccessibilitySettings() async {
    try {
      return await _channel.invokeMethod<bool>('openAccessibilitySettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Tente d'ouvrir la fiche du service. Android peut n'ouvrir que la liste :
  /// le guide d'accessibilité l'indique alors honnêtement à l'utilisateur.
  static Future<bool> openAccessibilityServiceSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openAccessibilityServiceSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openUsageAccessSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openUsageAccessSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> canDrawOverlays() async {
    try {
      return await _channel.invokeMethod<bool>('canDrawOverlays') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openOverlaySettings() async {
    try {
      return await _channel.invokeMethod<bool>('openOverlaySettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> setAutoHibernate(bool enabled) async {
    try {
      return await _channel.invokeMethod<bool>(
            'setAutoHibernate', {'enabled': enabled},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> setSelectedPackages(List<String> packages) async {
    try {
      return await _channel.invokeMethod<bool>(
            'setSelectedPackages', {'packages': packages},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> setIgnoredPackages(List<String> packages) async {
    try {
      return await _channel.invokeMethod<bool>(
            'setIgnoredPackages', {'packages': packages},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<ForceStopResult>> forceStopPackages(
    List<String> packages,
  ) async {
    try {
      final list = await _channel.invokeListMethod<dynamic>(
            'forceStopPackages', {'packages': packages},
          ) ??
          [];
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map((m) => ForceStopResult.fromMap(_stringMap(m)))
          .toList(growable: false);
    } on PlatformException catch (e) {
      return [
        ForceStopResult(
          packageName: '',
          status: 'échec',
          message: e.message ?? 'Arrêt impossible.',
        ),
      ];
    }
  }

  static Future<void> cancelForceStop() async {
    try {
      await _channel.invokeMethod<bool>('cancelForceStop');
    } catch (_) {}
  }

  static Future<bool> takeOpenRequest() async {
    try {
      return await _channel.invokeMethod<bool>('takeOpenRequest') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<String> kill(String packageName) async {
    if (packageName.isEmpty) return 'Nom de paquet invalide.';
    try {
      final map = _stringMap(
        await _channel.invokeMapMethod<dynamic, dynamic>(
          'killBackgroundProcesses', {'packageName': packageName},
        ),
      );
      final error = map['error'];
      if (error is String && error.trim().isNotEmpty) return error;
      return map['ok'] == true
          ? 'Demande envoyée à Android (arrêt non garanti).'
          : 'Demande refusée.';
    } on PlatformException catch (e) {
      return e.message ?? 'Arrêt impossible.';
    }
  }

  static Future<bool> openAppSettings(String packageName) async {
    try {
      return await _channel.invokeMethod<bool>(
            'openAppSettings', {'packageName': packageName},
          ) ??
          false;
    } catch (_) {
      return false;
    }
  }
}

/// Persistance locale des sélections et de la liste d'ignorance.
class HibernationSettings {
  HibernationSettings._();

  static final ValueNotifier<List<String>> ignored =
      ValueNotifier<List<String>>(const <String>[]);
  static final ValueNotifier<List<String>> selected =
      ValueNotifier<List<String>>(const <String>[]);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      ignored.value = List<String>.unmodifiable(
        (prefs.getStringList(kHibernationIgnoredKey) ?? <String>[])
            .where((s) => s.isNotEmpty)
            .take(kHibernationMaxIgnored),
      );
      selected.value = List<String>.unmodifiable(
        prefs.getStringList(kHibernationSelectedKey) ?? <String>[],
      );
    } catch (e) {
      debugPrint('HibernationSettings.load: $e');
    }
  }

  static Future<bool> setIgnored(List<String> values) async {
    final next = values.where((s) => s.isNotEmpty).toSet().toList();
    ignored.value = List<String>.unmodifiable(next);
    await HibernationService.setIgnoredPackages(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setStringList(kHibernationIgnoredKey, next);
    } catch (e) {
      debugPrint('HibernationSettings.setIgnored: $e');
      return false;
    }
  }

  static Future<bool> setSelected(List<String> values) async {
    final next = values.where((s) => s.isNotEmpty).toSet().toList();
    selected.value = List<String>.unmodifiable(next);
    await HibernationService.setSelectedPackages(next);
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setStringList(kHibernationSelectedKey, next);
    } catch (e) {
      debugPrint('HibernationSettings.setSelected: $e');
      return false;
    }
  }
}

class HibernationScreen extends StatefulWidget {
  const HibernationScreen({super.key});

  @override
  State<HibernationScreen> createState() => _HibernationScreenState();
}

class _HibernationScreenState extends State<HibernationScreen> {
  List<HibernationApp> _apps = <HibernationApp>[];
  HibernationAutoConfig _config = const HibernationAutoConfig(
    accessibilityGranted: false,
    overlayGranted: false,
    auto: false,
    running: false,
    canTurnScreenOff: false,
    adbMode: false,
    selected: <String>[],
    ignored: <String>[],
    journal: '',
  );
  MemoryStatus _memory = const MemoryStatus(
    totalMb: 0,
    availableMb: 0,
    thresholdMb: 0,
    percentUsed: 0,
    lowMemory: false,
  );
  bool _usageAccess = false;
  bool _loading = false;
  String _message = '';
  String _progressState = '';
  List<ForceStopResult> _results = <ForceStopResult>[];
  DateTime _updated = DateTime.now();
  int _operationGeneration = 0;
  Timer? _timer;
  StreamSubscription<Map<String, dynamic>>? _progressSubscription;

  @override
  void initState() {
    super.initState();
    HibernationSettings.load();
    _progressSubscription = HibernationService.forceStopProgress.listen((event) {
      if (!mounted) return;
      setState(() => _progressState = '${event['state'] ?? ''} · ${event['packageName'] ?? ''}');
    });
    EmergencyStop.register('hibernation', _emergencyCancel);
    _refresh();
    _timer = Timer.periodic(
      kHibernationRefreshInterval,
      (_) => _refresh(automatic: true),
    );
  }

  Future<void> _emergencyCancel() async {
    _operationGeneration++;
    // Le state machine natif est la source de vérité de l'hibernation.
    await HibernationService.cancelForceStop();
    if (!mounted) return;
    setState(() {
      _progressState = '';
      _message = 'Hibernation annulée : aucune nouvelle application arrêtée.';
    });
  }

  @override
  void dispose() {
    EmergencyStop.unregister('hibernation');
    _timer?.cancel();
    _progressSubscription?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool automatic = false}) async {
    if (_loading) return;
    if (!automatic && mounted) setState(() => _loading = true);
    final appsFuture = HibernationService.getApps();
    final configFuture = HibernationService.getAutoConfig();
    final memoryFuture = HibernationService.getMemoryInfo();
    final usageFuture = HibernationService.hasUsageAccess();
    final apps = await appsFuture;
    final config = await configFuture;
    final memory = await memoryFuture;
    final usage = await usageFuture;
    if (!mounted) return;
    setState(() {
      _apps = apps;
      _config = config;
      _memory = memory;
      _usageAccess = usage;
      _loading = false;
      _updated = DateTime.now();
    });
  }

  String get _lastUpdate =>
      '${_updated.hour.toString().padLeft(2, '0')}:'
      '${_updated.minute.toString().padLeft(2, '0')}:'
      '${_updated.second.toString().padLeft(2, '0')}';

  Future<void> _enableAccess() async {
    HapticSettings.tap();
    final ok = await HibernationService.openAccessibilitySettings();
    if (!mounted) return;
    setState(() => _message = ok
        ? 'Réglages d’accessibilité ouverts. Active le service toi-même.'
        : 'Ouverture impossible.');
  }

  Future<void> _enableOverlay() async {
    HapticSettings.tap();
    final ok = await HibernationService.openOverlaySettings();
    if (!mounted) return;
    setState(() => _message = ok
        ? 'Réglage « Afficher par-dessus » ouvert. Accorde-le toi-même.'
        : 'Ouverture impossible.');
  }

  Future<void> _toggleAuto(bool value) async {
    if (value && !_config.accessibilityGranted) {
      setState(() => _message = 'Active d’abord le service d’accessibilité.');
      return;
    }
    if (value && !_config.overlayGranted) {
      setState(() => _message = 'Accorde la permission « Afficher par-dessus » '
          'pour afficher l’écran d’attente avec bouton Annuler.');
      return;
    }
    await HibernationService.setAutoHibernate(value);
    await _refresh(automatic: true);
    if (!mounted) return;
    setState(() => _message = value
        ? 'Hibernation à l’extinction de l’écran activée. '
            'Les applications critiques et la liste « Ignorer » sont exclues.'
        : 'Hibernation automatique désactivée.');
  }

  /// « Tout sélectionner » : toutes les applications sélectionnables, sans
  /// limite arbitraire, mais JAMAIS les exclusions strictes (protégées par le
  /// garde-fou natif) ni la liste « Ignorer » de l'utilisateur.
  Future<void> _selectAll() async {
    final candidates = selectAllEligible(_apps, HibernationSettings.ignored.value);
    await HibernationSettings.setSelected(candidates);
    if (!mounted) return;
    setState(() => _message = candidates.isEmpty
        ? 'Aucune application sélectionnable : toutes sont protégées, '
            'ignorées ou déjà arrêtées.'
        : '$candidates application(s) cochée(s). Les exclusions (lanceur, '
            'clavier, accessibilité, GMS, alarmes, messagerie, cette app) '
            'restent intactes. Vérifie avant d’hiberner.');
  }

  Future<void> _stopSelection() async {
    if (EmergencyStop.actionsSuspended.value) {
      if (mounted) {
        setState(
          () => _message = 'Actions suspendues par l’arrêt d’urgence : '
              'relance une analyse avant d’arrêter des applications.',
        );
      }
      return;
    }
    final selection = HibernationSettings.selected.value
        .where((p) => !HibernationSettings.ignored.value.contains(p))
        .toList();
    if (selection.isEmpty) {
      setState(() => _message = 'Sélectionne au moins une application.');
      return;
    }
    HapticSettings.tap();
    final generation = ++_operationGeneration;
    EmergencyStop.beginOperation();
    setState(() {
      _message = 'Arrêt séquentiel en cours… '
          'Écran éteint = opération en cours, jamais silencieuse sans root.';
      _progressState = '';
      _results = <ForceStopResult>[];
    });
    final results = await HibernationService.forceStopPackages(selection);
    if (!mounted || generation != _operationGeneration) return;
    setState(() {
      _results = results;
      _message = '${results.length} résultat(s) réel(s) obtenu(s).';
    });
    await _refresh(automatic: true);
  }

  Future<void> _ignore(HibernationApp app) async {
    final next = List<String>.from(HibernationSettings.ignored.value)
      ..add(app.packageName);
    final ok = await HibernationSettings.setIgnored(next);
    if (!mounted) return;
    setState(() => _message = ok
        ? '${app.label} ajoutée à la liste « Ignorer ».'
        : 'Enregistrement de la liste impossible.');
  }

  Future<void> _unignore(String package) async {
    final next = HibernationSettings.ignored.value
        .where((p) => p != package)
        .toList();
    await HibernationSettings.setIgnored(next);
    await HibernationService.setSelectedPackages(
      List<String>.from(HibernationSettings.selected.value)..add(package),
    );
  }

  Future<void> _killBestEffort(HibernationApp app) async {
    HapticSettings.tap();
    final message = await HibernationService.kill(app.packageName);
    if (!mounted) return;
    setState(() => _message = '${app.label} : $message');
    await _refresh(automatic: true);
  }

  @override
  Widget build(BuildContext context) {
    final ignored = HibernationSettings.ignored.value;
    final selected = HibernationSettings.selected.value;
    final visible = _apps.where((a) => !ignored.contains(a.packageName)).toList();
    final journalLines = _config.journal
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .take(8)
        .toList();
    final statusByPackage = <String, ForceStopResult>{
      for (final r in _results) r.packageName: r,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Hibernation'),
        actions: [
          AccessibleIconButton(
            icon: Icons.refresh,
            label: 'Actualiser la liste des applications',
            color: const Color(0xFFFFF9E6),
            onPressed: _loading ? null : () => _refresh(),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Limites et honnêteté',
            icon: Icons.info_outline,
            child: Text(
              'Sans root, Android peut refuser ; l’application n’installe pas '
              'en silence, ne vide pas le cache privé des autres applications '
              'et ne touche pas aux processus système critiques (alarmes, '
              'messagerie, téléphone, sécurité). Une hibernation bloque la '
              'messagerie, les alarmes et les notifications push jusqu’à la '
              'réouverture de l’application concernée.\n\n'
              'Dernière mise à jour : $_lastUpdate · actualisation toutes les '
              '5 s tant que cet écran est ouvert.',
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            ),
          ),
          SectionCard(
            title: 'Moniteur RAM réel',
            icon: Icons.memory,
            child: Text(
              _memory.totalMb == 0
                  ? 'Mémoire indisponible.'
                  : 'Total : ${_memory.totalMb} Mo · disponible : '
                      '${_memory.availableMb} Mo · seuil système : '
                      '${_memory.thresholdMb} Mo · utilisée : '
                      '${_memory.percentUsed} %'
                      '${_memory.lowMemory ? ' · mémoire faible' : ''}',
              style: const TextStyle(fontSize: 13),
            ),
          ),
          SectionCard(
            title: 'Service d’accessibilité',
            icon: Icons.accessibility_new,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _config.accessibilityGranted
                      ? 'Activé : l’arrêt passe par la fiche système et la '
                          'confirmation est vérifiée. Aucune donnée collectée.'
                      : 'Non activé : aucun arrêt via les réglages système '
                          'n’est possible. Aucune autorisation n’est demandée '
                          'automatiquement.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
                const SizedBox(height: 10),
                AccessibleButton(
                  label: _config.accessibilityGranted
                      ? 'OUVRIR LES RÉGLAGES'
                      : 'ACTIVER LE SERVICE',
                  icon: Icons.open_in_new,
                  filled: false,
                  tooltip: 'Ouvrir le réglage Android du service d’accessibilité',
                  onPressed: _enableAccess,
                ),
              ],
            ),
          ),
          SectionCard(
            title: 'Hibernation auto à l’extinction de l’écran',
            icon: Icons.auto_awesome,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccessibleSwitchTile(
                  value: _config.auto,
                  onChanged: _toggleAuto,
                  title: 'Hibernation automatique',
                  subtitle: 'Uniquement avec le service d’accessibilité actif '
                      'et une sélection explicite. Écran éteint = opération en cours.',
                  icon: Icons.nightlight_round,
                ),
                if (_config.running)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Opération en cours (écran éteint).',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.primary(context),
                      ),
                    ),
                  ),
                if (_config.auto && !_config.overlayGranted) ...[
                  const SizedBox(height: 8),
                  AccessibleButton(
                    label: 'AUTORISER L’ÉCRAN D’ATTENTE',
                    icon: Icons.layers,
                    filled: false,
                    tooltip: 'Accorder « Afficher par-dessus » pour afficher Annuler',
                    onPressed: _enableOverlay,
                  ),
                ],
                if (_config.canTurnScreenOff)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Option « éteindre l’écran après » disponible : permission '
                      'système réellement accordée.',
                      style: TextStyle(fontSize: 11),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Option « éteindre l’écran après » masquée : '
                      'WRITE_SECURE_SETTINGS '
                      'n’est pas accordée à une application normale.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppColors.muted(context),
                      ),
                    ),
                  ),
                if (_config.adbMode)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Mode ADB/Shizuku détecté comme réellement disponible.',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
          if (!_usageAccess)
            SectionCard(
              title: 'Applications récentes masquées',
              icon: Icons.visibility_off,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'PACKAGE_USAGE_STATS n’est pas activé : seules les données '
                    'déjà observées localement sont affichées.',
                    style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                  ),
                  const SizedBox(height: 10),
                  AccessibleButton(
                    label: 'ACTIVER DANS LES RÉGLAGES',
                    icon: Icons.open_in_new,
                    filled: false,
                    tooltip: 'Ouvrir le réglage Android d’accès aux usages',
                    onPressed: () async {
                      HapticSettings.tap();
                      await HibernationService.openUsageAccessSettings();
                    },
                  ),
                ],
              ),
            ),
          SectionCard(
            title: 'Sélection et actions',
            icon: Icons.apps,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${selected.length} application(s) sélectionnée(s) sur '
                  '${_apps.length} analysée(s). Aucune case n’est cochée '
                  'automatiquement au premier scan. « Hiberner » ouvre la fiche '
                  'système de chaque application et vérifie l’arrêt réel.',
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AccessibleButton(
                      label: 'TOUT SÉLECTIONNER',
                      icon: Icons.select_all,
                      filled: false,
                      tooltip: 'Cocher toutes les applications autorisées, hors exclusions',
                      onPressed: _selectAll,
                    ),
                    AccessibleButton(
                      label: 'HIBERNER LA SÉLECTION',
                      icon: Icons.power_settings_new,
                      tooltip: 'Forcer l’arrêt séquentiel vérifié via le service d’accessibilité',
                      onPressed: _config.accessibilityGranted && selected.isNotEmpty
                          ? _stopSelection
                          : null,
                    ),
                    if (_config.accessibilityGranted && selected.isNotEmpty)
                      AccessibleButton(
                        label: 'ANNULER',
                        icon: Icons.stop,
                        filled: false,
                        tooltip: 'Annuler la file séquentielle en cours',
                        onPressed: HibernationService.cancelForceStop,
                      ),
                  ],
                ),
                if (_progressState.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(minHeight: 4),
                  const SizedBox(height: 6),
                  Text(_progressState, style: const TextStyle(fontSize: 11)),
                ],
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_message, style: const TextStyle(fontSize: 12)),
                ],
              ],
            ),
          ),
          if (_results.isNotEmpty)
            SectionCard(
              title: 'Résultats réels',
              icon: Icons.fact_check,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final result in _results) ...[
                    Text(
                      '${result.packageName} · ${result.status} · ${result.message}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    const SizedBox(height: 4),
                  ],
                ],
              ),
            ),
          SectionCard(
            title: 'Applications analysées (${visible.length})',
            icon: Icons.list_alt,
            child: _loading && _apps.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : visible.isEmpty
                    ? Text(
                        'Aucune application observable via Android.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.muted(context),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final app in visible) ...[
                            _AppRow(
                              app: app,
                              selected: selected.contains(app.packageName),
                              result: statusByPackage[app.packageName],
                              onChanged: app.selectable
                                  ? (checked) async {
                                      final next = List<String>.from(selected);
                                      if (checked == true) {
                                        if (!next.contains(app.packageName)) {
                                          next.add(app.packageName);
                                        }
                                      } else {
                                        next.remove(app.packageName);
                                      }
                                      await HibernationSettings.setSelected(next);
                                      if (mounted) setState(() {});
                                    }
                                  : null,
                              onKill: () => _killBestEffort(app),
                              onSettings: () async {
                                HapticSettings.tap();
                                await HibernationService.openAppSettings(
                                  app.packageName,
                                );
                              },
                              onIgnore: () => _ignore(app),
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ),
          ),
          SectionCard(
            title: 'Ignorées (${ignored.length})',
            icon: Icons.block,
            child: ignored.isEmpty
                ? Text(
                    'Aucune application ignorée.',
                    style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final package in ignored) ...[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                package,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                            AccessibleIconButton(
                              icon: Icons.restore,
                              label: 'Retirer $package de la liste Ignorer',
                              onPressed: () => _unignore(package),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                      ],
                    ],
                  ),
          ),
          SectionCard(
            title: 'Journal local des résultats réels',
            icon: Icons.history,
            child: journalLines.isEmpty
                ? const Text(
                    'Aucune opération enregistrée.',
                    style: TextStyle(fontSize: 12),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final line in journalLines) ...[
                        Text(line, style: const TextStyle(fontSize: 11)),
                        const SizedBox(height: 4),
                      ],
                    ],
                  ),
          ),
          SectionCard(
            title: 'Widget',
            icon: Icons.widgets,
            child: Text(
              'Un widget « Hibernation » peut être ajouté depuis le lanceur. '
              'Il déclenche les applications sélectionnées uniquement si le '
              'service d’accessibilité est actif ; sinon il ouvre cet écran.',
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            ),
          ),
        ],
      ),
    );
  }
}

class _AppRow extends StatelessWidget {
  final HibernationApp app;
  final bool selected;
  final ForceStopResult? result;
  final ValueChanged<bool?>? onChanged;
  final VoidCallback onKill;
  final VoidCallback onSettings;
  final VoidCallback onIgnore;

  const _AppRow({
    required this.app,
    required this.selected,
    required this.result,
    required this.onChanged,
    required this.onKill,
    required this.onSettings,
    required this.onIgnore,
  });

  @override
  Widget build(BuildContext context) {
    final status = result?.status ??
        (app.stopped
            ? 'arrêtée'
            : (app.isProtected
                ? 'protégée'
                : (app.category.isEmpty ? 'inconnu' : app.category)));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.backgroundDeep(context),
        border: Border.all(color: AppColors.outline(context)),
        borderRadius: BorderRadius.circular(
          AppColors.cornerRadius(context, 12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AccessibleCheckboxTile(
            value: selected,
            onChanged: onChanged,
            title: app.label,
            subtitle: '${app.packageName} · $status · '
                '${app.memoryMb.toStringAsFixed(1)} Mo · source : ${app.source}',
            icon: Icons.apps,
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AccessibleButton(
                label: 'ARRÊTER',
                icon: Icons.power_settings_new,
                filled: false,
                tooltip: 'Demande best-effort à Android',
                onPressed: app.stopped || app.isProtected ? null : onKill,
              ),
              AccessibleButton(
                label: 'PARAMÈTRES',
                icon: Icons.settings,
                filled: false,
                tooltip: 'Ouvrir la fiche système de l’application',
                onPressed: onSettings,
              ),
              AccessibleButton(
                label: 'IGNORER',
                icon: Icons.block,
                filled: false,
                tooltip: 'Exclure cette application de toute action',
                onPressed: onIgnore,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
