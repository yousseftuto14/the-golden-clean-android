import 'dart:io';

import 'package:flutter/material.dart';

import 'permission_history.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Consultation locale du journal des autorisations. Aucune donnée n'est
/// envoyée : l'export est un simple fichier texte écrit sur l'appareil.
class PermissionHistoryScreen extends StatelessWidget {
  const PermissionHistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Historique des permissions')),
      body: ValueListenableBuilder<List<PermissionEvent>>(
        valueListenable: PermissionHistory.events,
        builder: (context, events, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SectionCard(
              title: 'Journal local, zéro télémétrie',
              icon: Icons.privacy_tip,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Chaque demande, octroi ou refus est horodaté ici. Aucune '
                    'information n’est transmise à un serveur. Le journal '
                    'est borné à 200 événements et conservé sur cet appareil.',
                    style: TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  AccessibleButton(
                    label: 'EXPORTER EN TEXTE',
                    icon: Icons.file_download,
                    filled: false,
                    tooltip: 'Écrire le journal dans Téléchargements/The Golden Clean',
                    onPressed: () async {
                      HapticSettings.tap();
                      await _export();
                    },
                  ),
                ],
              ),
            ),
            SectionCard(
              title: 'Événements (${events.length})',
              icon: Icons.history,
              child: events.isEmpty
                ? const Text(
                    'Aucune autorisation demandée pour le moment.',
                    style: TextStyle(fontSize: 12),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final event in events.reversed) ...[
                        Text(event.line, style: const TextStyle(fontSize: 11)),
                        const SizedBox(height: 6),
                      ],
                    ],
                  ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<void> _export() async {
    final content = PermissionHistory.exportTxt();
    if (content.isEmpty) return;
    try {
      final base = await StatsService.getDownloadsDirectory();
      final dir = Directory('$base${Platform.pathSeparator}The Golden Clean');
      if (!await dir.exists()) await dir.create(recursive: true);
      final stamp = DateTime.now().toIso8601String().replaceAll(':', '-');
      final file = File(
        '${dir.path}${Platform.pathSeparator}permissions_$stamp.txt',
      );
      await file.writeAsString(content);
    } catch (e) {
      // Le journal reste consultable à l'écran même si l'écriture échoue.
      debugPrint('PermissionHistoryScreen._export: $e');
    }
  }
}
