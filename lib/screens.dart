import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'config.dart';
import 'models.dart';
import 'services.dart';
import 'widgets.dart';

Future<void> showUpdateDialog(BuildContext context, ReleaseInfo release) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          const Icon(Icons.system_update, color: kPrimary),
          const SizedBox(width: 10),
          Text('Version ${release.version} disponible'),
        ],
      ),
      content: SingleChildScrollView(
        child: Text(
          release.notes.isEmpty ? 'Nouvelle version disponible.' : release.notes,
          style: const TextStyle(fontSize: 13),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Plus tard'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: kPrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Mettre à jour'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  String status = 'Téléchargement en cours…';
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Mise à jour'),
        content: Text(status),
      ),
    ),
  );
  try {
    final path = await UpdateService.download(release);
    if (!context.mounted) return;
    Navigator.pop(context);
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    if (isAndroid) {
      final ok = await StatsService.installApk(path);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ok
                  ? 'Installation lancée. Confirme sur ton téléphone.'
                  : 'Téléchargé dans $path. Ouvre le fichier pour installer.',
            ),
          ),
        );
      }
    } else {
      ProcessResult.open(path);
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Mise à jour refusée : $e')),
      );
    }
  }
}

/// Petit helper pour ouvrir un fichier sur desktop sans dépendance supplémentaire.
class ProcessResult {
  static void open(String path) {
    // Sur Windows, l'installateur est géré par l'application PC (Python/EXE).
    // Ici on affiche simplement le chemin dans les logs de debug.
    debugPrint('Update téléchargé : $path');
  }
}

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
          _BrandHeader(stats: _stats),
          SectionCard(
            title: 'Performance en direct',
            icon: Icons.speed,
            child: Column(
              children: [
                MetricBar(
                  label: 'Processeur',
                  percent: _stats.cpuPercent,
                  color: kPrimary,
                  trailing: '${_stats.cpuPercent.toStringAsFixed(0)} %',
                ),
                MetricBar(
                  label: 'Mémoire RAM',
                  percent: _stats.memoryPercent,
                  color: kSky,
                  trailing: '${_stats.memoryPercent.toStringAsFixed(0)} %',
                ),
                const SizedBox(height: 4),
                Sparkline(values: _cpuHistory, color: kPrimary),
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
                  color: kSky,
                ),
                StatTile(
                  label: 'Envoyé',
                  value: formatBytes(_stats.txBytes),
                  icon: Icons.upload,
                  color: kMint,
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
                  color: kPrimary,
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
              color: kMint,
              trailing: '${formatBytes(usedStorage)} / ${formatBytes(_stats.totalStorage)}',
            ),
          ),
        ],
      ),
    );
  }
}

class _BrandHeader extends StatelessWidget {
  final DeviceStats stats;
  const _BrandHeader({required this.stats});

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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            AppConfig.brand,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
          const SizedBox(height: 4),
          const Text(
            'Youssef Tuto14',
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Nettoyage sûr ·Monitoring clair ·Signé Youssef',
            style: TextStyle(color: Colors.white.withAlpha(220), fontSize: 12),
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
              prefixIcon: const Icon(Icons.search, color: kPrimary),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: kPrimary))
              : filtered.isEmpty
                  ? const Center(child: Text('Aucun processus visible.'))
                  : ListView.builder(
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
                              backgroundColor: kBackground,
                              child: Icon(
                                p.isSystem ? Icons.shield : Icons.apps,
                                color: p.isSystem ? kSky : kPrimary,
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
                              style: const TextStyle(
                                color: kPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        );
                      },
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
  bool _busy = false;
  String _result = '';

  Future<void> _clean() async {
    setState(() {
      _busy = true;
      _result = '';
    });
    final freed = await StatsService().cleanCaches();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _result = '${formatBytes(freed)} libérés dans les caches de l’application.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionCard(
          title: 'Nettoyage sûr',
          icon: Icons.cleaning_services,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Seuls les caches appartenant à Youssef Tuto14 sont vidés. '
                'Aucun fichier système, aucune application tierce.',
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _busy ? null : _clean,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    : const Icon(Icons.delete_sweep),
                label: const Text('Nettoyer les caches'),
              ),
              if (_result.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  _result,
                  style: const TextStyle(
                    color: kMint,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
        SectionCard(
          title: 'Ce que fait l’application',
          icon: Icons.verified_user,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Bullet('Vide le cache interne et externe de l’app'),
              _Bullet('Respecte le bac à sable Android'),
              _Bullet('Aucun root, aucun risque pour le téléphone'),
              _Bullet('Journal des actions conservé localement'),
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
          children: [
            const Icon(Icons.check_circle, color: kMint, size: 16),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
          ],
        ),
      );
}

class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key});

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  DeviceStats _stats = const DeviceStats();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await StatsService.getStats();
    if (!mounted) return;
    setState(() => _stats = s);
  }

  @override
  Widget build(BuildContext context) {
    final used = (_stats.totalStorage - _stats.freeStorage).clamp(0, 1 << 60);
    return ListView(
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
                color: kPrimary,
                trailing: formatBytes(used),
              ),
              MetricBar(
                label: 'Libre',
                percent: _stats.totalStorage > 0
                    ? _stats.freeStorage * 100 / _stats.totalStorage
                    : 0,
                color: kMint,
                trailing: formatBytes(_stats.freeStorage),
              ),
            ],
          ),
        ),
        SectionCard(
          title: 'Détails',
          icon: Icons.folder,
          child: Column(
            children: [
              _Row(label: 'Total', value: formatBytes(_stats.totalStorage)),
              _Row(label: 'Cache de l’app', value: 'géré par le nettoyage'),
              _Row(label: 'Paquet', value: _stats.packageName.isEmpty ? '—' : _stats.packageName),
            ],
          ),
        ),
      ],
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
            Text(label, style: const TextStyle(fontSize: 13)),
            Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                color: kPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      );
}

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  bool _checking = false;
  String _message = '';

  Future<void> _checkUpdate() async {
    setState(() {
      _checking = true;
      _message = '';
    });
    final release = await UpdateService.checkLatest(
      android: defaultTargetPlatform == TargetPlatform.android,
    );
    if (!mounted) return;
    setState(() => _checking = false);
    if (release == null) {
      setState(() => _message = 'Tu es à jour. Aucune nouvelle version.');
      return;
    }
    await showUpdateDialog(context, release);
  }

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
                'Youssef Tuto14',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Version $AppConfig.version · Application native',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Mises à jour à distance',
          icon: Icons.cloud_download,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'L’application reste locale. Elle interroge seulement GitHub '
                'Releases pour savoir si une nouvelle version existe. '
                'Rien n’est installé sans ton accord.',
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: _checking ? null : _checkUpdate,
                style: ElevatedButton.styleFrom(
                  backgroundColor: kPrimary,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: _checking
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    : const Icon(Icons.system_update),
                label: const Text('Vérifier les mises à jour'),
              ),
              if (_message.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(_message, style: const TextStyle(color: kMint)),
              ],
            ],
          ),
        ),
        SectionCard(
          title: 'Règles de sécurité',
          icon: Icons.security,
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Bullet('Whitelist stricte des chemins nettoyés'),
              _Bullet('Jamais de fichiers système ni de sécurité'),
              _Bullet('Démarrage et paramètres réversibles'),
              _Bullet('Journal complet de chaque action'),
            ],
          ),
        ),
      ],
    );
  }
}
