import 'dart:async';
import 'package:flutter/material.dart';

import 'clean_history.dart';
import 'config.dart';
import 'models.dart';
import 'services.dart';
import 'state.dart';
import 'theme.dart';
import 'ui_kit.dart';
import 'update_dialog.dart';
import 'widgets.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  DeviceStats _stats = const DeviceStats();
  final List<double> _cpuHistory = List.filled(24, 0.0);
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
    final usedStorage = (_stats.totalStorage - _stats.freeStorage).clamp(0, 1 << 60);
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const _BrandHeader(),
          ValueListenableBuilder<String>(
            valueListenable: updateStatusNotifier,
            builder: (context, status, _) => SectionCard(
              title: 'Mise à jour automatique',
              icon: Icons.system_update,
              child: Row(
                children: [
                  Icon(Icons.check_circle, color: AppColors.mint(context), size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      status,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.ink(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SectionCard(
            title: 'Performance en direct',
            icon: Icons.speed,
            child: Column(
              children: [
                MetricBar(
                  label: 'Processeur',
                  percent: _stats.cpuPercent,
                  color: AppColors.primary(context),
                  trailing: '${_stats.cpuPercent.toStringAsFixed(0)} %',
                ),
                MetricBar(
                  label: 'Mémoire RAM',
                  percent: _stats.memoryPercent,
                  color: AppColors.sky(context),
                  trailing: '${_stats.memoryPercent.toStringAsFixed(0)} %',
                ),
                const SizedBox(height: 4),
                Sparkline(values: _cpuHistory, color: AppColors.primary(context)),
              ],
            ),
          ),
          SectionCard(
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
                StatTile(
                  label: 'Batterie',
                  value: _stats.batteryPercent < 0
                      ? '—'
                      : '${_stats.batteryPercent.toStringAsFixed(0)} %',
                  icon: Icons.battery_std,
                  color: Colors.amber,
                  subtitle: _stats.isCharging ? 'En charge' : 'Sur batterie',
                ),
                StatTile(
                  label: 'Version',
                  value: _stats.versionName.isEmpty
                      ? AppConfig.version
                      : _stats.versionName,
                  icon: Icons.info_outline,
                  color: AppColors.primary(context),
                ),
              ],
            ),
          ),
          SectionCard(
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
        ],
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  const _BrandHeader();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [kPrimary, kSky],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.all(Radius.circular(22)),
      ),
      child: const Column(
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final list = await StatsService.getProcesses();
    if (!mounted) return;
    setState(() {
      _processes = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _processes
        .where((p) => p.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: InputDecoration(
              hintText: 'Rechercher un processus…',
              prefixIcon: Icon(Icons.search, color: AppColors.primary(context)),
              filled: true,
              fillColor: AppColors.surface(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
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
                  ? const Center(child: Text('Aucun processus visible.'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final p = filtered[index];
                          return Card(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                backgroundColor:
                                    AppColors.backgroundDeep(context),
                                child: Icon(
                                  p.isSystem ? Icons.shield : Icons.apps,
                                  color: p.isSystem
                                      ? AppColors.sky(context)
                                      : AppColors.primary(context),
                                  size: 18,
                                ),
                              ),
                              title: Text(
                                p.name,
                                style: const TextStyle(fontSize: 13),
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text('PID ${p.pid}'),
                              trailing: Text(
                                '${p.memoryMb.toStringAsFixed(1)} Mo',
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

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    setState(() => _scanning = true);
    final access = await StatsService.hasStorageAccess();
    final list = await StatsService.scanCleanables();
    if (!mounted) return;
    setState(() {
      _hasAccess = access;
      _categories = list;
      // Sécurité : aucune catégorie n'est cochée automatiquement.
      _selected.clear();
      _scanning = false;
    });
  }

  Future<void> _requestAccess() async {
    await StatsService.requestStorageAccess();
    await Future<void>.delayed(const Duration(seconds: 2));
    await _prepare();
  }

  Future<void> _clean() async {
    if (_selected.isEmpty) return;
    setState(() {
      _cleaning = true;
      _result = null;
    });
    final result = await StatsService.cleanSelected(_selected.toList());
    if (!mounted) return;
    setState(() {
      _cleaning = false;
      _result = result;
    });
    // Unique source du graphique : le freedBytes réellement renvoyé par le nettoyage.
    await cleanHistory.record(result);
    await _prepare();
  }

  /// Résumé exact avant toute suppression (nombre d'éléments + octets).
  Future<void> _confirmClean() async {
    if (_selected.isEmpty) return;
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
            decoration: const BoxDecoration(
              gradient: LinearGradient(colors: [kPrimary, kSky]),
              borderRadius: BorderRadius.all(Radius.circular(20)),
            ),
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
                    tooltip: 'Autoriser l’accès aux fichiers publics via Android',
                    onPressed: _requestAccess,
                  ),
                ],
              ),
            ),
          SectionCard(
            title: 'Éléments à nettoyer',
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
                              subtitle: '${c.description}\n'
                                  '${c.fileCount} fichiers · ${formatBytes(c.bytes)}'
                                  '${c.samples.isEmpty ? '' : ' · ex. ${c.samples.first}'}',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: AccessibleButton(
                                  label: 'ANALYSER',
                                  icon: Icons.refresh,
                                  filled: false,
                                  tooltip: 'Relancer l’analyse des fichiers',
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
          if (_result != null)
            SectionCard(
              title: 'Résultat du nettoyage',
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
                  ..._result!.entries.take(6).map(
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
              return SectionCard(
                title: 'Espace libéré au fil des nettoyages',
                icon: Icons.bar_chart,
                child: values.isEmpty
                    ? Text(
                        'Aucun nettoyage pour le moment',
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
                            'Total libéré : '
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
              );
            },
          ),
          SectionCard(
            title: 'Limite honnête',
            icon: Icons.info_outline,
            child: Text(
              'Sans root, Android interdit la suppression des caches système '
              '(/data, /cache) et des dossiers privés des autres applications. '
              'The Golden Clean nettoie tout ce qui est accessible légalement : '
              'caches publics, miniatures, fichiers résiduels et anciens APK '
              'téléchargés. Rien n’est fait sans que tu le voies et le chooses.',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.muted(context),
              ),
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await StatsService.getStats();
    final list = await StatsService.scanCleanables();
    if (!mounted) return;
    setState(() {
      _stats = s;
      _categories = list;
    });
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
            title: 'Espace interne',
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
            title: 'Détail par catégorie',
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
            title: 'Informations',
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await StatsService.getCleanLog();
    if (!mounted) return;
    setState(() => _entries = list);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Journal des nettoyages',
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
                : Column(
                    children: _entries.map(
                      (e) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.backgroundDeep(context),
                          borderRadius: BorderRadius.circular(12),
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
                            Text(e.detail, style: const TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                    ).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [kPrimary, kSky]),
            borderRadius: BorderRadius.all(Radius.circular(22)),
          ),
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
        ValueListenableBuilder<String>(
          valueListenable: updateStatusNotifier,
          builder: (context, status, _) => SectionCard(
            title: 'Mises à jour automatiques',
            icon: Icons.cloud_download,
            child: Text(
              status,
              style: TextStyle(fontSize: 13, color: AppColors.ink(context)),
            ),
          ),
        ),
        SectionCard(
          title: 'Rechercher manuellement',
          icon: Icons.refresh,
          child: AccessibleButton(
            label: 'VÉRIFIER LES MISES À JOUR',
            icon: Icons.system_update,
            tooltip: 'Contacter GitHub Releases et afficher les choix de téléchargement',
            onPressed: () async {
              if (updateBusy.value) return;
              updateBusy.value = true;
              try {
                updateStatusNotifier.value = 'Recherche de mise à jour…';
                final release = await UpdateService.checkLatest(android: true);
                if (!context.mounted) return;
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
            },
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: ThemeSettings.dark,
          builder: (context, isDark, _) => SectionCard(
            title: 'Apparence',
            icon: isDark ? Icons.dark_mode : Icons.light_mode,
            child: AccessibleSwitchTile(
              value: isDark,
              onChanged: (v) => ThemeSettings.setDarkMode(v),
              title: 'Thème sombre doré',
              subtitle: 'Fond sombre chaud et or clair · le clair reste le défaut',
              icon: isDark ? Icons.dark_mode : Icons.light_mode,
            ),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: HapticSettings.enabled,
          builder: (context, enabled, _) => SectionCard(
            title: 'Confort tactile',
            icon: Icons.vibration,
            child: AccessibleSwitchTile(
              value: enabled,
              onChanged: (v) => HapticSettings.setEnabled(v),
              title: 'Retour haptique',
              subtitle: 'Vibration légère lors des actions (désactivable)',
              icon: Icons.vibration,
            ),
          ),
        ),
        FutureBuilder<List<String>>(
          future: StatsService.getVersionHistory(),
          builder: (context, snapshot) {
            final lines = snapshot.data ?? <String>[];
            return SectionCard(
              title: 'Historique des versions',
              icon: Icons.history,
              child: lines.isEmpty
                  ? const Text(
                      'Aucune version enregistrée pour le moment.',
                      style: TextStyle(fontSize: 13),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: lines.map((line) {
                        final parts = line.split('|');
                        final date = parts.first;
                        final version = parts.length > 1 ? parts.last : '';
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '$date · v$version',
                            style: const TextStyle(fontSize: 13),
                          ),
                        );
                      }).toList(),
                    ),
            );
          },
        ),
        SectionCard(
          title: 'Ce que fait cette version',
          icon: Icons.verified_user,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Bullet('Vérifie GitHub au lancement, télécharge et vérifie le SHA-256'),
              _Bullet('Deux choix : télécharger dans l’app ou ouvrir GitHub'),
              _Bullet('Installation uniquement après accord et confirmation Android'),
              _Bullet('Analyse 7 catégories de caches et résidus réels'),
              _Bullet('Écrit chaque action dans le Journal'),
              _Bullet('Aucun fichier système supprimé, aucun root requis'),
            ],
          ),
        ),
        SectionCard(
          title: 'Règles de sécurité',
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
          title: 'Ce que l’application ne fait pas',
          icon: Icons.visibility_off_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              _Bullet('Pas de root : aucun accès à /data ni au /cache système'),
              _Bullet('Pas de fermeture des processus des autres applications '
                  '(leur mémoire est seulement lue et affichée)'),
              _Bullet('Pas de suppression des dossiers privés des autres apps'),
              _Bullet('Pas d’installation silencieuse d’APK : la confirmation '
                  'système Android est toujours obligatoire'),
              _Bullet('Pas de télémétrie : aucune donnée n’est envoyée ; seul '
                  'GitHub Releases est contacté pour vérifier les mises à jour'),
              _Bullet('Autorisation « Tous les fichiers » '
                  '(MANAGE_EXTERNAL_STORAGE) : demandée via l’écran Android '
                  'officiel, utilisée uniquement pour les caches publics et '
                  'les fichiers que tu sélectionnes'),
              _Bullet('Corbeille / quarantaine : les fichiers choisis sont '
                  'déplacés dans le stockage interne de l’application '
                  '(filesDir/quarantine) et peuvent être restaurés ; la '
                  'suppression définitive, elle, est irréversible'),
            ],
          ),
        ),
      ],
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
