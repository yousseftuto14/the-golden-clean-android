import 'package:flutter/material.dart';

import 'i18n.dart';
import 'models.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Message exact affiché avant toute action sur la corbeille applicative.
/// Android n'offre aucune corbeille système globale : la seule corbeille que
/// l'application peut garantir est sa quarantaine locale (filesDir/quarantine).
const String kTrashHonestNotice =
    "Android n'a pas de corbeille globale ; les fichiers SAF supprimés "
    'définitivement dépendent du fournisseur.';

/// Résumé calculé uniquement à partir des éléments réellement listés.
@immutable
class TrashSummary {
  const TrashSummary({required this.count, required this.bytes});

  final int count;
  final int bytes;

  bool get isEmpty => count == 0;
}

TrashSummary summarizeTrash(List<TrashItem> items) => TrashSummary(
      count: items.length,
      bytes: items.fold<int>(0, (sum, item) => sum + item.size),
    );

/// Corbeille applicative : liste réelle de la quarantaine locale, restauration
/// et vidage uniquement après récapitulatif exact et confirmation explicite.
class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  List<TrashItem> _items = <TrashItem>[];
  bool _loading = true;
  bool _busy = false;
  bool _acknowledged = false;
  String? _error;
  String _message = '';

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
    try {
      final items = await StatsService.getTrashItems();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Lecture de la corbeille impossible : $e';
        _loading = false;
      });
    }
  }

  Future<void> _restore(TrashItem item) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await StatsService.restoreQuarantine(item.name);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = result.ok
            ? 'Restauré : ${item.name}'
            : 'Restauration impossible : ${result.error ?? 'raison inconnue'}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'Restauration impossible : $e';
      });
    }
    await _load();
  }

  Future<void> _confirmEmpty() async {
    if (_busy || _acknowledged != true) return;
    final summary = summarizeTrash(_items);
    if (summary.isEmpty) return;
    HapticSettings.tap();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Vider la corbeille ?')),
        content: Text(
          '${summary.count} fichier(s), ${formatBytes(summary.bytes)} '
          'seront retirés définitivement de la quarantaine locale de '
          "l'application. $kTrashHonestNotice",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('ANNULER')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('VIDER LA CORBEILLE')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final result = await StatsService.emptyTrash();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _acknowledged = false;
        _message = result.failed.isEmpty
            ? '${result.count} fichier(s) retirés de la corbeille · '
                '${formatBytes(result.freedBytes)} libérés.'
            : '${result.count} fichier(s) retirés, '
                '${result.failed.length} échec(s) : ${result.failed.join(' ; ')}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = 'Vidage impossible : $e';
      });
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final summary = summarizeTrash(_items);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Corbeille')),
        actions: [
          AccessibleIconButton(
            icon: Icons.refresh,
            label: tr('Relire les fichiers réellement en quarantaine'),
            onPressed: _busy ? null : _load,
          ),
        ],
      ),
      body: SafeArea(
        child: FocusTraversalGroup(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SectionCard(
                title: tr('Limite honnête'),
                icon: Icons.info_outline,
                child: Text(
                  kTrashHonestNotice,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_error != null)
                SectionCard(
                  title: tr('Erreur de lecture'),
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
                      const SizedBox(height: 12),
                      AccessibleButton(
                        label: tr('RÉESSAYER'),
                        icon: Icons.refresh,
                        onPressed: _load,
                        tooltip: tr('Relire la corbeille locale'),
                      ),
                    ],
                  ),
                )
              else ...[
                SectionCard(
                  title: tr('Contenu réel'),
                  icon: Icons.inventory_2,
                  child: summary.isEmpty
                      ? Text(
                          tr('Aucun fichier dans la corbeille.'),
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.muted(context),
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '${summary.count} fichier(s) · '
                              '${formatBytes(summary.bytes)} au total',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink(context),
                              ),
                            ),
                            const SizedBox(height: 8),
                            ..._items.map(
                              (item) => Semantics(
                                label: '${item.name}, ${formatBytes(item.size)}'
                                    '${item.origin.isEmpty ? '' : ', origine ${item.origin}'}',
                                child: ListTile(
                                  minTileHeight: kMinTouchTarget,
                                  leading: Icon(
                                    Icons.restore,
                                    color: AppColors.primary(context),
                                  ),
                                  title: Text(
                                    item.name,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  subtitle: Text(
                                    '${formatBytes(item.size)}'
                                    '${item.origin.isEmpty ? '' : ' · ${item.origin}'}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.muted(context),
                                    ),
                                  ),
                                  trailing: Tooltip(
                                    message: 'Restaurer ${item.name}',
                                    child: SizedBox(
                                      width: kMinTouchTarget,
                                      height: kMinTouchTarget,
                                      child: IconButton(
                                        icon: const Icon(Icons.restore),
                                        onPressed:
                                            _busy ? null : () => _restore(item),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
                SectionCard(
                  title: tr('Vider la corbeille'),
                  icon: Icons.delete_forever,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CheckboxListTile(
                        value: _acknowledged,
                        onChanged: summary.isEmpty || _busy
                            ? null
                            : (value) => setState(() {
                                  _acknowledged = value ?? false;
                                }),
                        title: Text(
                          tr("J'ai compris que cette action est irréversible "
                              'pour la quarantaine locale.'),
                          style: const TextStyle(fontSize: 12),
                        ),
                        controlAffinity: ListTileControlAffinity.leading,
                      ),
                      const SizedBox(height: 8),
                      AccessibleButton(
                        label: tr('VIDER LA CORBEILLE'),
                        icon: Icons.delete_forever,
                        destructive: true,
                        busy: _busy,
                        onPressed: summary.isEmpty || !_acknowledged
                            ? null
                            : _confirmEmpty,
                        tooltip: tr(
                          'Effacer uniquement les fichiers réellement listés ci-dessus',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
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
    );
  }
}
