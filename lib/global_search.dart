import 'dart:async';

import 'package:flutter/material.dart';

import 'clean_history.dart';
import 'clean_profiles.dart';
import 'models.dart';
import 'services.dart';
import 'widgets.dart';

///Indices des onglets de `MainShell`. Ils doivent rester alignés avec
/// l'ordre de `_pages` / de la `BottomNavigationBar` de `main.dart`.
/// Ce fichier ne importe pas `main.dart` : l'écran passe un callback, ce qui
/// évite tout import circulaire.
abstract final class SearchTabs {
  static const int home = 0;
  static const int processes = 1;
  static const int cleaning = 2;
  static const int storage = 3;
  static const int log = 4;
  static const int tools = 5;
  static const int about = 6;
}

/// Limite stricte : aucune recherche ne renvoie plus de 200 résultats.
const int kGlobalSearchMaxResults = 200;

/// Un résultat est toujours issu de données réellement présentes sur
/// l'appareil : aucun texte n'est inventé ni complété.
@immutable
class GlobalSearchResult {
  final String source;
  final String title;
  final String snippet;
  final int targetTab;

  const GlobalSearchResult({
    required this.source,
    required this.title,
    required this.snippet,
    required this.targetTab,
  });
}

/// État partagé entre le champ de l'AppBar et la liste affichée sous celle-ci.
final ValueNotifier<String> globalSearchQuery = ValueNotifier<String>('');
final ValueNotifier<List<GlobalSearchResult>> globalSearchResults =
    ValueNotifier<List<GlobalSearchResult>>(const <GlobalSearchResult>[]);
final ValueNotifier<bool> globalSearchBusy = ValueNotifier<bool>(false);

/// Agrégation en lecture seule. Les sources sont exactement celles déjà
/// utilisées par l'application : journal natif, historique 30 jours, profils,
/// catégories de nettoyage et derniers processus connus.
class GlobalSearch {
  GlobalSearch._();

  static Timer? _debounce;
  static int _generation = 0;

  /// Déclenche une recherche après ~200 ms d'inactivité.
  static void setQuery(String raw) {
    globalSearchQuery.value = raw;
    _debounce?.cancel();
    if (raw.trim().isEmpty) {
      clear();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 200), () => run(raw));
  }

  /// Efface la requête, les résultats et le indicateur d'activité.
  static void clear() {
    _debounce?.cancel();
    _debounce = null;
    _generation++;
    globalSearchQuery.value = '';
    globalSearchResults.value = const <GlobalSearchResult>[];
    globalSearchBusy.value = false;
  }

  static bool _matches(String query, String a, String b, String c) =>
      a.toLowerCase().contains(query) ||
      b.toLowerCase().contains(query) ||
      c.toLowerCase().contains(query);

  static Future<List<T>> _safe<T>(Future<List<T>> source) async {
    try {
      return await source;
    } catch (e) {
      debugPrint('GlobalSearch: source indisponible: $e');
      return <T>[];
    }
  }

  /// Construit la liste des résultats. Les appels sont indépendants : une
  /// source indisponible ne bloque pas les autres.
  static Future<void> run(String raw) async {
    final query = raw.trim().toLowerCase();
    if (query.isEmpty) {
      clear();
      return;
    }
    final generation = ++_generation;
    globalSearchBusy.value = true;

    // Lecture seule : aucun service d'écriture n'est appelé ici.
    final logFuture = _safe(StatsService.getCleanLog());
    final categoriesFuture = _safe(StatsService.scanCleanables());
    final processesFuture = _safe(StatsService.getProcesses());
    final profilesFuture = _safe(CleanProfiles.loadProfiles());

    final results = <GlobalSearchResult>[];

    void add(String source, String title, String snippet, int tab) {
      if (results.length >= kGlobalSearchMaxResults) return;
      if (!_matches(query, source, title, snippet)) return;
      results.add(GlobalSearchResult(
        source: source,
        title: title,
        snippet: snippet,
        targetTab: tab,
      ));
    }

    try {
      final log = await logFuture;
      for (final entry in log) {
        add(
          'Journal',
          entry.action,
          '${entry.time} · ${entry.detail}',
          SearchTabs.log,
        );
      }

      for (final day in cleanHistory.last30Days()) {
        if (day.isEmpty) continue;
        final d = day.day;
        add(
          'Historique 30 jours',
          '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}',
          '${formatBytes(day.freedBytes)} libérés · '
              '${day.cleanCount} nettoyage(s) · ${day.deletedFiles} fichier(s)',
          SearchTabs.cleaning,
        );
      }

      final profiles = await profilesFuture;
      for (final profile in profiles) {
        add(
          'Profils',
          profile.name,
          'Catégories : ${profile.ids.join(', ')}',
          SearchTabs.cleaning,
        );
      }

      final categories = await categoriesFuture;
      for (final category in categories) {
        add(
          'Catégories de nettoyage',
          category.title,
          '${category.description} · ${formatBytes(category.bytes)} · '
              '${category.fileCount} fichier(s)',
          SearchTabs.cleaning,
        );
      }

      final processes = await processesFuture;
      for (final process in processes) {
        add(
          'Processus',
          process.name,
          'PID ${process.pid} · ${process.memoryMb.toStringAsFixed(1)} Mo'
          '${process.isSystem ? ' · système' : ''}',
          SearchTabs.processes,
        );
      }
    } finally {
      // Une recherche plus récente a pris le relais : on ignore ce résultat.
      if (generation == _generation) {
        globalSearchBusy.value = false;
        globalSearchResults.value = List<GlobalSearchResult>.unmodifiable(
          results.take(kGlobalSearchMaxResults),
        );
      }
    }
  }
}

/// Champ compact destiné à l'AppBar de `MainShell`.
class GlobalSearchField extends StatefulWidget {
  const GlobalSearchField({super.key});

  @override
  State<GlobalSearchField> createState() => _GlobalSearchFieldState();
}

class _GlobalSearchFieldState extends State<GlobalSearchField> {
  final TextEditingController _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    globalSearchQuery.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    globalSearchQuery.removeListener(_onQueryChanged);
    // Le champ ne vit que dans l'AppBar : on ne laisse pas de recherche en cours.
    GlobalSearch.clear();
    _controller.dispose();
    super.dispose();
  }

  void _onQueryChanged() {
    final value = globalSearchQuery.value;
    if (_controller.text != value) {
      _controller.text = value;
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: TextField(
        controller: _controller,
        onChanged: GlobalSearch.setQuery,
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 14, color: AppColors.ink(context)),
        decoration: InputDecoration(
          hintText: 'Rechercher dans l’application…',
          hintStyle: TextStyle(fontSize: 13, color: AppColors.muted(context)),
          prefixIcon: Icon(
            Icons.search,
            size: 20,
            color: AppColors.primary(context),
          ),
          suffixIcon: _controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Effacer la recherche',
                  icon: const Icon(Icons.close, size: 20),
                  color: AppColors.muted(context),
                  onPressed: GlobalSearch.clear,
                ),
          filled: true,
          fillColor: AppColors.surface(context).withAlpha(230),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(
              AppColors.cornerRadius(context, 12),
            ),
            borderSide: BorderSide(color: AppColors.outline(context)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(
              AppColors.cornerRadius(context, 12),
            ),
            borderSide: BorderSide(color: AppColors.outline(context)),
          ),
        ),
      ),
    );
  }
}

/// Liste cliquable affichée sous l'AppBar. Chaque ligne renvoie l'onglet cible
/// via [onSelect] ; aucun écran n'est importé directement ici.
class GlobalSearchResults extends StatelessWidget {
  final ValueChanged<int> onSelect;

  const GlobalSearchResults({super.key, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: globalSearchBusy,
      builder: (context, busy, _) => ValueListenableBuilder<List<GlobalSearchResult>>(
        valueListenable: globalSearchResults,
        builder: (context, results, _) {
          if (!busy && results.isEmpty) return const SizedBox.shrink();
          return Container(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            decoration: BoxDecoration(
              color: AppColors.surface(context),
              border: Border.all(color: AppColors.outline(context)),
              borderRadius: BorderRadius.circular(
                AppColors.cornerRadius(context, 16),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                  child: Text(
                    busy
                        ? 'Recherche en cours…'
                        : '${results.length} résultat(s) · max $kGlobalSearchMaxResults',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.muted(context),
                    ),
                  ),
                ),
                if (results.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                    child: Text(
                      'Aucune correspondance dans les données locales.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.muted(context),
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: 230,
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 8),
                      itemCount: results.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        color: AppColors.outline(context),
                      ),
                      itemBuilder: (context, i) {
                        final result = results[i];
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.search,
                            size: 18,
                            color: AppColors.primary(context),
                          ),
                          title: Text(
                            result.title,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.ink(context),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '${result.source} · ${result.snippet}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.muted(context),
                            ),
                          ),
                          onTap: () {
                            GlobalSearch.clear();
                            onSelect(result.targetTab);
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
