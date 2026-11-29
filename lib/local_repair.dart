import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'clean_history.dart';
import 'clean_profiles.dart';
import 'custom_labels.dart';
import 'offline_mode.dart';
import 'services.dart';
import 'suggestion_history.dart';
import 'ui_kit.dart';
import 'widgets.dart';

const String kLocalRepairBackupKey = 'local_repair_backups_v1';
const String kLocalRepairLogKey = 'local_repair_log_v1';
const int kMaxLocalRepairBackups = 5;
const int kMaxLocalRepairLogEntries = 50;

/// Clés JSON ou préférences susceptibles d'être réparées. L'historique de
/// nettoyage est traité avec une règle stricte : jamais supprimé, jamais
/// réécrit avec une valeur invalide.
const List<String> kRepairablePreferenceKeys = <String>[
  kCustomLabelsKey,
  kSuggestionHistoryKey,
  kCleanHistoryKey,
  kCleanProfilesKey,
  SettingsService.prefThemeMode,
  SettingsService.prefHaptic,
  SettingsService.prefLowInk,
  SettingsService.prefKiosk,
  SettingsService.prefHighContrast,
  SettingsService.prefLanguage,
  SettingsService.prefTextScale,
  SettingsService.prefCompactMode,
  SettingsService.prefCustomAccent,
  SettingsService.prefCustomBg,
  SettingsService.prefCustomText,
];

@immutable
class RepairBackup {
  const RepairBackup({required this.createdAt, required this.values});

  final DateTime createdAt;
  final Map<String, Object?> values;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'createdAt': createdAt.toIso8601String(),
        'values': values,
      };

  static RepairBackup? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final stamp = raw['createdAt'];
    final at = stamp is String ? DateTime.tryParse(stamp) : null;
    final values = raw['values'];
    if (at == null || values is! Map) return null;
    final clean = <String, Object?>{};
    values.forEach((key, value) {
      if (key is String &&
          (value is String || value is bool || value is int || value is double)) {
        clean[key] = value;
      }
    });
    return RepairBackup(createdAt: at, values: Map<String, Object?>.from(clean));
  }
}

@immutable
class RepairIssue {
  const RepairIssue({
    required this.key,
    required this.label,
    required this.reason,
    required this.restoreAvailable,
    required this.backupIndex,
  });

  final String key;
  final String label;
  final String reason;
  final bool restoreAvailable;
  final int backupIndex;
}

/// Validation indépendante de l'état chargé en mémoire : on vérifie la valeur
/// brute telle qu'elle est stockée dans les SharedPreferences.
bool isRepairableValueValid(String key, Object? value) {
  if (value == null) return true;
  switch (key) {
    case kCustomLabelsKey:
      if (value is! String) return false;
      try {
        final decoded = jsonDecode(value);
        return decoded is List;
      } catch (_) {
        return false;
      }
    case kSuggestionHistoryKey:
      if (value is! String || !isJsonPreferenceValid(key, value)) return false;
      try {
        return jsonDecode(value) is List;
      } catch (_) {
        return false;
      }
    case kCleanHistoryKey:
      if (value is! String) return false;
      try {
        final decoded = jsonDecode(value);
        if (decoded is! List) return false;
        return decoded.every(
          (item) => FreedCleanEntry.tryFromJson(item) != null,
        );
      } catch (_) {
        return false;
      }
    case kCleanProfilesKey:
      if (value is! String) return false;
      return CleanProfiles.parseProfiles(value) != null;
    case SettingsService.prefThemeMode:
      return value is int && value >= 0 && value <= 3;
    case SettingsService.prefHaptic:
    case SettingsService.prefLowInk:
    case SettingsService.prefKiosk:
    case SettingsService.prefHighContrast:
    case SettingsService.prefCompactMode:
      return value is bool;
    case SettingsService.prefLanguage:
      return value is String && value.isNotEmpty;
    case SettingsService.prefTextScale:
      return value is num && value >= 0.5 && value <= 2.0;
    case SettingsService.prefCustomAccent:
    case SettingsService.prefCustomBg:
    case SettingsService.prefCustomText:
      return value is String && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value);
    default:
      return true;
  }
}

String _labelFor(String key) {
  if (key == kSuggestionHistoryKey) return 'Historique des suggestions';
  if (key == kCleanHistoryKey) return 'Historique des nettoyages';
  if (key == kCustomLabelsKey) return 'Étiquettes personnalisées';
  if (key == kCleanProfilesKey) return 'Profils de nettoyage';
  return SettingsService.labelFor(key);
}

/// Détection et réparation locales. Aucune écriture n'est effectuée par la
/// détection : la restauration exige une confirmation explicite dans l'UI.
class LocalRepair {
  LocalRepair._();

  static final ValueNotifier<List<RepairIssue>> issues =
      ValueNotifier<List<RepairIssue>>(<RepairIssue>[]);
  static final ValueNotifier<List<String>> journal =
      ValueNotifier<List<String>>(<String>[]);

  static Future<List<RepairBackup>> loadBackups() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kLocalRepairBackupKey);
      if (raw == null || raw.isEmpty) return <RepairBackup>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <RepairBackup>[];
      final backups = decoded
          .map(RepairBackup.tryFromJson)
          .whereType<RepairBackup>()
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      if (backups.length > kMaxLocalRepairBackups) {
        backups.removeRange(0, backups.length - kMaxLocalRepairBackups);
      }
      return backups;
    } catch (e) {
      debugPrint('LocalRepair.loadBackups: $e');
      return <RepairBackup>[];
    }
  }

  static Future<List<String>> loadJournal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kLocalRepairLogKey);
      if (raw == null || raw.isEmpty) return <String>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>[];
      return decoded.whereType<String>().toList(growable: false);
    } catch (e) {
      debugPrint('LocalRepair.loadJournal: $e');
      return <String>[];
    }
  }

  static Future<void> _appendJournal(String line) async {
    final current = await loadJournal();
    final next = <String>[
      ...current,
      '${DateTime.now().toIso8601String()} · $line',
    ];
    if (next.length > kMaxLocalRepairLogEntries) {
      next.removeRange(0, next.length - kMaxLocalRepairLogEntries);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(kLocalRepairLogKey, jsonEncode(next));
      journal.value = List<String>.unmodifiable(next);
    } catch (e) {
      debugPrint('LocalRepair.appendJournal: $e');
    }
    await StatsService.logEvent('Réparation locale', line);
  }

  /// Copie datée de l'état brut courant, y compris d'éventuelles valeurs
  /// corrompues : la sauvegarde précède toujours la réparation.
  static Future<RepairBackup?> saveBackup() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final values = <String, Object?>{};
      for (final key in kRepairablePreferenceKeys) {
        if (!prefs.containsKey(key)) continue;
        final value = prefs.get(key);
        if (value is String || value is bool || value is int || value is double) {
          values[key] = value;
        }
      }
      final backup = RepairBackup(
        createdAt: DateTime.now(),
        values: Map<String, Object?>.from(values),
      );
      final backups = await loadBackups();
      final next = <RepairBackup>[...backups, backup];
      if (next.length > kMaxLocalRepairBackups) {
        next.removeRange(0, next.length - kMaxLocalRepairBackups);
      }
      await prefs.setString(
        kLocalRepairBackupKey,
        jsonEncode(next.map((item) => item.toJson()).toList()),
      );
      await _appendJournal(
        'Sauvegarde datée créée : ${backup.createdAt.toIso8601String()} '
        '(${backup.values.length} clé(s)).',
      );
      return backup;
    } catch (e) {
      debugPrint('LocalRepair.saveBackup: $e');
      return null;
    }
  }

  /// Détecte les valeurs corrompues. Appelée au démarrage et à la demande ;
  /// elle ne modifie aucune préférence.
  static Future<List<RepairIssue>> detect() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final backups = await loadBackups();
      final found = <RepairIssue>[];
      for (final key in kRepairablePreferenceKeys) {
        if (!prefs.containsKey(key)) continue;
        final value = prefs.get(key);
        if (isRepairableValueValid(key, value)) continue;
        var restoreIndex = -1;
        for (var i = backups.length - 1; i >= 0; i--) {
          final candidate = backups[i].values[key];
          if (candidate != null && isRepairableValueValid(key, candidate)) {
            restoreIndex = i;
            break;
          }
        }
        found.add(
          RepairIssue(
            key: key,
            label: _labelFor(key),
            reason: 'Valeur illisible ou invalide dans les préférences locales.',
            restoreAvailable: restoreIndex >= 0,
            backupIndex: restoreIndex,
          ),
        );
      }
      issues.value = List<RepairIssue>.unmodifiable(found);
      journal.value = List<String>.unmodifiable(await loadJournal());
      return issues.value;
    } catch (e) {
      debugPrint('LocalRepair.detect: $e');
      issues.value = <RepairIssue>[];
      return issues.value;
    }
  }

  /// Restaure une clé invalide depuis une sauvegarde datée validée.
  /// [confirmed] doit provenir d'une action explicite de l'utilisateur.
  /// Aucune clé valide n'est écrasée et l'historique de nettoyage n'est jamais
  /// supprimé : s'il n'existe aucune sauvegarde valide, la valeur est laissée
  /// intacte et le problème reste signalé.
  static Future<String> restore(
    RepairIssue issue, {
    required bool confirmed,
  }) async {
    if (!confirmed) return 'Restauration annulée : aucune donnée modifiée.';
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = prefs.get(issue.key);
      if (isRepairableValueValid(issue.key, current)) {
        return '${issue.label} est valide : aucune écriture effectuée.';
      }
      final backup = await saveBackup();
      if (backup == null) {
        return 'Sauvegarde impossible : aucune donnée n’a été modifiée.';
      }
      final backups = await loadBackups();
      final source = issue.backupIndex >= 0 &&
              issue.backupIndex < backups.length
          ? backups[issue.backupIndex]
          : backups.isEmpty
              ? null
              : backups.last;
      final candidate = source?.values[issue.key];
      if (source == null ||
          candidate == null ||
          !isRepairableValueValid(issue.key, candidate)) {
        await _appendJournal(
          '${issue.label} : aucune sauvegarde valide trouvée, valeur laissée '
          'intacte (aucune suppression).',
        );
        return 'Aucune sauvegarde valide pour ${issue.label}. '
            'La valeur corrompue est conservée : rien n’a été supprimé.';
      }
      final ok = switch (candidate) {
        final String value => await prefs.setString(issue.key, value),
        final bool value => await prefs.setBool(issue.key, value),
        final int value => await prefs.setInt(issue.key, value),
        final double value => await prefs.setDouble(issue.key, value),
        _ => false,
      };
      if (!ok) return 'Écriture impossible pour ${issue.label}.';
      // L'état en mémoire doit suivre la valeur restaurée, sinon l'interface
      // continuerait à afficher l'ancienne donnée corrompue.
      if (issue.key == kCustomLabelsKey) {
        await CustomLabels.load();
      } else if (issue.key == kSuggestionHistoryKey) {
        await suggestionHistory.load();
      } else if (issue.key == kCleanHistoryKey) {
        await cleanHistory.load();
      } else if (issue.key == kCleanProfilesKey) {
        cleanProfilesRevision.value++;
      }
      await _appendJournal(
        '${issue.label} restauré depuis la sauvegarde du '
        '${source.createdAt.toIso8601String()}.',
      );
      await detect();
      return '${issue.label} restauré depuis la sauvegarde datée du '
          '${source.createdAt.toIso8601String()}.';
    } catch (e) {
      debugPrint('LocalRepair.restore: $e');
      return 'Restauration impossible : $e';
    }
  }
}

/// Écran de réparation : détection, sauvegarde datée, confirmation explicite.
class LocalRepairScreen extends StatefulWidget {
  const LocalRepairScreen({super.key});

  @override
  State<LocalRepairScreen> createState() => _LocalRepairScreenState();
}

class _LocalRepairScreenState extends State<LocalRepairScreen> {
  bool _busy = false;
  String _message = '';
  List<RepairBackup> _backups = <RepairBackup>[];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    await LocalRepair.detect();
    final backups = await LocalRepair.loadBackups();
    if (!mounted) return;
    setState(() {
      _backups = backups;
      _busy = false;
    });
  }

  Future<void> _restore(RepairIssue issue) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmer la restauration'),
        content: Text(
          'Une sauvegarde de l’état actuel sera créée avant toute écriture.\n\n'
          '${issue.label} sera restauré depuis une copie locale datée '
          'et validée. Aucune donnée valide ne sera écrasée. '
          'L’historique de nettoyage n’est jamais supprimé ; sans '
          'sauvegarde valide, la valeur corrompue est conservée.\n\n'
          'Chaque action est journalisée.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          AccessibleButton(
            label: 'ANNULER',
            icon: Icons.close,
            filled: false,
            tooltip: 'Annuler sans modifier aucune donnée',
            onPressed: () => Navigator.pop(ctx, false),
          ),
          AccessibleButton(
            label: 'RESTAURER',
            icon: Icons.healing,
            tooltip: 'Restaurer depuis la sauvegarde locale datée',
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final report = await LocalRepair.restore(issue, confirmed: true);
    if (!mounted) return;
    setState(() => _message = report);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Réparation locale'),
        actions: [
          AccessibleIconButton(
            icon: Icons.refresh,
            label: 'Relancer la détection',
            tooltip: 'Relire les préférences sans rien modifier',
            onPressed: _busy ? null : _refresh,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Détection',
            icon: Icons.radar,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'La détection ne modifie rien. La restauration demande '
                  'toujours ta confirmation et crée une sauvegarde datée '
                  'avant toute écriture. Aucune donnée valide n’est écrasée '
                  'et l’historique de nettoyage n’est jamais supprimé.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<List<RepairIssue>>(
                  valueListenable: LocalRepair.issues,
                  builder: (context, issues, _) => issues.isEmpty
                      ? const Text(
                          'Aucune préférence corrompue détectée.',
                          style: TextStyle(fontSize: 13),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final issue in issues)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      '${issue.label} · ${issue.reason}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    const SizedBox(height: 8),
                                    AccessibleButton(
                                      label: 'RESTAURER',
                                      icon: Icons.healing,
                                      filled: false,
                                      tooltip: issue.restoreAvailable
                                          ? 'Restaurer depuis une sauvegarde valide'
                                          : 'Aucune sauvegarde valide : la valeur sera conservée',
                                      onPressed: _busy
                                          ? null
                                          : () => _restore(issue),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
          SectionCard(
            title: 'Sauvegardes locales datées',
            icon: Icons.backup,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AccessibleButton(
                  label: 'CRÉER UNE SAUVEGARDE',
                  icon: Icons.save,
                  filled: false,
                  tooltip: 'Copier l’état brut courant avant toute réparation',
                  onPressed: _busy
                      ? null
                      : () async {
                          final backup = await LocalRepair.saveBackup();
                          await _refresh();
                          if (!mounted) return;
                          setState(
                            () => _message = backup == null
                                ? 'Sauvegarde impossible.'
                                : 'Sauvegarde créée : '
                                    '${backup.createdAt.toIso8601String()}.',
                          );
                        },
                ),
                const SizedBox(height: 10),
                if (_backups.isEmpty)
                  const Text(
                    'Aucune sauvegarde locale pour le moment.',
                    style: TextStyle(fontSize: 12),
                  )
                else
                  for (final backup in _backups)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${backup.createdAt.toIso8601String()} · '
                        '${backup.values.length} clé(s)',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
              ],
            ),
          ),
          SectionCard(
            title: 'Journal des réparations',
            icon: Icons.history,
            child: ValueListenableBuilder<List<String>>(
              valueListenable: LocalRepair.journal,
              builder: (context, entries, _) => entries.isEmpty
                  ? const Text(
                      'Aucune réparation enregistrée.',
                      style: TextStyle(fontSize: 12),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final entry in entries)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(entry, style: const TextStyle(fontSize: 11)),
                          ),
                      ],
                    ),
            ),
          ),
          if (_message.isNotEmpty)
            Text(_message, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
