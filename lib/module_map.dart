import 'package:flutter/material.dart';

import 'clean_history.dart';
import 'custom_labels.dart';
import 'favorites.dart';
import 'hibernation.dart';
import 'models.dart';
import 'offline_mode.dart';
import 'removable.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

enum ModuleKind { category, tool }

enum ModuleKindFilter { all, categories, tools }

/// Carte des modules réellement présents dans l'application. Aucune valeur
/// n'est fabriquée : chaque champ provient d'un scan, d'une préférence locale,
/// de l'historique réel ou d'un état Android interrogé à l'ouverture.
@immutable
class ModuleInfo {
  const ModuleInfo({
    required this.id,
    required this.title,
    required this.kind,
    required this.detail,
    required this.permissionState,
    required this.available,
    required this.unavailableReason,
    required this.favorite,
    required this.customLabel,
    required this.lastAnalysis,
    required this.bytes,
    required this.fileCount,
    required this.samples,
  });

  final String id;
  final String title;
  final ModuleKind kind;
  final String detail;
  final String permissionState;
  final bool available;
  final String unavailableReason;
  final bool favorite;
  final String customLabel;
  final DateTime? lastAnalysis;
  final int bytes;
  final int fileCount;
  final List<String> samples;

  String get stateLabel => available ? 'disponible' : 'indisponible';

  String get lastAnalysisLabel =>
      lastAnalysis?.toIso8601String() ?? 'aucune analyse enregistrée';
}

List<ModuleInfo> buildModuleMap({
  required Iterable<CleanCategory> categories,
  required Set<String> favoriteIds,
  required Map<String, CustomLabel> labels,
  required Iterable<FreedCleanEntry> history,
  required bool storageAccess,
  required bool accessibilityGranted,
  required bool usbConnected,
  required bool offlineForced,
  String query = '',
  bool favoritesOnly = false,
  bool availableOnly = false,
  ModuleKindFilter kindFilter = ModuleKindFilter.all,
}) {
  final entries = history.toList();
  final modules = <ModuleInfo>[];

  for (final category in categories) {
    DateTime? last;
    for (final entry in entries) {
      if (!entry.categoryBytes.containsKey(category.id)) continue;
      if (last == null || entry.at.isAfter(last)) last = entry.at;
    }
    final custom = labels[category.id]?.label ?? '';
    modules.add(
      ModuleInfo(
        id: category.id,
        title: custom.isEmpty ? category.title : custom,
        kind: ModuleKind.category,
        detail: category.description,
        permissionState: category.requiresStorageAccess
            ? (storageAccess ? 'accordée' : 'requise · non accordée')
            : 'non requise',
        available: true,
        unavailableReason: '',
        favorite: favoriteIds.contains(category.id),
        customLabel: custom,
        lastAnalysis: last,
        bytes: category.bytes,
        fileCount: category.fileCount,
        samples: List<String>.unmodifiable(category.samples),
      ),
    );
  }

  // Identifiants d'outils locaux : ils ne sont jamais envoyés au plugin Kotlin
  // et ne remplacent aucun identifiant de catégorie existant.
  void addTool({
    required String id,
    required String title,
    required String detail,
    required bool available,
    required String unavailableReason,
    required String permissionState,
  }) {
    modules.add(
      ModuleInfo(
        id: id,
        title: title,
        kind: ModuleKind.tool,
        detail: detail,
        permissionState: permissionState,
        available: available,
        unavailableReason: available ? '' : unavailableReason,
        favorite: false,
        customLabel: '',
        lastAnalysis: null,
        bytes: 0,
        fileCount: 0,
        samples: const <String>[],
      ),
    );
  }

  addTool(
    id: 'tool.duplicates',
    title: 'Doublons',
    detail: 'Analyse hors thread UI avec verrou, progression et annulation.',
    available: storageAccess,
    unavailableReason: 'Accès « Tous les fichiers » non accordé.',
    permissionState: storageAccess ? 'accordée' : 'requise · non accordée',
  );
  addTool(
    id: 'tool.largeFiles',
    title: 'Gros fichiers anciens',
    detail: 'Lecture des tailles réelles, sans suppression automatique.',
    available: storageAccess,
    unavailableReason: 'Accès « Tous les fichiers » non accordé.',
    permissionState: storageAccess ? 'accordée' : 'requise · non accordée',
  );
  addTool(
    id: 'tool.treeBrowser',
    title: 'Arborescence SAF',
    detail: 'Navigation dossier par dossier avec mesure annulable.',
    available: true,
    unavailableReason: '',
    permissionState: 'SAF · aucune permission de stockage requise',
  );
  addTool(
    id: 'tool.folderCompare',
    title: 'Comparateur de dossiers',
    detail: 'Comparaison en lecture seule de deux dossiers choisis par SAF.',
    available: true,
    unavailableReason: '',
    permissionState: 'SAF · aucune permission de stockage requise',
  );
  addTool(
    id: 'tool.quarantine',
    title: 'Corbeille applicative',
    detail: 'Fichiers déplacés localement dans filesDir/quarantine.',
    available: true,
    unavailableReason: '',
    permissionState: 'stockage interne de l’application',
  );
  addTool(
    id: 'tool.hibernation',
    title: 'Hibernation',
    detail: 'Arrêt d’applications après confirmation, hors applications critiques.',
    available: accessibilityGranted,
    unavailableReason: 'Service d’accessibilité Android non activé.',
    permissionState: accessibilityGranted ? 'accordée' : 'requise · non accordée',
  );
  addTool(
    id: 'tool.usb',
    title: 'Analyse USB / OTG',
    detail: 'Copie depuis un périmètre SAF choisi explicitement.',
    available: usbConnected,
    unavailableReason: 'Aucun périmètre USB / OTG détecté à l’ouverture.',
    permissionState: usbConnected ? 'périmètre SAF accordé' : 'aucun périmètre',
  );
  addTool(
    id: 'tool.lan',
    title: 'Synchronisation locale LAN',
    detail: 'Échange local protégé par jeton, sans serveur externe.',
    available: true,
    unavailableReason: '',
    permissionState: 'réseau local uniquement',
  );
  addTool(
    id: 'tool.benchmark',
    title: 'Benchmark local',
    detail: 'Mesure locale annulable, aucune valeur affichée avant mesure.',
    available: true,
    unavailableReason: '',
    permissionState: 'aucune',
  );
  addTool(
    id: 'tool.suggestions',
    title: 'Suggestions contextuelles',
    detail: 'Journal local horodaté des suggestions acceptées ou ignorées.',
    available: true,
    unavailableReason: '',
    permissionState: 'aucune',
  );
  addTool(
    id: 'tool.repair',
    title: 'Réparation locale',
    detail: 'Détecte une préférence corrompue et restaure depuis une sauvegarde.',
    available: true,
    unavailableReason: '',
    permissionState: 'aucune',
  );
  addTool(
    id: 'tool.updates',
    title: 'Mises à jour',
    detail: 'Releases stables uniquement, vérification manuelle ou automatique.',
    available: !offlineForced,
    unavailableReason: 'Mode hors ligne forcé : aucune recherche automatique.',
    permissionState: offlineForced ? 'réseau désactivé' : 'HTTPS GitHub Releases',
  );

  final needle = query.trim().toLowerCase();
  return modules.where((module) {
    if (favoritesOnly && !module.favorite) return false;
    if (availableOnly && !module.available) return false;
    if (kindFilter == ModuleKindFilter.categories &&
        module.kind != ModuleKind.category) {
      return false;
    }
    if (kindFilter == ModuleKindFilter.tools &&
        module.kind != ModuleKind.tool) {
      return false;
    }
    if (needle.isEmpty) return true;
    return module.title.toLowerCase().contains(needle) ||
        module.id.toLowerCase().contains(needle) ||
        module.detail.toLowerCase().contains(needle);
  }).toList(growable: false);
}

/// Écran de consultation : les catégories sont relues via le scan existant et
/// les outils via leur état réel. Aucune action n'est déclenchée par la carte.
class ModuleMapScreen extends StatefulWidget {
  const ModuleMapScreen({super.key});

  @override
  State<ModuleMapScreen> createState() => _ModuleMapScreenState();
}

class _ModuleMapScreenState extends State<ModuleMapScreen> {
  List<CleanCategory> _categories = <CleanCategory>[];
  bool _storageAccess = false;
  bool _accessibilityGranted = false;
  bool _usbConnected = false;
  bool _loading = true;
  String _message = '';
  final TextEditingController _search = TextEditingController();
  String _query = '';
  bool _favoritesOnly = false;
  bool _availableOnly = false;
  ModuleKindFilter _kind = ModuleKindFilter.all;

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      if (mounted) setState(() => _query = _search.text);
    });
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _message = '';
    });
    final results = await Future.wait<Object?>([
      StatsService.scanCleanables(),
      StatsService.hasStorageAccess(),
      HibernationService.isAccessibilityGranted(),
      RemovableService.getUsbOtgStatus(),
    ]);
    if (!mounted) return;
    final usb = results[3] as UsbOtgStatus;
    setState(() {
      _categories = results[0] as List<CleanCategory>;
      _storageAccess = results[1] as bool;
      _accessibilityGranted = results[2] as bool;
      _usbConnected = usb.connected;
      _loading = false;
      _message = 'État lu localement : aucune donnée n’est inventée.';
    });
  }

  List<ModuleInfo> get _modules => buildModuleMap(
        categories: _categories,
        favoriteIds: CleaningFavorites.ids.value.toSet(),
        labels: CustomLabels.entries.value,
        history: cleanHistory.entries,
        storageAccess: _storageAccess,
        accessibilityGranted: _accessibilityGranted,
        usbConnected: _usbConnected,
        offlineForced: OfflineModeSettings.enabled.value,
        query: _query,
        favoritesOnly: _favoritesOnly,
        availableOnly: _availableOnly,
        kindFilter: _kind,
      );

  void _showDetails(ModuleInfo module) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(module.title),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Identifiant réel : ${module.id}'),
              const SizedBox(height: 8),
              Text('Type : ${module.kind.name}'),
              const SizedBox(height: 8),
              Text('Description : ${module.detail.isEmpty ? 'aucune' : module.detail}'),
              const SizedBox(height: 8),
              Text('État : ${module.stateLabel}'),
              if (module.unavailableReason.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Raison : ${module.unavailableReason}'),
              ],
              const SizedBox(height: 8),
              Text('Autorisation : ${module.permissionState}'),
              const SizedBox(height: 8),
              Text('Favori : ${module.favorite ? 'oui' : 'non'}'),
              const SizedBox(height: 8),
              Text(
                module.customLabel.isEmpty
                    ? 'Étiquette personnalisée : aucune'
                    : 'Étiquette personnalisée : ${module.customLabel}',
              ),
              const SizedBox(height: 8),
              Text('Dernière analyse : ${module.lastAnalysisLabel}'),
              if (module.kind == ModuleKind.category) ...[
                const SizedBox(height: 8),
                Text('${module.fileCount} fichiers · ${formatBytes(module.bytes)}'),
                if (module.samples.isNotEmpty)
                  Text('Exemples réels : ${module.samples.join(', ')}'),
              ],
            ],
          ),
        ),
        actions: [
          AccessibleButton(
            label: 'FERMER',
            icon: Icons.close,
            filled: false,
            tooltip: 'Fermer les détails sans rien modifier',
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final modules = _modules;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Carte des modules'),
        actions: [
          AccessibleIconButton(
            icon: Icons.refresh,
            label: 'Relire les états réels',
            tooltip: 'Relancer le scan local et les états d’autorisation',
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(
                labelText: 'Rechercher un module',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final filter in ModuleKindFilter.values)
                  AccessibleButton(
                    label: switch (filter) {
                      ModuleKindFilter.all => 'TOUS',
                      ModuleKindFilter.categories => 'CATÉGORIES',
                      ModuleKindFilter.tools => 'OUTILS',
                    },
                    icon: Icons.filter_list,
                    filled: _kind == filter,
                    tooltip: 'Filtrer les modules affichés',
                    onPressed: () => setState(() => _kind = filter),
                  ),
                AccessibleButton(
                  label: 'FAVORIS',
                  icon: Icons.star_border,
                  filled: _favoritesOnly,
                  tooltip: 'Afficher seulement les catégories favorites',
                  onPressed: () =>
                      setState(() => _favoritesOnly = !_favoritesOnly),
                ),
                AccessibleButton(
                  label: 'DISPONIBLES',
                  icon: Icons.check_circle_outline,
                  filled: _availableOnly,
                  tooltip: 'Afficher seulement les modules disponibles',
                  onPressed: () =>
                      setState(() => _availableOnly = !_availableOnly),
                ),
                if (_query.isNotEmpty || _favoritesOnly || _availableOnly)
                  AccessibleButton(
                    label: 'RÉINITIALISER',
                    icon: Icons.clear,
                    filled: false,
                    tooltip: 'Effacer la recherche et tous les filtres',
                    onPressed: () => setState(() {
                      _search.clear();
                      _query = '';
                      _favoritesOnly = false;
                      _availableOnly = false;
                      _kind = ModuleKindFilter.all;
                    }),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : modules.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Aucun module ne correspond : ajuste la recherche '
                            'ou réinitialise les filtres.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    : ListView.builder(
                        itemCount: modules.length + 1,
                        itemBuilder: (context, index) {
                          if (index == modules.length) {
                            return Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                _message,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.muted(context),
                                ),
                              ),
                            );
                          }
                          final module = modules[index];
                          return Semantics(
                            label:
                                '${module.title}, ${module.stateLabel}, '
                                'autorisation ${module.permissionState}',
                            child: Tooltip(
                              message: 'Voir les détails réels de ${module.title}',
                              child: Material(
                                type: MaterialType.transparency,
                                child: ListTile(
                                minLeadingWidth: 40,
                                leading: Icon(
                                  module.kind == ModuleKind.category
                                      ? Icons.cleaning_services
                                      : Icons.build_outlined,
                                  color: module.available
                                      ? AppColors.primary(context)
                                      : AppColors.muted(context),
                                ),
                                title: Text(
                                  '${module.favorite ? '★ ' : ''}${module.title}',
                                ),
                                subtitle: Text(
                                  '${module.kind.name} · ${module.stateLabel} · '
                                  '${module.permissionState}\n'
                                  '${module.lastAnalysisLabel}',
                                ),
                                onTap: () => _showDetails(module),
                              ),
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }
}
