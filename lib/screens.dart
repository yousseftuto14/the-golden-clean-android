import 'dart:async';

import 'package:flutter/material.dart';

import 'clean_calendar.dart';
import 'clean_history.dart';
import 'compact_mode.dart';
import 'clean_profiles.dart';
import 'accessibility_guide.dart';
import 'config.dart';
import 'contextual_suggestions.dart';
import 'custom_labels.dart';
import 'dashboard_order.dart';
import 'dyslexia.dart';
import 'emergency_stop.dart';
import 'favorites.dart';
import 'freed_chart.dart';
import 'gpg_card.dart';
import 'hibernation.dart';
import 'html_report.dart';
import 'i18n.dart';
import 'live_meters.dart';
import 'models.dart';
import 'module_map.dart';
import 'offline_mode.dart';
import 'permission_history.dart';
import 'permission_history_screen.dart';
import 'process_search.dart';
import 'permissions.dart';
import 'photo_background.dart';
import 'services.dart';
import 'session_timer.dart';
import 'sound_feedback.dart';
import 'settings_history_screen.dart';
import 'state.dart';
import 'suggestion_history.dart';
import 'theme.dart';
import 'ui_kit.dart';
import 'update_assistant.dart';
import 'update_dialog.dart';
import 'version_compare_screen.dart';
import 'version_history.dart';
import 'widgets.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DeviceStats _stats = const DeviceStats();
  final List<double> _cpuHistory = List<double>.filled(24, 0.0, growable: true);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final s = await StatsService.getStats();
    if (!mounted) return;
    setState(() {
      _stats = s;
      _cpuHistory.add(s.cpuPercent);
      if (_cpuHistory.length > 24) _cpuHistory.removeAt(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final usedStorage = (_stats.totalStorage - _stats.freeStorage).clamp(
      0,
      1 << 60,
    );
    // Cartes réelles, une seule fois chacune : l'ordre ne peut pas en perdre.
    final cards = <String, Widget>{
      'session': SectionCard(
        title: tr('Minuteur de session'),
        icon: Icons.timer,
        child: const SessionTimerCard(),
      ),
      'update': ValueListenableBuilder<String>(
        valueListenable: updateStatusNotifier,
        builder: (context, status, _) => SectionCard(
          title: 'Mise à jour automatique',
          icon: Icons.system_update,
          child: Row(
            children: [
              Icon(
                Icons.check_circle,
                color: AppColors.mint(context),
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  status,
                  style: TextStyle(fontSize: 13, color: AppColors.ink(context)),
                ),
              ),
            ],
          ),
        ),
      ),
      'performance': SectionCard(
        title: tr('Performance en direct'),
        icon: Icons.speed,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Hauteur fixe : les jauges et la courbe ne décalent aucune carte.
            SizedBox(
              height: 112,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  LiveGauge(
                    label: 'CPU',
                    percent: _stats.cpuPercent,
                    detail: 'mesure /proc/stat',
                    color: AppColors.primary(context),
                    backgroundColor: AppColors.backgroundDeep(context),
                  ),
                  LiveGauge(
                    label: 'RAM',
                    percent: _stats.memoryPercent,
                    detail: '${formatBytes(_stats.usedMemory)} utilisés',
                    color: AppColors.sky(context),
                    backgroundColor: AppColors.backgroundDeep(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Sparkline(
              values: _cpuHistory,
              color: AppColors.primary(context),
              height: 64,
            ),
          ],
        ),
      ),
      'network': SectionCard(
        title: 'Réseau & batterie',
        icon: Icons.network_cell,
        child: GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: 2,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 1.35,
          children: [
            StatTile(
              label: 'Reçu',
              value: formatBytes(_stats.rxBytes),
              icon: Icons.download,
              color: AppColors.sky(context),
            ),
            StatTile(
              label: 'Envoyé',
              value: formatBytes(_stats.txBytes),
              icon: Icons.upload,
              color: AppColors.mint(context),
            ),
            BatteryStatTile(
              percent: _stats.batteryPercent,
              charging: _stats.isCharging,
              color: Colors.amber,
            ),
            StatTile(
              label: 'RAM libre',
              value: formatBytes(_stats.freeMemory),
              icon: Icons.memory,
              color: AppColors.sky(context),
              subtitle: '${formatBytes(_stats.totalMemory)} au total',
            ),
          ],
        ),
      ),
      'storage': SectionCard(
        title: 'Stockage interne',
        icon: Icons.storage,
        child: MetricBar(
          label: 'Espace utilisé',
          percent: _stats.totalStorage > 0
              ? usedStorage * 100 / _stats.totalStorage
              : 0,
          color: AppColors.mint(context),
          trailing:
              '${formatBytes(usedStorage)} / ${formatBytes(_stats.totalStorage)}',
        ),
      ),
    };
    // Hauteurs fixes : les positions des cartes ne bougent pas quand les
    // statistiques ou le compte à rebours se mettent à jour.
    const heights = <String, double>{
      'session': 470,
      'update': 190,
      'performance': 310,
      'network': 500,
      'storage': 210,
    };
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ValueListenableBuilder<List<String>>(
        valueListenable: DashboardOrderSettings.order,
        builder: (context, order, _) {
          return ReorderableListView(
            padding: const EdgeInsets.all(16),
            buildDefaultDragHandles: false,
            onReorder: (oldIndex, newIndex) {
              // Les deux premières entrées ne sont pas des cartes : on ignore
              // tout déplacement qui les concernerait.
              if (oldIndex < 2 || newIndex < 2) return;
              final from = oldIndex - 2;
              final to = (newIndex > oldIndex ? newIndex - 1 : newIndex) - 2;
              if (from == to) return;
              HapticSettings.light();
              final next = List<String>.from(order);
              final moved = next.removeAt(from);
              next.insert(to, moved);
              DashboardOrderSettings.setOrder(next);
            },
            children: [
              const _BrandHeader(key: ValueKey('brand')),
              SectionCard(
                key: const ValueKey('order_controls'),
                title: tr('Ordre du tableau de bord'),
                icon: Icons.reorder,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(
                        'Long-appui puis glisser, ou boutons Monter/Descendre. '
                        'L’ordre est conservé sur cet appareil.',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.muted(context),
                      ),
                    ),
                    const SizedBox(height: 10),
                    AccessibleButton(
                      label: tr('RÉINITIALISER L’ORDRE'),
                      icon: Icons.restart_alt,
                      filled: false,
                      tooltip: 'Replacer les cartes dans leur ordre d’origine',
                      onPressed: () {
                        HapticSettings.tap();
                        DashboardOrderSettings.reset();
                      },
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < order.length; i++)
                DashboardCardFrame(
                  key: ValueKey(order[i]),
                  id: order[i],
                  height: heights[order[i]] ?? 260,
                  card: cards[order[i]] ?? const SizedBox.shrink(),
                  index: i,
                  listIndex: i + 2,
                  total: order.length,
                  onReorder: (to) {
                    HapticSettings.light();
                    final next = List<String>.from(order);
                    final moved = next.removeAt(i);
                    next.insert(to, moved);
                    DashboardOrderSettings.setOrder(next);
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: brandDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppConfig.brand,
            style: TextStyle(color: Colors.white70, fontSize: 11),
          ),
          SizedBox(height: 4),
          Text(
            'The Golden Clean',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Nettoyage réel · Mises à jour auto · Signé Youssef',
            style: TextStyle(color: Colors.white70, fontSize: 12),
          ),
          SizedBox(height: 6),
          Semantics(
            label: 'Version ${AppConfig.version}',
            child: Text(
              'v${AppConfig.version}',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }
}

class ProcessesScreen extends StatefulWidget {
  const ProcessesScreen({super.key});

  @override
  State<ProcessesScreen> createState() => _ProcessesScreenState();
}

class _ProcessesScreenState extends State<ProcessesScreen> {
  List<ProcessInfo> _processes = [];
  String _query = '';
  bool _loading = true;
  bool _usageAccess = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final results = await Future.wait([
      StatsService.getProcesses(),
      StatsService.hasUsageStatsAccess(),
    ]);
    if (!mounted) return;
    setState(() {
      _processes = results[0] as List<ProcessInfo>;
      _usageAccess = results[1] as bool;
      _loading = false;
      if (_processes.isEmpty && !_usageAccess) {
        _error =
            'Android masque les processus des autres applications depuis '
            'la version 5.0. Sans « Accès aux données d’utilisation », seul le '
            'processus de The Golden Clean est visible.';
      }
    });
  }

  Future<void> _openUsageSettings() async {
    HapticSettings.tap();
    await HibernationService.openUsageAccessSettings();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = searchProcesses(_processes, _query);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: 'Rechercher : nom, package ou PID',
              prefixIcon: Icon(Icons.search, color: AppColors.primary(context)),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Effacer la recherche',
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _query = ''),
                    ),
              filled: true,
              fillColor: AppColors.surface(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _usageAccess
                      ? '${distinctProcessCount(_processes)} observation(s) réelle(s) '
                            '· applications récentes autorisées'
                      : '${distinctProcessCount(_processes)} observation(s) '
                            '· accès aux usages non accordé',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.muted(context),
                  ),
                ),
              ),
              SizedBox(
                height: 48,
                child: IconButton(
                  tooltip: 'Actualiser la liste des processus',
                  icon: const Icon(Icons.refresh),
                  onPressed: _loading ? null : _load,
                ),
              ),
            ],
          ),
        ),
        if (!_usageAccess)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: AccessibleButton(
                label: 'ACTIVER L’ACCÈS AUX USAGES',
                icon: Icons.open_in_new,
                filled: false,
                tooltip: 'Ouvrir le réglage Android « Accès aux données d’utilisation »',
                onPressed: _openUsageSettings,
              ),
            ),
          ),
        Expanded(
          child: _loading
              ? Center(
                  child: CircularProgressIndicator(
                    color: AppColors.primary(context),
                  ),
                )
              : filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _query.isEmpty
                              ? (_error ??
                                    'Aucun processus observable sur cet appareil.')
                              : 'Aucun résultat pour « $_query ».',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.muted(context),
                          ),
                        ),
                        const SizedBox(height: 12),
                        AccessibleButton(
                          label: 'RÉACTUALISER',
                          icon: Icons.refresh,
                          filled: false,
                          onPressed: _load,
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final p = filtered[index];
                      final memoryKnown =
                          p.source != 'usage_stats' || p.memoryMb > 0;
                      return Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppColors.backgroundDeep(context),
                            child: Icon(
                              p.isSystem ? Icons.shield : Icons.apps,
                              color: p.isSystem
                                  ? AppColors.sky(context)
                                  : AppColors.primary(context),
                              size: 18,
                            ),
                          ),
                          title: Text(
                            p.displayName,
                            style: const TextStyle(fontSize: 13),
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            p.pid > 0
                                ? 'PID ${p.pid} · ${p.packageName.isEmpty ? p.name : p.packageName}'
                                : '${p.packageName} · application récente',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Text(
                            memoryKnown
                                ? '${p.memoryMb.toStringAsFixed(1)} Mo'
                                : 'RAM —',
                            style: TextStyle(
                              color: AppColors.primary(context),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

class CleaningScreen extends StatefulWidget {
  const CleaningScreen({super.key});

  @override
  State<CleaningScreen> createState() => _CleaningScreenState();
}

class _CleaningScreenState extends State<CleaningScreen> {
  List<CleanCategory> _categories = [];
  final Set<String> _selected = <String>{};
  bool _scanning = true;
  bool _cleaning = false;
  bool _hasAccess = false;
  CleanResult? _result;
  List<CleanProfile> _profiles = <CleanProfile>[];
  List<ContextualSuggestion> _suggestions = <ContextualSuggestion>[];
  int _freeStorageBytes = 0;
  int _scanGeneration = 0;
  final TextEditingController _profileNameController = TextEditingController();
  String _profileMessage = '';

  @override
  void initState() {
    super.initState();
    cleanProfilesRevision.addListener(_onProfilesChanged);
    CleaningFavorites.ids.addListener(_onFavoritesChanged);
    CustomLabels.entries.addListener(_onFavoritesChanged);
    cleanScanRequest.addListener(_onScanRequested);
    EmergencyStop.register('cleaning', _emergencyCancel);
    _prepare();
    _loadProfiles();
  }

  @override
  void dispose() {
    EmergencyStop.unregister('cleaning');
    cleanProfilesRevision.removeListener(_onProfilesChanged);
    CleaningFavorites.ids.removeListener(_onFavoritesChanged);
    CustomLabels.entries.removeListener(_onFavoritesChanged);
    cleanScanRequest.removeListener(_onScanRequested);
    _profileNameController.dispose();
    super.dispose();
  }

  /// Invalide toute analyse en vol : le résultat tardif d'un scan annulé ne
  /// peut plus modifier l'écran ni réactiver une action suspendue.
  Future<void> _emergencyCancel() async {
    _scanGeneration++;
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _cleaning = false;
      _selected.clear();
      _suggestions = <ContextualSuggestion>[];
    });
  }

  void _onProfilesChanged() => _loadProfiles();
  void _onFavoritesChanged() {
    if (mounted) setState(() {});
  }

  /// Commande vocale « analyser » : relance de l'analyse existante uniquement.
  void _onScanRequested() {
    if (mounted) _prepare();
  }

  /// Les favoris remontent en tête sans modifier l'ordre réel des catégories.
  List<CleanCategory> get _orderedCategories =>
      pinFavorites(_categories, CleaningFavorites.ids.value);

  Future<void> _toggleFavorite(String id) async {
    HapticSettings.light();
    final ok = await CleaningFavorites.toggle(id);
    if (!mounted || ok) return;
    setState(() {});
  }

  Future<void> _loadProfiles() async {
    final list = await loadProfiles();
    if (!mounted) return;
    setState(() => _profiles = list);
  }

  Future<void> _prepare() async {
    final generation = ++_scanGeneration;
    EmergencyStop.beginOperation();
    if (!mounted) return;
    setState(() => _scanning = true);
    final access = await StatsService.hasStorageAccess();
    final list = await StatsService.scanCleanables();
    final stats = await StatsService.getStats();
    if (!mounted || generation != _scanGeneration) return;
    setState(() {
      _hasAccess = access;
      _categories = list;
      _freeStorageBytes = stats.freeStorage;
      _suggestions = buildContextualSuggestions(
        categories: list,
        now: DateTime.now(),
        freeStorageBytes: stats.freeStorage,
        history: cleanHistory.entries,
        favoriteIds: CleaningFavorites.ids.value,
      );
      // Sécurité : aucune catégorie n'est cochée automatiquement.
      _selected.clear();
      _scanning = false;
    });
    SoundFeedback.scanCompleted();
  }

  Future<void> _requestAccess() async {
    await PermissionHistory.record(
      'stockage (tous les fichiers)',
      'demandée',
      detail: 'Ouverture du réglage Android par l’utilisateur',
    );
    await StatsService.requestStorageAccess();
    await Future<void>.delayed(const Duration(seconds: 2));
    final granted = await StatsService.hasStorageAccess();
    await PermissionHistory.record(
      'stockage (tous les fichiers)',
      granted ? 'accordée' : 'non accordée',
    );
    await _prepare();
  }

  Future<void> _clean() async {
    if (_selected.isEmpty || EmergencyStop.actionsSuspended.value) return;
    final generation = _scanGeneration;
    setState(() {
      _cleaning = true;
      _result = null;
    });
    final result = await StatsService.cleanSelected(_selected.toList());
    if (!mounted || generation != _scanGeneration) return;
    setState(() {
      _cleaning = false;
      _result = result;
    });
    // Unique source du graphique : le freedBytes réellement renvoyé par le nettoyage.
    final titles = <String, String>{
      for (final category in _categories) category.id: category.title,
    };
    await cleanHistory.record(result, categoryTitles: titles);
    await _prepare();
  }

  /// Résumé exact avant toute suppression (nombre d'éléments + octets).
  Future<void> _confirmClean() async {
    if (_selected.isEmpty || EmergencyStop.actionsSuspended.value) return;
    HapticSettings.light();
    final chosen = _categories.where((c) => _selected.contains(c.id)).toList();
    final files = chosen.fold<int>(0, (sum, c) => sum + c.fileCount);
    final bytes = chosen.fold<int>(0, (sum, c) => sum + c.bytes);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Confirmer le nettoyage'),
        content: Text(
          '$files fichiers · ${formatBytes(bytes)} vont être supprimés.\n\n'
          'Cette action est définitive. Aucun fichier système n\'est concerné.',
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
            label: 'SUPPRIMER',
            icon: Icons.delete_forever,
            destructive: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _clean();
    }
  }

  /// Enregistre la sélection courante sous le nom saisi. Ne lance aucun
  /// nettoyage : les profils ne sont que des raccourcis de sélection.
  Future<void> _saveProfile() async {
    HapticSettings.tap();
    final name = _profileNameController.text.trim();
    if (name.isEmpty) {
      setState(() => _profileMessage = 'Donne un nom au profil.');
      return;
    }
    if (_selected.isEmpty) {
      setState(
        () => _profileMessage =
            'Coche au moins une catégorie à enregistrer dans le profil.',
      );
      return;
    }
    final ok = await saveProfile(name, _selected.toList());
    if (!mounted) return;
    setState(
      () => _profileMessage = ok
          ? 'Profil « $name » enregistré avec ${_selected.length} catégorie(s).'
          : 'Profil invalide : nom ou catégories non reconnus.',
    );
    if (ok) {
      _profileNameController.clear();
      await _loadProfiles();
    }
  }

  /// Coche exactement les catégories du profil, rien de plus. Le nettoyage
  /// n'est pas lancé : la confirmation habituelle reste obligatoire.
  Future<void> _applyProfile(CleanProfile profile) async {
    HapticSettings.tap();
    final available = _categories.map((c) => c.id).toSet();
    final usable = profile.ids.where(available.contains).toList();
    final skipped = profile.ids.length - usable.length;
    setState(() {
      _selected
        ..clear()
        ..addAll(usable);
      _profileMessage = usable.isEmpty
          ? 'Aucune catégorie du profil « ${profile.name} » n’est disponible '
                'dans cette analyse.'
          : 'Profil « ${profile.name} » appliqué : ${usable.length} '
                'catégorie(s) cochée(s), rien de plus. Aucun nettoyage lancé.'
                '${skipped > 0 ? ' $skipped catégorie(s) indisponible(s) ignorée(s).' : ''}';
    });
  }

  /// Suppression d'un profil : confirmation explicite, aucun fichier touché.
  Future<void> _deleteProfile(CleanProfile profile) async {
    HapticSettings.light();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Supprimer le profil'),
        content: Text(
          'Supprimer le profil « ${profile.name} » ?\n\n'
          'Seul le raccourci de sélection est supprimé : aucun fichier '
          'n’est effacé et aucune catégorie n’est décochée.',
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
            label: 'SUPPRIMER',
            icon: Icons.delete_outline,
            destructive: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ok = await deleteProfile(profile.name);
    if (!mounted) return;
    setState(
      () => _profileMessage = ok
          ? 'Profil « ${profile.name} » supprimé. Aucun fichier n’a été touché.'
          : 'Impossible de supprimer ce profil.',
    );
    if (ok) await _loadProfiles();
  }

  @override
  Widget build(BuildContext context) {
    final total = _categories.fold<int>(0, (sum, c) => sum + c.bytes);
    return RefreshIndicator(
      onRefresh: _prepare,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: brandDecoration(context),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Nettoyage réel',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_categories.length} catégories analysées · ${formatBytes(total)} détectés',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          ValueListenableBuilder<String>(
            valueListenable: voiceNotice,
            builder: (context, notice, _) => notice.isEmpty
                ? const SizedBox.shrink()
                : SectionCard(
                    title: tr('Commande vocale'),
                    icon: Icons.record_voice_over,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(notice, style: const TextStyle(fontSize: 12)),
                        const SizedBox(height: 10),
                        AccessibleButton(
                          label: 'MASQUER',
                          icon: Icons.close,
                          filled: false,
                          tooltip: 'Masquer ce message sans rien modifier',
                          onPressed: () => voiceNotice.value = '',
                        ),
                      ],
                    ),
                  ),
          ),
          SectionCard(
            title: tr('Suggestions contextuelles'),
            icon: Icons.lightbulb_outline,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Basées uniquement sur l’analyse en cours, l’historique '
                  'réel, tes favoris et l’espace libre mesuré '
                  '(${formatBytes(_freeStorageBytes)}). Aucune action '
                  'automatique : coche explicitement ce que tu veux.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
                const SizedBox(height: 10),
                if (_suggestions.isEmpty)
                  Text(
                    'Aucune suggestion : aucune donnée réelle disponible '
                    'pour cette heure, cet espace libre ou ces favoris.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted(context),
                    ),
                  )
                else
                  for (final suggestion in _suggestions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              label:
                                  '${suggestion.title}. ${suggestion.explanation}',
                              child: Text(
                                '${suggestion.title} · '
                                '${formatBytes(suggestion.bytes)} · '
                                '${suggestion.fileCount} fichiers\n'
                                '${suggestion.explanation}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AccessibleButton(
                                label: 'COCHER',
                                icon: Icons.check_box_outlined,
                                filled: false,
                                tooltip:
                                    'Ajouter uniquement à la sélection : '
                                    'la suppression demandera confirmation',
                                onPressed: () {
                                  HapticSettings.tap();
                                  setState(() {
                                    _selected.add(suggestion.categoryId);
                                  });
                                  suggestionHistory.record(
                                    suggestion,
                                    SuggestionDecision.accepted,
                                  );
                                },
                              ),
                              const SizedBox(height: 8),
                              AccessibleButton(
                                label: 'IGNORER',
                                icon: Icons.visibility_off_outlined,
                                filled: false,
                                tooltip:
                                    'Ignorer cette suggestion et l’enregistrer '
                                    'dans le journal local',
                                onPressed: () {
                                  HapticSettings.tap();
                                  suggestionHistory.record(
                                    suggestion,
                                    SuggestionDecision.ignored,
                                  );
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          AccessibleButton(
            label: 'ASSISTANT GUIDÉ',
            icon: Icons.flag,
            filled: false,
            tooltip: 'Parcours pas à pas : analyse, choix explicite, résumé et confirmation',
            onPressed: () {
              HapticSettings.tap();
              Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => const GuidedCleanScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
          if (!_hasAccess)
            SectionCard(
              title: 'Accès aux fichiers du téléphone',
              icon: Icons.folder_shared,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Pour nettoyer les caches publics et les résidus, Android demande '
                    'l’autorisation « Tous les fichiers ». Aucun fichier système '
                    'ne sera supprimé.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.muted(context),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AccessibleButton(
                    label: 'AUTORISER L’ACCÈS',
                    icon: Icons.lock_open,
                    tooltip:
                        'Autoriser l’accès aux fichiers publics via Android',
                    onPressed: _requestAccess,
                  ),
                ],
              ),
            ),
          SectionCard(
            title: tr('Éléments à nettoyer'),
            icon: Icons.cleaning_services,
            child: _scanning
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary(context),
                      ),
                    ),
                  )
                : _categories.isEmpty
                ? const Text('Aucun élément détecté.')
                : Column(
                    children: [
                      ..._orderedCategories.map((c) {
                        final favorite = CleaningFavorites.isFavorite(c.id);
                        final shown = CustomLabels.labelFor(c.id, c.title);
                        final customColor = CustomLabels.colorFor(c.id);
                        return AccessibleCheckboxTile(
                          value: _selected.contains(c.id),
                          onChanged: (value) => setState(() {
                            if (value == true) {
                              _selected.add(c.id);
                            } else {
                              _selected.remove(c.id);
                            }
                          }),
                          icon: favorite ? Icons.push_pin : Icons.delete_sweep,
                          iconColor:
                              customColor ??
                              (favorite
                                  ? AppColors.primary(context)
                                  : AppColors.sky(context)),
                          title: favorite ? '★ $shown' : shown,
                          subtitle:
                              '${c.description}\n'
                              '${c.fileCount} fichiers · ${formatBytes(c.bytes)}'
                              '${c.samples.isEmpty ? '' : ' · ex. ${c.samples.first}'}',
                          action: SizedBox(
                            width: 48,
                            height: 48,
                            child: IconButton(
                              tooltip: favorite
                                  ? 'Retirer des favoris de nettoyage'
                                  : 'Épingler dans les favoris de nettoyage',
                              icon: Icon(
                                favorite ? Icons.star : Icons.star_border,
                                color: favorite
                                    ? Colors.amber
                                    : AppColors.muted(context),
                              ),
                              onPressed: () => _toggleFavorite(c.id),
                            ),
                          ),
                        );
                      }),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: AccessibleButton(
                              label: 'ANALYSE COMPLÈTE',
                              icon: Icons.refresh,
                              filled: false,
                              tooltip:
                                  'Relancer l’analyse de toutes les catégories',
                              onPressed: _scanning ? null : _prepare,
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: AccessibleButton(
                              label: 'NETTOYER',
                              icon: Icons.delete_forever,
                              destructive: true,
                              tooltip: 'Supprimer les catégories cochées après confirmation',
                              onPressed: _cleaning || _selected.isEmpty
                                  ? null
                                  : _confirmClean,
                              busy: _cleaning,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
          SectionCard(
            title: tr('Profils personnalisés'),
            icon: Icons.bookmark_add,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Enregistre la sélection actuelle sous un nom. Appliquer un '
                  'profil coche uniquement ses catégories, sans lancer le '
                  'nettoyage.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _profileNameController,
                  decoration: InputDecoration(
                    hintText: 'Nom du profil',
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
                  label: 'ENREGISTRER',
                  icon: Icons.save,
                  filled: false,
                  tooltip: 'Enregistrer les catégories actuellement cochées',
                  onPressed: _saveProfile,
                ),
                const SizedBox(height: 14),
                Text(
                  'Profils enregistrés (${_profiles.length})',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink(context),
                  ),
                ),
                const SizedBox(height: 8),
                if (_profiles.isEmpty)
                  Text(
                    'Aucun profil enregistré.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted(context),
                    ),
                  )
                else
                  ..._profiles.map(
                    (profile) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.backgroundDeep(context),
                        borderRadius: BorderRadius.circular(
                          AppColors.cornerRadius(context, 12),
                        ),
                        border: AppColors.lowInk(context)
                            ? Border.all(color: AppColors.outline(context))
                            : null,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            profile.name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${profile.ids.length} catégorie(s) : '
                            '${profile.ids.join(', ')}',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.muted(context),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              AccessibleButton(
                                label: 'APPLIQUER',
                                icon: Icons.checklist,
                                filled: false,
                                tooltip:
                                    'Cocher exactement les catégories du '
                                    'profil, sans nettoyer',
                                onPressed: () => _applyProfile(profile),
                              ),
                              AccessibleButton(
                                label: 'SUPPRIMER',
                                icon: Icons.delete_outline,
                                destructive: true,
                                tooltip:
                                    'Supprimer ce profil après confirmation',
                                onPressed: () => _deleteProfile(profile),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_profileMessage.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    _profileMessage,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          CustomLabelsCard(categories: _categories),
          if (_result != null)
            SectionCard(
              title: tr('Résultat du nettoyage'),
              icon: Icons.check_circle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatBytes(_result!.freedBytes)} libérés · '
                    '${_result!.deletedFiles} fichiers supprimés',
                    style: TextStyle(
                      color: AppColors.mint(context),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ..._result!.entries
                      .take(6)
                      .map(
                        (e) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '${e.time} · ${e.action} · ${e.detail}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          // Graphique alimenté uniquement par les résultats réels des nettoyages.
          AnimatedBuilder(
            animation: cleanHistory,
            builder: (context, _) {
              final values = cleanHistory.freedValues;
              final days = cleanHistory.last30Days();
              final total30 = days.fold<int>(0, (sum, d) => sum + d.freedBytes);
              final cleans30 = days.fold<int>(
                0,
                (sum, d) => sum + d.cleanCount,
              );
              final activeDays = days.where((d) => !d.isEmpty).length;
              final hours = cleanHistory.hourlyDistribution();
              final hourlyCleans = hours.fold<int>(
                0,
                (sum, h) => sum + h.cleanCount,
              );
              final hourlyTotal = hours.fold<int>(
                0,
                (sum, h) => sum + h.freedBytes,
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionCard(
                    title: tr('Répartition réelle par catégorie'),
                    icon: Icons.pie_chart,
                    child: FreedPieChart(
                      slices: cleanHistory.byCategory(),
                      accent: AppColors.primary(context),
                      highContrast: AppColors.highContrast(context),
                    ),
                  ),
                  SectionCard(
                    title: tr('Espace libéré au fil des nettoyages'),
                    icon: Icons.bar_chart,
                    child: values.isEmpty
                        ? Text(
                            tr('Aucun nettoyage pour le moment'),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.muted(context),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              FreedBars(
                                values: values,
                                color: AppColors.primary(context),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${tr('Total libéré')} : '
                                '${formatBytes(cleanHistory.totalFreedBytes)} · '
                                '${values.length} nettoyage(s) enregistré(s)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primary(context),
                                ),
                              ),
                            ],
                          ),
                  ),
                  SectionCard(
                    title: tr('Statistiques des 30 derniers jours'),
                    icon: Icons.date_range,
                    child: cleans30 == 0
                        ? Text(
                            tr('Aucun nettoyage pour le moment'),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.muted(context),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$cleans30 nettoyage(s) · $activeDays jour(s) actif(s)',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.ink(context),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Total réel libéré : ${formatBytes(total30)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.mint(context),
                                ),
                              ),
                              const SizedBox(height: 10),
                              DailyFreedBars(
                                days: days,
                                color: AppColors.mint(context),
                              ),
                            ],
                          ),
                  ),
                  SectionCard(
                    title: tr('Statistiques par heure'),
                    icon: Icons.schedule,
                    child: hourlyCleans == 0
                        ? Text(
                            tr('Aucun nettoyage pour le moment'),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.muted(context),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$hourlyCleans nettoyage(s) sur '
                                '${hours.where((h) => !h.isEmpty).length} '
                                'plage(s) horaire(s) active(s)',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: AppColors.ink(context),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Total réel libéré : ${formatBytes(hourlyTotal)}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.mint(context),
                                ),
                              ),
                              const SizedBox(height: 10),
                              HourlyFreedBars(
                                hours: hours,
                                color: AppColors.sky(context),
                              ),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
          SectionCard(
            title: tr('Limite honnête'),
            icon: Icons.info_outline,
            child: Text(
              'Sans root, Android interdit la suppression des caches système '
              '(/data, /cache) et des dossiers privés des autres applications. '
              'The Golden Clean nettoie tout ce qui est accessible légalement : '
              'caches publics, miniatures, fichiers résiduels et anciens APK '
              'téléchargés. Rien n’est fait sans que tu le voies et le chooses.',
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            ),
          ),
        ],
      ),
    );
  }
}

class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  DeviceStats _stats = const DeviceStats();
  List<CleanCategory> _categories = [];
  List<Map<String, dynamic>> _largeFiles = [];
  bool _largeBusy = false;
  String _largeMessage = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    // Seules les mesures légères sont interrogées chaque seconde : les scans
    // de fichiers restent manuels, sur executor natif, avec limite et annulation.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _refreshStats());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refreshStats() async {
    if (!mounted) return;
    final stats = await StatsService.getStats();
    if (!mounted) return;
    setState(() => _stats = stats);
  }

  Future<void> _load() async {
    final results = await Future.wait([
      StatsService.getStats(),
      StatsService.scanCleanables(),
    ]);
    if (!mounted) return;
    setState(() {
      _stats = results[0] as DeviceStats;
      _categories = results[1] as List<CleanCategory>;
    });
    SoundFeedback.scanCompleted();
  }

  Future<void> _scanLargeFiles() async {
    if (_largeBusy) return;
    setState(() {
      _largeBusy = true;
      _largeMessage = 'Analyse en cours sur le thread natif…';
      _largeFiles = <Map<String, dynamic>>[];
    });
    final result = await StatsService.scanLargeFiles();
    if (!mounted) return;
    setState(() {
      _largeBusy = false;
      _largeFiles = result.items;
      _largeMessage =
          result.error ??
          (result.items.isEmpty
              ? 'Aucun gros fichier accessible trouvé.'
              : '${result.items.length} fichier(s) réellement mesuré(s) · '
                    '${result.scanned} examiné(s)${result.truncated ? ' · liste limitée' : ''}.');
    });
    SoundFeedback.scanCompleted();
  }

  @override
  Widget build(BuildContext context) {
    final used = (_stats.totalStorage - _stats.freeStorage).clamp(0, 1 << 60);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Mémoire vive en direct',
            icon: Icons.memory,
            child: Column(
              children: [
                MetricBar(
                  label: 'RAM utilisée',
                  percent: _stats.memoryPercent,
                  color: AppColors.sky(context),
                  trailing:
                      '${formatBytes(_stats.usedMemory)} · '
                      '${_stats.memoryPercent.toStringAsFixed(0)} %',
                ),
                MetricBar(
                  label: 'RAM libre',
                  percent: 100 - _stats.memoryPercent,
                  color: AppColors.mint(context),
                  trailing: formatBytes(_stats.freeMemory),
                ),
                _Row(
                  label: 'Total détecté',
                  value: formatBytes(_stats.totalMemory),
                ),
              ],
            ),
          ),
          SectionCard(
            title: tr('Espace interne'),
            icon: Icons.pie_chart,
            child: Column(
              children: [
                MetricBar(
                  label: 'Utilisé',
                  percent: _stats.totalStorage > 0
                      ? used * 100 / _stats.totalStorage
                      : 0,
                  color: AppColors.primary(context),
                  trailing: formatBytes(used),
                ),
                MetricBar(
                  label: 'Libre',
                  percent: _stats.totalStorage > 0
                      ? _stats.freeStorage * 100 / _stats.totalStorage
                      : 0,
                  color: AppColors.mint(context),
                  trailing: formatBytes(_stats.freeStorage),
                ),
              ],
            ),
          ),
          SectionCard(
            title: tr('Détail par catégorie'),
            icon: Icons.folder,
            child: _categories.isEmpty
                ? const Text('Analyse en cours…')
                : Column(
                    children: _categories
                        .map(
                          (c) => _Row(
                            label: c.title,
                            value: '${formatBytes(c.bytes)} (${c.fileCount})',
                          ),
                        )
                        .toList(),
                  ),
          ),
          SectionCard(
            title: 'Gros fichiers réels (lecture seule)',
            icon: Icons.insert_drive_file,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Aucune suppression n’est possible depuis cet écran. '
                  'Analyse bornée, hors thread UI, avec données réelles.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                AccessibleButton(
                  label: 'ANALYSER LES GROS FICHIERS',
                  icon: Icons.search,
                  filled: false,
                  tooltip: 'Mesurer les gros fichiers accessibles, sans les modifier',
                  onPressed: _largeBusy ? null : _scanLargeFiles,
                  busy: _largeBusy,
                ),
                if (_largeMessage.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    _largeMessage,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted(context),
                    ),
                  ),
                ],
                ..._largeFiles
                    .take(20)
                    .map(
                      (item) => _Row(
                        label: (item['name'] as String?) ?? 'Fichier',
                        value: formatBytes(
                          (item['size'] as num?)?.toInt() ?? 0,
                        ),
                      ),
                    ),
              ],
            ),
          ),
          SectionCard(
            title: tr('Informations'),
            icon: Icons.info_outline,
            child: Column(
              children: [
                _Row(label: 'Total', value: formatBytes(_stats.totalStorage)),
                _Row(
                  label: 'Paquet',
                  value: _stats.packageName.isEmpty ? '—' : _stats.packageName,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  const _Row({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: AppColors.ink(context)),
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            color: AppColors.primary(context),
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class LogScreen extends StatefulWidget {
  const LogScreen({super.key});

  @override
  State<LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<LogScreen> {
  List<CleanLogEntry> _entries = [];
  String _message = '';
  String _query = '';
  String? _dateFilter;
  String? _categoryFilter;
  final TextEditingController _searchController = TextEditingController();

  List<String> get _dates {
    final dates =
        _entries
            .map((e) => e.time.split(' ').first)
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return dates;
  }

  List<String> get _categories {
    final actions =
        _entries
            .map((e) => e.action)
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return actions;
  }

  /// Recherche exclusivement sur les entrées réelles renvoyées par
  /// `StatsService.getCleanLog()`. Le journal natif n'est jamais modifié.
  List<CleanLogEntry> get _filtered {
    final q = _query.trim().toLowerCase();
    return _entries.where((e) {
      if (_dateFilter != null && !e.time.startsWith(_dateFilter!)) {
        return false;
      }
      if (_categoryFilter != null && e.action != _categoryFilter) return false;
      if (q.isEmpty) return true;
      return e.time.toLowerCase().contains(q) ||
          e.action.toLowerCase().contains(q) ||
          e.detail.toLowerCase().contains(q);
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await StatsService.getCleanLog();
    if (!mounted) return;
    final dates = list.map((e) => e.time.split(' ').first).toSet();
    final actions = list.map((e) => e.action).toSet();
    setState(() {
      _entries = list;
      if (_dateFilter != null && !dates.contains(_dateFilter)) {
        _dateFilter = null;
      }
      if (_categoryFilter != null && !actions.contains(_categoryFilter)) {
        _categoryFilter = null;
      }
    });
  }

  void _resetSearch() {
    HapticSettings.tap();
    _searchController.clear();
    setState(() {
      _query = '';
      _dateFilter = null;
      _categoryFilter = null;
    });
  }

  Future<void> _export(String format) async {
    HapticSettings.tap();
    try {
      final path = await StatsService.exportLogToFile(format);
      if (!mounted) return;
      setState(
        () => _message = path == null
            ? 'Journal vide, rien à exporter.'
            : 'Exporté : $path',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Export impossible : $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filtered;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: tr('Rechercher dans le journal'),
            icon: Icons.search,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _query = v),
                  decoration: InputDecoration(
                    hintText: tr('Horodatage, action ou détail…'),
                    prefixIcon: Icon(
                      Icons.search,
                      color: AppColors.primary(context),
                    ),
                    filled: true,
                    fillColor: AppColors.surface(context),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        initialValue: _dateFilter,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Date',
                          filled: true,
                          fillColor: AppColors.surface(context),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Toutes'),
                          ),
                          ..._dates.map(
                            (d) => DropdownMenuItem<String?>(
                              value: d,
                              child: Text(d),
                            ),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _dateFilter = value),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String?>(
                        initialValue: _categoryFilter,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Catégorie',
                          filled: true,
                          fillColor: AppColors.surface(context),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('Toutes'),
                          ),
                          ..._categories.map(
                            (c) => DropdownMenuItem<String?>(
                              value: c,
                              child: Text(c, overflow: TextOverflow.ellipsis),
                            ),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => _categoryFilter = value),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${filtered.length} résultat(s) sur ${_entries.length} '
                        'entrée(s)',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.ink(context),
                        ),
                      ),
                    ),
                    AccessibleButton(
                      label: 'RÉINITIALISER',
                      icon: Icons.restart_alt,
                      filled: false,
                      tooltip: 'Effacer la recherche et les filtres',
                      onPressed: _resetSearch,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: tr('Calendrier du journal'),
            icon: Icons.calendar_month,
            child: AnimatedBuilder(
              animation: cleanHistory,
              builder: (context, _) =>
                  CleanCalendar(entries: cleanHistory.entries, logs: _entries),
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: tr('Exporter le journal'),
            icon: Icons.file_download,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Fichier écrit dans Téléchargements/The Golden Clean.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AccessibleButton(
                      label: 'TXT',
                      icon: Icons.description,
                      filled: false,
                      tooltip: 'Exporter le journal en texte',
                      onPressed: () => _export('txt'),
                    ),
                    AccessibleButton(
                      label: 'JSON',
                      icon: Icons.data_object,
                      filled: false,
                      tooltip: 'Exporter le journal en JSON',
                      onPressed: () => _export('json'),
                    ),
                    AccessibleButton(
                      label: 'CSV',
                      icon: Icons.table_chart,
                      filled: false,
                      tooltip: 'Exporter le journal en CSV',
                      onPressed: () => _export('csv'),
                    ),
                  ],
                ),
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    _message,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: tr('Journal des nettoyages'),
            icon: Icons.article,
            child: _entries.isEmpty
                ? Text(
                    'Aucune action enregistrée. Lance un nettoyage pour voir '
                    'chaque étape écrite ici.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.muted(context),
                    ),
                  )
                : filtered.isEmpty
                ? Text(
                    'Aucun résultat pour cette recherche. Modifie le texte '
                    'ou les filtres, ou réinitialise la recherche.',
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.muted(context),
                    ),
                  )
                : Column(
                    children: filtered
                        .map(
                          (e) => Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppColors.backgroundDeep(context),
                              borderRadius: BorderRadius.circular(
                                AppColors.cornerRadius(context, 12),
                              ),
                              border: AppColors.lowInk(context)
                                  ? Border.all(
                                      color: AppColors.outline(context),
                                    )
                                  : null,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${e.time} · ${e.action}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary(context),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  e.detail,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  String _settingsMessage = '';
  String _reportMessage = '';
  String _versionMessage = '';
  bool _busyVersionHistory = false;
  List<String> _versionHistory = <String>[];

  @override
  void initState() {
    super.initState();
    // Chargé avant l'affichage de la carte : aucun FutureBuilder ne change la
    // hauteur de l'écran À propos après le premier frame.
    StatsService.getVersionHistory().then((lines) {
      if (!mounted) return;
      setState(() => _versionHistory = lines);
    });
  }

  Future<void> _pickPhoto() async {
    final picked = await PermissionService.pickPhotoBackground();
    if (picked == null) {
      if (!mounted) return;
      setState(
        () => _settingsMessage =
            'Sélection annulée ou image indisponible : aucun fond modifié.',
      );
      return;
    }
    await PhotoBackgroundSettings.set(picked);
  }

  /// Les données sont lues AVANT la navigation : le nouvel écran affiche son
  /// contenu dès le premier frame, sans décalage de mise en page.
  Future<void> _openVersionHistory() async {
    if (_busyVersionHistory || !mounted) return;
    setState(() {
      _busyVersionHistory = true;
      _versionMessage = 'Lecture des versions présentes…';
    });
    try {
      final entries = await VersionHistoryService.load();
      if (!mounted) return;
      setState(() {
        _busyVersionHistory = false;
        _versionMessage = '';
      });
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => VersionHistoryScreen(initialEntries: entries),
        ),
      );
    } catch (e) {
      debugPrint('_openVersionHistory: $e');
      if (!mounted) return;
      setState(() {
        _busyVersionHistory = false;
        _versionMessage = 'Lecture impossible : $e';
      });
    }
  }

  Future<void> _exportReport() async {
    HapticSettings.tap();
    try {
      final html = await HtmlReport.build();
      final path = await ReportService.exportHtmlToFile(html);
      if (!mounted) return;
      setState(
        () => _reportMessage = path == null
            ? 'Écriture du rapport impossible.'
            : 'Rapport exporté : $path',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _reportMessage = 'Rapport impossible : $e');
    }
  }

  Future<void> _exportSettings() async {
    HapticSettings.tap();
    final path = await SettingsService.exportSettingsToFile();
    if (!mounted) return;
    setState(
      () => _settingsMessage = path == null
          ? 'Aucun réglage à exporter.'
          : 'Réglages exportés : $path',
    );
  }

  Future<void> _importSettings() async {
    HapticSettings.tap();
    String raw;
    try {
      final picked = await SettingsService.pickSettingsJson();
      if (picked == null) {
        if (!mounted) return;
        setState(
          () => _settingsMessage = 'Import annulé : aucun réglage modifié.',
        );
        return;
      }
      raw = picked;
    } on FormatException catch (e) {
      if (!mounted) return;
      setState(() => _settingsMessage = e.message);
      return;
    }

    SettingsImportPlan plan;
    try {
      plan = await SettingsService.parseImport(raw);
    } catch (e) {
      if (!mounted) return;
      setState(() => _settingsMessage = 'Fichier JSON illisible : $e');
      return;
    }
    if (!plan.ok) {
      if (!mounted) return;
      setState(() => _settingsMessage = plan.message);
      return;
    }

    // Ancien export non signé : avertissement explicite et confirmation
    // supplémentaire avant toute écriture.
    if (plan.unsignedWarning) {
      if (!mounted) return;
      const warning =
          'Ce fichier est un ancien export NON SIGNÉ. '
          'Sa provenance et son intégrité ne peuvent pas être vérifiées. '
          'Les réglages reconnus seront remplacés après une seconde confirmation.';
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Export non signé'),
          content: const Text(warning, style: TextStyle(fontSize: 13)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ANNULER'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('CONTINUER'),
            ),
          ],
        ),
      );
      if (accepted != true) {
        if (!mounted) return;
        setState(
          () => _settingsMessage = 'Import annulé : aucun réglage modifié.',
        );
        return;
      }
    }

    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Confirmer l’import'),
        content: Text(
          '${plan.toApply.length} réglage(s) vont être remplacés : '
          '${plan.summary}.\n\n'
          '${plan.ignored.isEmpty ? '' : '${plan.ignored.length} clé(s) inconnue(s) seront ignorées et conservées.\n\n'}'
          'Les réglages absents du fichier ne seront pas modifiés. '
          'Le journal et l’historique ne sont pas concernés.',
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
            label: tr('IMPORTER'),
            icon: Icons.file_upload,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true) {
      if (!mounted) return;
      setState(
        () => _settingsMessage = 'Import annulé : aucun réglage modifié.',
      );
      return;
    }

    final message = await SettingsService.applySettings(plan);
    if (!mounted) return;
    setState(() => _settingsMessage = message);
  }

  /// Vérification manuelle : le mode hors ligne n'autorise l'appel réseau
  /// qu'après un avertissement clair accepté explicitement.
  Future<void> _checkUpdatesExplicit() async {
    if (updateBusy.value) return;
    if (OfflineModeSettings.enabled.value) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Mode hors ligne forcé'),
          content: const Text(
            'Une vérification va contacter GitHub Releases en HTTPS. '
            'Aucun fichier ne sera téléchargé automatiquement et aucune donnée '
            'de l’appareil ne sera envoyée. Le téléchargement reste refusé '
            'tant que le mode hors ligne est actif.',
            style: TextStyle(fontSize: 13),
          ),
          actions: [
            AccessibleButton(
              label: 'ANNULER',
              icon: Icons.close,
              filled: false,
              tooltip: 'Annuler sans aucun appel réseau',
              onPressed: () => Navigator.pop(ctx, false),
            ),
            AccessibleButton(
              label: 'VÉRIFIER QUAND MÊME',
              icon: Icons.cloud_download,
              tooltip: 'Autoriser une seule vérification réseau explicite',
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );
      if (accepted != true) {
        if (!mounted) return;
        setState(
          () => _versionMessage = 'Vérification annulée : aucun appel réseau.',
        );
        return;
      }
    }
    updateBusy.value = true;
    try {
      updateStatusNotifier.value = 'Recherche de mise à jour…';
      final release = await UpdateService.checkLatest(
        android: true,
        explicit: true,
      );
      if (!mounted) return;
      if (release == null) {
        updateStatusNotifier.value =
            'Aucune nouvelle version (v$AppConfig.version).';
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tu es à jour.')),
        );
        return;
      }
      updateStatusNotifier.value =
          'Version ${release.version} trouvée · choisis le téléchargement';
      await showUpdateDialog(context, release);
    } finally {
      updateBusy.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: brandDecoration(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The Golden Clean',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Version $AppConfig.version · Android natif',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ValueListenableBuilder<bool>(
          valueListenable: OfflineModeSettings.enabled,
          builder: (context, offline, _) => SectionCard(
            title: tr('Mode hors ligne forcé'),
            icon: Icons.wifi_off,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccessibleSwitchTile(
                  value: offline,
                  onChanged: (value) => OfflineModeSettings.set(value),
                  title: tr('Bloquer les appels réseau automatiques'),
                  subtitle: offline
                      ? 'Actif · aucun appel automatique (updater, assistant, '
                          'comparateur). Une vérification demandée affiche '
                          'un avertissement avant le seul appel autorisé.'
                      : 'Inactif · les vérifications automatiques restent '
                          'possibles. Aucune donnée utilisateur n’est envoyée.',
                  icon: Icons.wifi_off,
                ),
                const SizedBox(height: 8),
                Text(
                  'État enregistré : ${offline ? 'activé' : 'désactivé'}.',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ),
          ),
        ),
        ValueListenableBuilder<String>(
          valueListenable: updateStatusNotifier,
          builder: (context, status, _) => SectionCard(
            title: tr('Mises à jour automatiques'),
            icon: Icons.cloud_download,
            child: Text(
              status,
              style: TextStyle(fontSize: 13, color: AppColors.ink(context)),
            ),
          ),
        ),
        SectionCard(
          title: tr('Rechercher manuellement'),
          icon: Icons.refresh,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ValueListenableBuilder<bool>(
                valueListenable: OfflineModeSettings.enabled,
                builder: (context, offline, _) => offline
                    ? const Text(
                        'Mode hors ligne actif : un avertissement sera affiché '
                        'avant le seul appel réseau autorisé.',
                        style: TextStyle(fontSize: 12),
                      )
                    : const SizedBox.shrink(),
              ),
              const SizedBox(height: 8),
              AccessibleButton(
                label: tr('VÉRIFIER LES MISES À JOUR'),
                icon: Icons.system_update,
                tooltip:
                    'Contacter GitHub Releases et afficher les choix de téléchargement',
                onPressed: _checkUpdatesExplicit,
              ),
              if (_versionMessage.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _versionMessage,
                  style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
                ),
              ],
            ],
          ),
        ),
        ValueListenableBuilder<int>(
          valueListenable: ThemeSettings.mode,
          builder: (context, mode, _) => SectionCard(
            title: tr('Apparence'),
            icon: mode == ThemeSettings.modeLight
                ? Icons.light_mode
                : (mode == ThemeSettings.modeNightBlue
                      ? Icons.bedtime
                      : (mode == ThemeSettings.modeCustom
                            ? Icons.palette
                            : Icons.dark_mode)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Choisis le thème. Le clair reste le défaut ; ton choix est '
                  'conservé sur le téléphone.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
                const SizedBox(height: 12),
                _ThemeModeSelector(mode: mode),
              ],
            ),
          ),
        ),
        ValueListenableBuilder<int>(
          valueListenable: ThemeSettings.mode,
          builder: (context, mode, _) => mode == ThemeSettings.modeCustom
              ? const _CustomThemeEditor()
              : const SizedBox.shrink(),
        ),
        PhotoBackgroundCard(onPick: _pickPhoto),
        ValueListenableBuilder<double>(
          valueListenable: TextScaleSettings.scale,
          builder: (context, scale, _) => SectionCard(
            title: tr('Taille du texte'),
            icon: Icons.text_fields,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Agrandit le texte sans réduire les cibles tactiles (48 dp). '
                  'Valeur conservée sur le téléphone.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in TextScaleSettings.options)
                      AccessibleButton(
                        label: TextScaleSettings.label(option),
                        icon: option == TextScaleSettings.extraLarge
                            ? Icons.text_format
                            : Icons.text_fields,
                        filled: scale == option,
                        tooltip: 'Échelle du texte ×$option',
                        onPressed: () => TextScaleSettings.set(option),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: KioskSettings.enabled,
          builder: (context, enabled, _) => SectionCard(
            title: tr('Mode kiosque'),
            icon: Icons.fullscreen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccessibleSwitchTile(
                  value: enabled,
                  onChanged: (v) => KioskSettings.setEnabled(v),
                  title: tr('Interface sans barres'),
                  subtitle:
                      'Masque la barre d’état et la navigation. '
                      'Un bouton « QUITTER LE MODE KIOSQUE » reste visible.',
                  icon: Icons.fullscreen,
                ),
                const SizedBox(height: 8),
                Text(
                  'Ce n’est PAS un verrouillage de sécurité : Android reste '
                  'accessible, aucun épinglage d’écran n’est forcé. '
                  'Le nettoyage et la surveillance ne sont jamais désactivés.',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: HapticSettings.enabled,
          builder: (context, enabled, _) => SectionCard(
            title: tr('Confort tactile'),
            icon: Icons.vibration,
            child: AccessibleSwitchTile(
              value: enabled,
              onChanged: (v) => HapticSettings.setEnabled(v),
              title: tr('Retour haptique'),
              subtitle: 'Vibration légère lors des actions (désactivable)',
              icon: Icons.vibration,
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: CompactModeSettings.enabled,
          builder: (context, compact, _) => SectionCard(
            title: tr('Mode compact'),
            icon: Icons.density_medium,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccessibleSwitchTile(
                  value: compact,
                  onChanged: (v) => CompactModeSettings.setEnabled(v),
                  title: tr('Interface plus dense'),
                  subtitle:
                      'Cartes et icônes réduites, cibles tactiles '
                      'toujours ≥ 48 dp, tooltips et Semantics conservés.',
                  icon: Icons.density_medium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Compatible avec les 4 thèmes, le contraste élevé, le RTL '
                  'arabe et le mode dyslexie. Enregistré avant le premier '
                  'affichage : aucun décalage au démarrage.',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: LowInkSettings.enabled,
          builder: (context, lowInk, _) => SectionCard(
            title: tr('Mode faible encre'),
            icon: Icons.brush,
            child: AccessibleSwitchTile(
              value: lowInk,
              onChanged: (v) => LowInkSettings.setEnabled(v),
              title: tr('Affichage sobre'),
              subtitle:
                  'Moins d’ombres, de dégradés et de transparences. '
                  'Compatibles avec les 3 thèmes ; le nettoyage et la '
                  'surveillance restent actifs.',
              icon: Icons.brush,
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: HighContrastSettings.enabled,
          builder: (context, highContrast, _) => SectionCard(
            title: tr('Contraste élevé'),
            icon: Icons.contrast,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccessibleSwitchTile(
                  value: highContrast,
                  onChanged: (v) => HighContrastSettings.setEnabled(v),
                  title: tr('Contraste élevé'),
                  subtitle: tr(
                    'Palette Very High Contrast : fond noir, texte blanc, '
                    'bordures épaisses. Compatible avec les 4 thèmes.',
                  ),
                  icon: Icons.contrast,
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Le choix est conservé sur le téléphone. Aucune couleur '
                    'ni police n’est modifiée pour les nettoyages.',
                  ),
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: DyslexiaSettings.enabled,
          builder: (context, enabled, _) => SectionCard(
            title: tr('Mode dyslexie'),
            icon: Icons.text_fields,
            child: AccessibleSwitchTile(
              value: enabled,
              onChanged: (v) => DyslexiaSettings.setEnabled(v),
              title: tr('Espacement et interlignage généreux'),
              subtitle:
                  'Contraste doux, police espacée, cibles toujours ≥ 48 dp.',
              icon: Icons.text_fields,
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: SoundFeedback.enabled,
          builder: (context, enabled, _) => SectionCard(
            title: tr('Sons discrets'),
            icon: Icons.volume_up,
            child: AccessibleSwitchTile(
              value: enabled,
              onChanged: (v) => SoundFeedback.setEnabled(v),
              title: tr('Sons de fin d’analyse et de mise à jour'),
              subtitle:
                  'Sons système courts, désactivables, sans dépendance '
                  'supplémentaire. Le mode silencieux d’Android est respecté.',
              icon: Icons.volume_up,
            ),
          ),
        ),
        SectionCard(
          title: tr('Transparence et historique local'),
          icon: Icons.visibility,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AccessibleButton(
                    label: 'HISTORIQUE DES PERMISSIONS',
                    icon: Icons.fact_check,
                    filled: false,
                    tooltip:
                        'Consulter le journal local horodaté des autorisations',
                    onPressed: () {
                      HapticSettings.tap();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const PermissionHistoryScreen(),
                        ),
                      );
                    },
                  ),
                  AccessibleButton(
                    label: 'COMPARER LES VERSIONS',
                    icon: Icons.compare_arrows,
                    filled: false,
                    tooltip:
                        'Notes, tailles et SHA-256 de deux releases réelles',
                    onPressed: () {
                      HapticSettings.tap();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const VersionCompareScreen(),
                        ),
                      );
                    },
                  ),
                  AccessibleButton(
                    label: 'ASSISTANT MISE À JOUR',
                    icon: Icons.help_outline,
                    filled: false,
                    tooltip:
                        'Procédure stable, deux dernières releases et clé GPG',
                    onPressed: () {
                      HapticSettings.tap();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const UpdateAssistantScreen(),
                        ),
                      );
                    },
                  ),
                  AccessibleButton(
                    label: 'HISTORIQUE DES SUGGESTIONS',
                    icon: Icons.history_edu,
                    filled: false,
                    tooltip:
                        'Consulter, exporter et purger le journal local des suggestions',
                    onPressed: () {
                      HapticSettings.tap();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const SuggestionHistoryScreen(),
                        ),
                      );
                    },
                  ),
                  AccessibleButton(
                    label: 'CARTE DES MODULES',
                    icon: Icons.dashboard_customize,
                    filled: false,
                    tooltip: 'Voir les catégories et outils réels avec leur état',
                    onPressed: () {
                      HapticSettings.tap();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const ModuleMapScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        ValueListenableBuilder<String>(
          valueListenable: LanguageSettings.code,
          builder: (context, language, _) => SectionCard(
            title: tr('Langue'),
            icon: Icons.language,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(
                    'Le français reste le défaut. L’arabe applique une '
                    'interface de droite à gauche (RTL), sans toucher aux '
                    'identifiants ni aux canaux.',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AccessibleButton(
                      label: tr('Français'),
                      icon: Icons.translate,
                      filled: language == LanguageSettings.french,
                      tooltip: tr('Afficher l’interface en français'),
                      onPressed: () =>
                          LanguageSettings.set(LanguageSettings.french),
                    ),
                    AccessibleButton(
                      label: tr('Arabe'),
                      icon: Icons.translate,
                      filled: language == LanguageSettings.arabic,
                      tooltip: tr('Afficher l’interface en arabe (RTL)'),
                      onPressed: () =>
                          LanguageSettings.set(LanguageSettings.arabic),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SectionCard(
          title: tr('Réglages · import / export'),
          icon: Icons.tune,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Exporte les préférences dans Téléchargements/The Golden Clean '
                '(reglages_<horodatage>.json). Le journal, l’historique, les '
                'caches et les secrets ne sont jamais exportés. '
                'Le fichier est signé en HMAC-SHA256 avec une clé générée '
                'localement et conservée dans les préférences : ce n’est PAS '
                'un keystore matériel et la clé n’est jamais affichée ni '
                'exportée. Un ancien export non signé nécessite une '
                'confirmation explicite.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AccessibleButton(
                    label: tr('EXPORTER'),
                    icon: Icons.file_upload,
                    filled: false,
                    tooltip: 'Écrire les réglages dans un fichier JSON',
                    onPressed: _exportSettings,
                  ),
                  AccessibleButton(
                    label: tr('IMPORTER'),
                    icon: Icons.file_download,
                    filled: false,
                    tooltip: 'Choisir un fichier JSON puis confirmer avant écrasement',
                    onPressed: _importSettings,
                  ),
                  AccessibleButton(
                    label: tr('HISTORIQUE DES RÉGLAGES'),
                    icon: Icons.history,
                    filled: false,
                    tooltip: tr(
                      'Consulter et exporter les changements enregistrés',
                    ),
                    onPressed: () {
                      HapticSettings.tap();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const SettingsHistoryScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
              if (_settingsMessage.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _settingsMessage,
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
          title: tr('Rapport HTML'),
          icon: Icons.description,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Génère un document HTML autonome avec le thème courant, '
                'les statistiques de l’appareil, l’historique 30 jours, les '
                'profils, les autorisations et les limites de sécurité. '
                'Aucun réseau, aucune donnée inventée, aucun secret.',
                style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
              ),
              const SizedBox(height: 12),
              AccessibleButton(
                label: tr('GÉNÉRER LE RAPPORT'),
                icon: Icons.file_upload,
                filled: false,
                tooltip:
                    'Écrire rapport_<horodatage>.html dans Téléchargements',
                onPressed: _exportReport,
              ),
              if (_reportMessage.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  _reportMessage,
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
          title: tr('Guide d’accessibilité'),
          icon: Icons.accessibility_new,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr(
                  'Android empêche une application d’activer elle-même son '
                  'service d’accessibilité ou de retirer le badge « application '
                  'restreinte ». Aucun contournement n’est tenté : voici la '
                  'procédure officielle et l’état réel du service.',
                ),
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              AccessibleButton(
                label: tr('OUVRIR LE GUIDE'),
                icon: Icons.help_outline,
                filled: false,
                tooltip:
                    'Lire le guide FR/AR et vérifier l’état réel du service',
                onPressed: () {
                  HapticSettings.tap();
                  Navigator.of(context).push<void>(
                    MaterialPageRoute<void>(
                      builder: (_) => const AccessibilityGuideScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const PermissionsCard(),
        SectionCard(
          title: tr('Historique des versions'),
          icon: Icons.history,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Versions téléchargées réellement présentes dans '
                'Téléchargements/The Golden Clean et versions signalées par '
                'l’application. Aucune entrée n’est inventée.',
                style: TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 12),
              AccessibleButton(
                label: tr('OUVRIR L’HISTORIQUE DES VERSIONS'),
                icon: Icons.folder_open,
                filled: false,
                tooltip: 'Lire le dossier des APK et les traces locales',
                onPressed: _busyVersionHistory ? null : _openVersionHistory,
              ),
              if (_versionMessage.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_versionMessage, style: const TextStyle(fontSize: 12)),
              ],
              const SizedBox(height: 10),
              if (_versionHistory.isEmpty)
                const Text(
                  'Aucune version installée signalée pour le moment.',
                  style: TextStyle(fontSize: 13),
                )
              else
                for (final line in _versionHistory.take(10))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(line, style: const TextStyle(fontSize: 12)),
                  ),
            ],
          ),
        ),
        const GpgSignatureCard(),
        SectionCard(
          title: tr('Ce que fait cette version'),
          icon: Icons.verified_user,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Bullet(
                'Vérifie GitHub au lancement, télécharge et vérifie le SHA-256',
              ),
              _Bullet('Deux choix : télécharger dans l’app ou ouvrir GitHub'),
              _Bullet(
                'Installation uniquement après accord et confirmation Android',
              ),
              _Bullet('Analyse 7 catégories de caches et résidus réels'),
              _Bullet('Écrit chaque action dans le Journal'),
              _Bullet('Aucun fichier système supprimé, aucun root requis'),
            ],
          ),
        ),
        SectionCard(
          title: tr('Règles de sécurité'),
          icon: Icons.security,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Bullet('Whitelist stricte des dossiers nettoyés'),
              _Bullet('Aucun fichier système ni sécurité touché'),
              _Bullet('Choix des catégories avant suppression'),
              _Bullet('Journal complet conservé sur le téléphone'),
            ],
          ),
        ),
        SectionCard(
          title: tr('Ce que l’application ne fait pas'),
          icon: Icons.visibility_off_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              _Bullet('Pas de root : aucun accès à /data ni au /cache système'),
              _Bullet(
                'Pas de fermeture des processus des autres applications '
                '(leur mémoire est seulement lue et affichée)',
              ),
              _Bullet('Pas de suppression des dossiers privés des autres apps'),
              _Bullet(
                'Pas d’installation silencieuse d’APK : la confirmation '
                'système Android est toujours obligatoire',
              ),
              _Bullet(
                'Pas de télémétrie : aucune donnée n’est envoyée ; seul '
                'GitHub Releases est contacté pour vérifier les mises à jour',
              ),
              _Bullet(
                'Autorisation « Tous les fichiers » '
                '(MANAGE_EXTERNAL_STORAGE) : demandée via l’écran Android '
                'officiel, utilisée uniquement pour les caches publics et '
                'les fichiers que tu sélectionnes',
              ),
              _Bullet(
                'Corbeille / quarantaine : les fichiers choisis sont '
                'déplacés dans le stockage interne de l’application '
                '(filesDir/quarantine) et peuvent être restaurés ; la '
                'suppression définitive, elle, est irréversible',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Éditeur du 4e thème : pastilles prédéfinies puis saisie `#RRGGBB`.
/// Rien n'est appliqué avant le bouton « APPLIQUER » et validation stricte.
class _CustomThemeEditor extends StatefulWidget {
  const _CustomThemeEditor();

  @override
  State<_CustomThemeEditor> createState() => _CustomThemeEditorState();
}

class _CustomThemeEditorState extends State<_CustomThemeEditor> {
  final TextEditingController _accent = TextEditingController();
  final TextEditingController _bg = TextEditingController();
  final TextEditingController _text = TextEditingController();
  String _message = '';

  static const List<CustomThemeColors> _presets = <CustomThemeColors>[
    CustomThemeColors(
      accentHex: '#C9A227',
      bgHex: '#FAF6EA',
      textHex: '#3A2E10',
    ),
    CustomThemeColors(
      accentHex: '#E3BA55',
      bgHex: '#17120A',
      textHex: '#F6E7B4',
    ),
    CustomThemeColors(
      accentHex: '#E3BA55',
      bgHex: '#0B1220',
      textHex: '#EAF1FF',
    ),
    CustomThemeColors(
      accentHex: '#FFD54F',
      bgHex: '#000000',
      textHex: '#FFFFFF',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _syncFields(CustomThemeSettings.colors.value);
    CustomThemeSettings.colors.addListener(_onColorsChanged);
  }

  @override
  void dispose() {
    CustomThemeSettings.colors.removeListener(_onColorsChanged);
    _accent.dispose();
    _bg.dispose();
    _text.dispose();
    super.dispose();
  }

  void _onColorsChanged() {
    if (!mounted) return;
    setState(() {
      _syncFields(CustomThemeSettings.colors.value);
      _message = 'Thème personnalisé appliqué.';
    });
  }

  void _syncFields(CustomThemeColors colors) {
    _accent.text = colors.accentHex;
    _bg.text = colors.bgHex;
    _text.text = colors.textHex;
  }

  Future<void> _apply() async {
    final ok = await CustomThemeSettings.apply(
      _accent.text,
      _bg.text,
      _text.text,
    );
    if (!mounted) return;
    setState(() {
      _message = ok
          ? 'Couleurs appliquées.'
          : 'Format invalide : utilise #RRGGBB pour les trois couleurs. '
                'Aucune couleur n’a été modifiée.';
    });
    if (ok) await ThemeSettings.setMode(ThemeSettings.modeCustom);
  }

  Widget _field(String label, TextEditingController controller) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: controller,
      textCapitalization: TextCapitalization.characters,
      maxLength: 7,
      decoration: InputDecoration(
        labelText: label,
        hintText: '#RRGGBB',
        filled: true,
        fillColor: AppColors.surface(context),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: tr('Thème personnalisé'),
      icon: Icons.palette,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Choisis une palette puis ajuste les trois couleurs. '
            'Les modes clair, or/sombre et bleu nuit ne sont pas modifiés.',
            style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (var i = 0; i < _presets.length; i++)
                Semantics(
                  button: true,
                  label:
                      'Palette prédéfinie ${i + 1} : accent '
                      '${_presets[i].accentHex}, fond ${_presets[i].bgHex}, '
                      'texte ${_presets[i].textHex}',
                  child: Tooltip(
                    message:
                        'Accent ${_presets[i].accentHex} · '
                        'fond ${_presets[i].bgHex} · texte ${_presets[i].textHex}',
                    child: GestureDetector(
                      onTap: () {
                        HapticSettings.tap();
                        setState(() => _syncFields(_presets[i]));
                      },
                      child: Container(
                        width: kMinTouchTarget,
                        height: kMinTouchTarget,
                        decoration: BoxDecoration(
                          color: _presets[i].accent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.outline(context),
                            width: 3,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _field('Accent', _accent),
          _field('Fond', _bg),
          _field('Texte', _text),
          AccessibleButton(
            label: 'APPLIQUER',
            icon: Icons.check,
            onPressed: _apply,
            tooltip: 'Valider les trois couleurs au format #RRGGBB',
          ),
          if (_message.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              _message,
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            ),
          ],
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  final String text;
  const _Bullet(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.check_circle, color: AppColors.mint(context), size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 13, color: AppColors.ink(context)),
          ),
        ),
      ],
    ),
  );
}

class _ThemeOption {
  const _ThemeOption(this.value, this.label, this.icon, this.tooltip);

  final int value;
  final String label;
  final IconData icon;
  final String tooltip;
}

/// Sélecteur de thème en boutons segmentés : 48 dp, tooltip et Semantics.
class _ThemeModeSelector extends StatelessWidget {
  const _ThemeModeSelector({required this.mode});

  final int mode;

  static const List<_ThemeOption> _options = <_ThemeOption>[
    _ThemeOption(
      ThemeSettings.modeLight,
      'CLAIR',
      Icons.light_mode,
      'Fond clair ivoire et accents or',
    ),
    _ThemeOption(
      ThemeSettings.modeDarkGold,
      'OR/SOMBRE',
      Icons.dark_mode,
      'Fond sombre chaud et or clair',
    ),
    _ThemeOption(
      ThemeSettings.modeNightBlue,
      'BLEU NUIT',
      Icons.bedtime,
      'Fond bleu nuit, panneaux bleus et accents or',
    ),
    _ThemeOption(
      ThemeSettings.modeCustom,
      'PERSONNALISÉ',
      Icons.palette,
      'Couleurs accent / fond / texte choisies ci-dessous',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final option in _options)
          Semantics(
            button: true,
            selected: mode == option.value,
            label: '${option.label}. ${option.tooltip}',
            child: Tooltip(
              message: option.tooltip,
              child: SizedBox(
                height: kMinTouchTarget,
                child: ElevatedButton.icon(
                  onPressed: () {
                    HapticSettings.tap();
                    ThemeSettings.setMode(option.value);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: mode == option.value
                        ? AppColors.primary(context)
                        : AppColors.surface(context),
                    foregroundColor: mode == option.value
                        ? AppColors.onPrimary(context)
                        : AppColors.primary(context),
                    side: mode == option.value
                        ? null
                        : BorderSide(color: AppColors.outline(context)),
                    minimumSize: const Size(120, kMinTouchTarget),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(option.icon, size: 18),
                  label: Text(
                    option.label,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Parcours guidé du nettoyage : introduction -> analyse -> sélection
/// explicite -> résumé exact -> confirmation -> nettoyage -> résultat réel.
class GuidedCleanScreen extends StatefulWidget {
  const GuidedCleanScreen({super.key});

  @override
  State<GuidedCleanScreen> createState() => _GuidedCleanScreenState();
}

class _GuidedCleanScreenState extends State<GuidedCleanScreen> {
  static const int _totalSteps = 7;

  /// Seules ces catégories peuvent être pré-cochées par l'action « sélection
  /// sûre ». Jamais tout n'est coché, et l'utilisateur doit confirmer.
  static const Set<String> _safeIds = <String>{
    'app_cache',
    'thumbnails',
    'app_caches',
  };

  int _step = 0;
  bool _scanning = false;
  bool _cleaning = false;
  bool _hasAccess = false;
  List<CleanCategory> _categories = <CleanCategory>[];
  final Set<String> _selected = <String>{};
  CleanResult? _result;

  List<CleanCategory> get _chosen =>
      _categories.where((c) => _selected.contains(c.id)).toList();

  Future<void> _analyse() async {
    if (!mounted) return;
    setState(() => _scanning = true);
    final access = await StatsService.hasStorageAccess();
    final list = await StatsService.scanCleanables();
    if (!mounted) return;
    setState(() {
      _hasAccess = access;
      _categories = list;
      // Par défaut, aucune case n'est cochée.
      _selected.clear();
      _scanning = false;
    });
  }

  void _goTo(int step) {
    HapticSettings.tap();
    setState(() => _step = step.clamp(0, _totalSteps - 1));
  }

  Future<void> _requestAccess() async {
    HapticSettings.tap();
    await StatsService.requestStorageAccess();
    await Future<void>.delayed(const Duration(seconds: 2));
    await _analyse();
  }

  void _selectSafe() {
    HapticSettings.tap();
    setState(() {
      _selected
        ..clear()
        ..addAll(
          _categories.where((c) => _safeIds.contains(c.id)).map((c) => c.id),
        );
    });
  }

  Future<void> _confirm() async {
    final chosen = _chosen;
    if (chosen.isEmpty) return;
    HapticSettings.light();
    final files = chosen.fold<int>(0, (sum, c) => sum + c.fileCount);
    final bytes = chosen.fold<int>(0, (sum, c) => sum + c.bytes);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Confirmation finale'),
        content: Text(
          '$files fichiers · ${formatBytes(bytes)} vont être supprimés.\n\n'
          'Cette action est définitive. Aucun fichier système n\'est concerné.',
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
            label: 'SUPPRIMER',
            icon: Icons.delete_forever,
            destructive: true,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _runClean();
  }

  Future<void> _runClean() async {
    if (_selected.isEmpty) return;
    setState(() {
      _cleaning = true;
      _result = null;
      _step = 5;
    });
    final result = await StatsService.cleanSelected(_selected.toList());
    if (!mounted) return;
    setState(() {
      _cleaning = false;
      _result = result;
      _step = 6;
    });
    // Source unique du graphique : le gain réellement mesuré.
    final titles = <String, String>{
      for (final category in _categories) category.id: category.title,
    };
    await cleanHistory.record(result, categoryTitles: titles);
    await _analyse();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Assistant guidé'),
        leading: AccessibleIconButton(
          icon: Icons.arrow_back,
          label: 'Retour au nettoyage',
          onPressed: _cleaning ? null : () => Navigator.of(context).pop(),
          color: Theme.of(context).brightness == Brightness.dark
              ? AppColors.primary(context)
              : const Color(0xFFFFF9E6),
        ),
      ),
      // Retour Android : on ne quitte pas le parcours pendant la suppression.
      body: PopScope<bool>(
        canPop: !_cleaning,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) HapticSettings.tap();
        },
        child: RefreshIndicator(
          onRefresh: _analyse,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _StepIndicator(step: _step),
              const SizedBox(height: 14),
              ..._buildStep(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStep() {
    switch (_step) {
      case 0:
        return [
          SectionCard(
            title: 'Étape 1 · Introduction',
            icon: Icons.flag,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sept étapes pour nettoyer sans surprise : analyse, choix '
                  'explicite, résumé exact, confirmation, nettoyage et résultat.',
                  style: TextStyle(fontSize: 13),
                ),
                SizedBox(height: 10),
                Text(
                  'Rien n’est coché automatiquement. Aucun fichier système ni '
                  'dossier privé des autres applications n’est touché : sans '
                  'root, Android l’interdit.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          AccessibleButton(
            label: 'COMMENCER',
            icon: Icons.play_arrow,
            tooltip: 'Lancer l’analyse guidée',
            onPressed: () {
              _goTo(1);
              _analyse();
            },
          ),
        ];

      case 1:
        final detected = _categories.fold<int>(0, (sum, c) => sum + c.bytes);
        return [
          if (!_hasAccess)
            SectionCard(
              title: tr('Accès aux fichiers'),
              icon: Icons.folder_shared,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Autorisation « Tous les fichiers » '
                    '(MANAGE_EXTERNAL_STORAGE) : écran Android officiel, '
                    'uniquement pour les caches publics et les fichiers choisis.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  AccessibleButton(
                    label: 'AUTORISER L’ACCÈS',
                    icon: Icons.lock_open,
                    tooltip:
                        'Demander l’accès aux fichiers publics via Android',
                    onPressed: _requestAccess,
                  ),
                ],
              ),
            ),
          SectionCard(
            title: 'Étape 2 · Analyse réelle',
            icon: Icons.search,
            child: _scanning
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary(context),
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_categories.length} catégories analysées · '
                        '${formatBytes(detected)} détectés',
                        style: const TextStyle(fontSize: 13),
                      ),
                      if (_categories.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Aucun élément détecté.',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.muted(context),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          AccessibleButton(
            label: 'CHOISIR LES ÉLÉMENTS',
            icon: Icons.arrow_forward,
            filled: false,
            tooltip: 'Ouvrir la sélection explicite des catégories',
            onPressed: _scanning ? null : () => _goTo(2),
          ),
        ];

      case 2:
        return [
          SectionCard(
            title: 'Étape 3 · Sélection explicite',
            icon: Icons.checklist,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Aucune case n’est cochée automatiquement. Coche uniquement '
                  'ce que tu veux supprimer.',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 10),
                AccessibleButton(
                  label: 'SÉLECTION SÛRE',
                  icon: Icons.verified_user,
                  filled: false,
                  tooltip:
                      'Coche seulement le cache de l’application, les '
                      'miniatures et les caches publics',
                  onPressed: _categories.isEmpty ? null : _selectSafe,
                ),
                const SizedBox(height: 8),
                if (_categories.isEmpty)
                  Text(
                    'Aucun élément détecté.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted(context),
                    ),
                  )
                else
                  ..._categories.map(
                    (c) => AccessibleCheckboxTile(
                      value: _selected.contains(c.id),
                      onChanged: (value) => setState(() {
                        if (value == true) {
                          _selected.add(c.id);
                        } else {
                          _selected.remove(c.id);
                        }
                      }),
                      icon: c.id == 'old_apks'
                          ? Icons.android
                          : Icons.delete_sweep,
                      title: c.title,
                      subtitle:
                          '${c.description}\n'
                          '${c.fileCount} fichiers · ${formatBytes(c.bytes)}',
                    ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: AccessibleButton(
                  label: 'RETOUR',
                  icon: Icons.arrow_back,
                  filled: false,
                  onPressed: () => _goTo(1),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AccessibleButton(
                  label: 'VOIR LE RÉSUMÉ',
                  icon: Icons.receipt_long,
                  tooltip: 'Afficher le résumé exact avant suppression',
                  onPressed: _selected.isEmpty ? null : () => _goTo(3),
                ),
              ),
            ],
          ),
        ];

      case 3:
        final chosen = _chosen;
        final files = chosen.fold<int>(0, (sum, c) => sum + c.fileCount);
        final bytes = chosen.fold<int>(0, (sum, c) => sum + c.bytes);
        return [
          SectionCard(
            title: 'Étape 4 · Résumé exact',
            icon: Icons.description,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$files fichiers · ${formatBytes(bytes)}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                ...chosen.map(
                  (c) => Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${c.title} : ${c.fileCount} fichiers · '
                      '${formatBytes(c.bytes)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Chiffres issus de l’analyse réelle. Le gain final est '
                  'mesuré après la suppression.',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(
                child: AccessibleButton(
                  label: 'MODIFIER',
                  icon: Icons.edit,
                  filled: false,
                  onPressed: () => _goTo(2),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AccessibleButton(
                  label: 'CONTINUER',
                  icon: Icons.arrow_forward,
                  onPressed: () => _goTo(4),
                ),
              ),
            ],
          ),
        ];

      case 4:
        final chosen = _chosen;
        final files = chosen.fold<int>(0, (sum, c) => sum + c.fileCount);
        final bytes = chosen.fold<int>(0, (sum, c) => sum + c.bytes);
        return [
          SectionCard(
            title: 'Étape 5 · Confirmation',
            icon: Icons.verified_user,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$files fichiers · ${formatBytes(bytes)} vont être '
                  'supprimés définitivement.',
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Dernière vérification : aucun fichier système, aucun root, '
                  'aucun dossier privé d’une autre application.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          AccessibleButton(
            label: 'CONFIRMER LA SUPPRESSION',
            icon: Icons.delete_forever,
            destructive: true,
            tooltip: 'Une dernière confirmation s’affiche avant la suppression',
            onPressed: _confirm,
          ),
          const SizedBox(height: 10),
          AccessibleButton(
            label: 'ANNULER',
            icon: Icons.close,
            filled: false,
            onPressed: () => _goTo(2),
          ),
        ];

      case 5:
        return [
          SectionCard(
            title: 'Étape 6 · Nettoyage en cours',
            icon: Icons.cleaning_services,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: CircularProgressIndicator(
                    color: AppColors.primary(context),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Suppression des catégories choisies…',
                  style: TextStyle(fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ];

      case 6:
        final result = _result;
        return [
          if (result != null)
            SectionCard(
              title: 'Étape 7 · Résultat réel',
              icon: Icons.check_circle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatBytes(result.freedBytes)} libérés · '
                    '${result.deletedFiles} fichiers supprimés',
                    style: TextStyle(
                      color: AppColors.mint(context),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...result.entries
                      .take(6)
                      .map(
                        (e) => Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '${e.time} · ${e.action} · ${e.detail}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          AccessibleButton(
            label: 'TERMINER',
            icon: Icons.check,
            tooltip: 'Retour au nettoyage',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ];

      default:
        return <Widget>[];
    }
  }
}

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({required this.step});

  final int step;

  @override
  Widget build(BuildContext context) {
    const total = 7;
    final label = 'Étape ${step + 1} sur $total';
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (step + 1) / total,
              minHeight: 6,
              backgroundColor: AppColors.backgroundDeep(context),
              valueColor: AlwaysStoppedAnimation<Color>(
                AppColors.primary(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
