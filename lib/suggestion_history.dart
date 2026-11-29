import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'contextual_suggestions.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Journal local des suggestions acceptées ou ignorées. Aucune donnée n'est
/// envoyée : ni réseau, ni plateforme tiers, ni télémétrie.
const String kSuggestionHistoryKey = 'suggestion_history_v1';
const int kSuggestionHistoryMaxEntries = 100;

enum SuggestionDecision { accepted, ignored }

@immutable
class SuggestionHistoryEntry {
  const SuggestionHistoryEntry({
    required this.at,
    required this.categoryId,
    required this.title,
    required this.reason,
    required this.decision,
    required this.bytes,
    required this.fileCount,
  });

  final DateTime at;
  final String categoryId;
  final String title;
  final SuggestionReason reason;
  final SuggestionDecision decision;
  final int bytes;
  final int fileCount;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'at': at.toIso8601String(),
        'categoryId': categoryId,
        'title': title,
        'reason': reason.name,
        'decision': decision.name,
        'bytes': bytes,
        'fileCount': fileCount,
      };

  static SuggestionHistoryEntry? tryFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final stamp = raw['at'];
    final at = stamp is String ? DateTime.tryParse(stamp) : null;
    final categoryId = raw['categoryId'];
    final title = raw['title'];
    if (at == null || categoryId is! String || title is! String) return null;
    if (categoryId.trim().isEmpty || title.trim().isEmpty) return null;
    final reasonName = raw['reason'];
    final decisionName = raw['decision'];
    final reason = SuggestionReason.values
        .where((value) => value.name == reasonName)
        .firstOrNull;
    final decision = SuggestionDecision.values
        .where((value) => value.name == decisionName)
        .firstOrNull;
    if (reason == null || decision == null) return null;
    final bytes = raw['bytes'];
    final files = raw['fileCount'];
    if (bytes is! num || bytes < 0 || files is! num || files < 0) return null;
    return SuggestionHistoryEntry(
      at: at,
      categoryId: categoryId,
      title: title,
      reason: reason,
      decision: decision,
      bytes: bytes.round(),
      fileCount: files.round(),
    );
  }

  String get decisionLabel =>
      decision == SuggestionDecision.accepted ? 'acceptée' : 'ignorée';

  String toLine() =>
      '${at.toIso8601String()} · $title · '
      '${reason.name} · $decisionLabel · $bytes octets · $fileCount fichiers';
}

/// Stockage borné et tolérant aux données corrompues : une entrée invalide est
/// ignorée, jamais réinventée. La rotation conserve les entrées les plus
/// récentes, par horodatage réel.
class SuggestionHistory extends ChangeNotifier {
  final List<SuggestionHistoryEntry> _entries = <SuggestionHistoryEntry>[];

  List<SuggestionHistoryEntry> get entries =>
      List<SuggestionHistoryEntry>.unmodifiable(_entries);

  static List<SuggestionHistoryEntry> parse(String raw) {
    final loaded = <SuggestionHistoryEntry>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return loaded;
      for (final item in decoded) {
        final entry = SuggestionHistoryEntry.tryFromJson(item);
        if (entry != null) loaded.add(entry);
      }
    } catch (e) {
      debugPrint('SuggestionHistory.parse: $e');
      return loaded;
    }
    loaded.sort((a, b) => a.at.compareTo(b.at));
    if (loaded.length > kSuggestionHistoryMaxEntries) {
      loaded.removeRange(0, loaded.length - kSuggestionHistoryMaxEntries);
    }
    return loaded;
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(kSuggestionHistoryKey);
      if (raw == null || raw.isEmpty) return;
      _entries
        ..clear()
        ..addAll(parse(raw));
      notifyListeners();
    } catch (e) {
      debugPrint('SuggestionHistory.load: $e');
    }
  }

  Future<void> record(
    ContextualSuggestion suggestion,
    SuggestionDecision decision, {
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    _entries.add(
      SuggestionHistoryEntry(
        at: at,
        categoryId: suggestion.categoryId,
        title: suggestion.title,
        reason: suggestion.reason,
        decision: decision,
        bytes: suggestion.bytes,
        fileCount: suggestion.fileCount,
      ),
    );
    if (_entries.length > kSuggestionHistoryMaxEntries) {
      _entries.removeRange(0, _entries.length - kSuggestionHistoryMaxEntries);
    }
    notifyListeners();
    await _persist();
  }

  /// Purge manuelle explicite : aucune suppression automatique ailleurs.
  Future<void> clear() async {
    _entries.clear();
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kSuggestionHistoryKey,
        jsonEncode(_entries.map((entry) => entry.toJson()).toList()),
      );
    } catch (e) {
      debugPrint('SuggestionHistory.persist: $e');
    }
  }

  String toJsonText() =>
      jsonEncode(_entries.map((entry) => entry.toJson()).toList());

  String toTxt() {
    if (_entries.isEmpty) return 'Aucune suggestion enregistrée.\n';
    return '${_entries.map((entry) => entry.toLine()).join('\n')}\n';
  }

  /// Échappement CSV : guillemets doublés et préfixage des formules pour
  /// éviter une interprétation comme formule dans un tableur.
  String toCsv() {
    final buffer = StringBuffer(
      'horodatage;categorie;libelle;raison;decision;octets;fichiers\n',
    );
    for (final entry in _entries) {
      final cells = <String>[
        entry.at.toIso8601String(),
        entry.categoryId,
        entry.title,
        entry.reason.name,
        entry.decisionLabel,
        '${entry.bytes}',
        '${entry.fileCount}',
      ];
      buffer.writeln(cells.map(_csvCell).join(';'));
    }
    return buffer.toString();
  }

  static String _csvCell(String raw) {
    var safe = raw.replaceAll('"', '""');
    if (safe.startsWith(RegExp(r'[=+\-@]'))) safe = "'$safe";
    return '"$safe"';
  }
}

final SuggestionHistory suggestionHistory = SuggestionHistory();

/// Écrit l'export dans le dossier Téléchargements public, avec un nom de
/// fichier construit localement (jamais à partir d'une entrée réseau).
Future<String?> exportSuggestionHistory(String format) async {
  final normalized = format.toLowerCase();
  if (!<String>['txt', 'json', 'csv'].contains(normalized)) return null;
  final content = switch (normalized) {
    'json' => suggestionHistory.toJsonText(),
    'csv' => suggestionHistory.toCsv(),
    _ => suggestionHistory.toTxt(),
  };
  try {
    final base = await StatsService.getDownloadsDirectory();
    final dir = Directory('$base${Platform.pathSeparator}The Golden Clean');
    if (!await dir.exists()) await dir.create(recursive: true);
    final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
    final file = File(
      '${dir.path}${Platform.pathSeparator}suggestions_$stamp.$normalized',
    );
    await file.writeAsString(content);
    return file.path;
  } catch (e) {
    debugPrint('exportSuggestionHistory: $e');
    return null;
  }
}

/// Consultation, export et purge manuelle du journal local.
class SuggestionHistoryScreen extends StatefulWidget {
  const SuggestionHistoryScreen({super.key});

  @override
  State<SuggestionHistoryScreen> createState() => _SuggestionHistoryScreenState();
}

class _SuggestionHistoryScreenState extends State<SuggestionHistoryScreen> {
  String _message = '';

  Future<void> _export(String format) async {
    final path = await exportSuggestionHistory(format);
    if (!mounted) return;
    setState(
      () => _message = path == null
          ? 'Export $format impossible.'
          : 'Export ${format.toUpperCase()} : $path',
    );
  }

  Future<void> _purge() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Purger le journal des suggestions'),
        content: const Text(
          'Toutes les suggestions acceptées ou ignorées enregistrées '
          'localement seront effacées de ce journal. '
          'Aucun fichier et aucun autre historique ne sont touchés. '
          'Cette action est irréversible.',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          AccessibleButton(
            label: 'ANNULER',
            icon: Icons.close,
            filled: false,
            tooltip: 'Conserver le journal des suggestions',
            onPressed: () => Navigator.pop(ctx, false),
          ),
          AccessibleButton(
            label: 'PURGER',
            icon: Icons.delete_forever,
            destructive: true,
            tooltip: 'Effacer définitivement le journal des suggestions',
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await suggestionHistory.clear();
    if (!mounted) return;
    setState(() => _message = 'Journal des suggestions purgé.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Historique des suggestions')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Journal local horodaté',
            icon: Icons.history_edu,
            child: Text(
              'Chaque suggestion acceptée ou ignorée est enregistrée ici avec '
              'son horodatage, sa catégorie réelle et la raison calculée. '
              'Aucune donnée n’est envoyée : zéro télémétrie.',
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            ),
          ),
          SectionCard(
            title: 'Exporter',
            icon: Icons.file_upload,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final format in <String>['txt', 'json', 'csv'])
                  AccessibleButton(
                    label: 'EXPORTER ${format.toUpperCase()}',
                    icon: Icons.download,
                    filled: false,
                    tooltip: 'Écrire le journal au format $format dans Téléchargements',
                    onPressed: () => _export(format),
                  ),
                AccessibleButton(
                  label: 'PURGER',
                  icon: Icons.delete_forever,
                  filled: false,
                  destructive: true,
                  tooltip: 'Effacer le journal après confirmation explicite',
                  onPressed: _purge,
                ),
              ],
            ),
          ),
          if (_message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(_message, style: const TextStyle(fontSize: 12)),
            ),
          ListenableBuilder(
            listenable: suggestionHistory,
            builder: (context, _) {
              final history = suggestionHistory;
              if (history.entries.isEmpty) {
                return const SectionCard(
                  title: 'Aucune entrée',
                  icon: Icons.inbox,
                  child: Text(
                    'Aucune suggestion n’a encore été acceptée ou ignorée.',
                    style: TextStyle(fontSize: 12),
                  ),
                );
              }
              return SectionCard(
                title: '${history.entries.length} entrée(s) récente(s)',
                icon: Icons.list_alt,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final entry in history.entries.reversed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Semantics(
                          label: entry.toLine(),
                          child: Text(
                            entry.toLine(),
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
