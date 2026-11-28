import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'i18n.dart';
import 'services.dart';
import 'settings_history.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Consultation de l'historique réel des réglages et export local TXT/JSON/CSV.
class SettingsHistoryScreen extends StatefulWidget {
  const SettingsHistoryScreen({super.key});

  @override
  State<SettingsHistoryScreen> createState() => _SettingsHistoryScreenState();
}

class _SettingsHistoryScreenState extends State<SettingsHistoryScreen> {
  String _message = '';
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    settingsHistory.addListener(_onHistoryChanged);
  }

  @override
  void dispose() {
    settingsHistory.removeListener(_onHistoryChanged);
    super.dispose();
  }

  void _onHistoryChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _export(String format) async {
    if (_exporting) return;
    final entries = settingsHistory.entries;
    if (entries.isEmpty) {
      setState(() => _message = 'Aucun changement de réglage à exporter.');
      return;
    }
    setState(() {
      _exporting = true;
      _message = '';
    });
    try {
      final base = await StatsService.getDownloadsDirectory();
      if (base.isEmpty) {
        throw const FormatException('Dossier Téléchargements indisponible.');
      }
      final dir = Directory('$base${Platform.pathSeparator}The Golden Clean');
      if (!await dir.exists()) await dir.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final file = File(
        '${dir.path}${Platform.pathSeparator}historique_reglages_$stamp.$format',
      );
      // writeAsString utilise UTF-8 sans BOM ; les cellules CSV sont échappées.
      await file.writeAsString(
        formatSettingsHistory(format, entries),
        encoding: utf8,
        flush: true,
      );
      if (!mounted) return;
      setState(() => _message = 'Exporté : ${file.path}');
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Export impossible : $e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = settingsHistory.entries.reversed.toList(growable: false);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Historique des réglages')),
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
                  'Seuls les changements réellement effectués sur cet appareil '
                  'sont conservés ($kSettingsHistoryMaxEntries maximum), '
                  'avec l’heure locale au format ISO. Aucun réglage n’est lu '
                  'depuis Internet et aucune valeur n’est inventée.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.muted(context),
                  ),
                ),
              ),
              SectionCard(
                title: tr('Exporter'),
                icon: Icons.file_upload,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final format in <String>['txt', 'json', 'csv'])
                      AccessibleButton(
                        label: format.toUpperCase(),
                        icon: Icons.download,
                        filled: false,
                        busy: _exporting,
                        onPressed: entries.isEmpty ? null : () => _export(format),
                        tooltip:
                            'Écrire historique_reglages_<horodatage>.$format '
                            'dans Téléchargements/The Golden Clean',
                      ),
                  ],
                ),
              ),
              SectionCard(
                title: tr('Changements enregistrés'),
                icon: Icons.history,
                child: entries.isEmpty
                    ? Text(
                        tr('Aucun changement de réglage enregistré.'),
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.muted(context),
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: entries
                            .map(
                              (entry) => Semantics(
                                label: '${entry.key} : '
                                    '${entry.oldValue ?? 'aucune valeur'} vers '
                                    '${entry.newValue ?? 'aucune valeur'}, '
                                    'le ${entry.at.toIso8601String()}, '
                                    'source ${entry.source}',
                                child: ListTile(
                                  minTileHeight: kMinTouchTarget,
                                  leading: Icon(
                                    Icons.tune,
                                    color: AppColors.primary(context),
                                    size: 20,
                                  ),
                                  title: Text(
                                    entry.key,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  subtitle: Text(
                                    '${entry.oldValue ?? '(aucune)'} → '
                                    '${entry.newValue ?? '(aucune)'} · '
                                    '${entry.source}\n'
                                    '${entry.at.toIso8601String()}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.muted(context),
                                    ),
                                  ),
                                ),
                              ),
                            )
                            .toList(),
                      ),
              ),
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
              Text(
                '${entries.length} entrée(s) affichée(s) sur '
                '$kSettingsHistoryMaxEntries maximum.',
                style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
