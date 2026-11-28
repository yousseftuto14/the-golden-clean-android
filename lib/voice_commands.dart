import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Nouveau canal dédié : aucun canal existant n'est modifié. Le plugin Kotlin
/// ouvre uniquement `RecognizerIntent.ACTION_RECOGNIZE_SPEECH` et renvoie le
/// texte reconnu, jamais d'audio et jamais de télémétrie.
const String kVoiceChannel = 'com.youssef.tuto14/voice';

enum VoiceCommand { analyze, cleanCache, openTools, stop, unknown }

@immutable
class VoiceCommandResult {
  const VoiceCommandResult({
    required this.command,
    required this.spokenText,
    required this.message,
  });

  final VoiceCommand command;
  final String spokenText;
  final String message;

  bool get needsConfirmation =>
      command != VoiceCommand.unknown && command != VoiceCommand.stop;
}

const Map<String, String> _frenchAccents = <String, String>{
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'î': 'i',
  'ï': 'i',
  'ô': 'o',
  'ù': 'u',
  'û': 'u',
  'ç': 'c',
};

/// Normalise sans tenir compte des accents, de la casse ni de la ponctuation.
String normalizeVoiceText(String raw) {
  final buffer = StringBuffer();
  for (final rune in raw.toLowerCase().trim().runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_frenchAccents[char] ?? char);
  }
  return buffer
      .toString()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// Parseur FR de commandes simples. Fonction pure : elle ne déclenche aucune
/// action et n'accède ni au réseau ni au stockage.
VoiceCommand parseVoiceCommand(String raw) {
  final text = normalizeVoiceText(raw);
  if (text.isEmpty) return VoiceCommand.unknown;
  if (text.contains('stop') ||
      text.contains('arret') ||
      text.contains('annule')) {
    return VoiceCommand.stop;
  }
  if ((text.contains('nettoie') ||
          text.contains('nettoyer') ||
          text.contains('vider')) &&
      text.contains('cache')) {
    return VoiceCommand.cleanCache;
  }
  if (text.contains('analyse') ||
      text.contains('analyser') ||
      text.contains('scan')) {
    return VoiceCommand.analyze;
  }
  if (text.contains('outil')) return VoiceCommand.openTools;
  return VoiceCommand.unknown;
}

/// Message affiché avant confirmation. Il décrit ce qui va réellement se passer.
String voiceCommandMessage(VoiceCommand command, String spokenText) {
  switch (command) {
    case VoiceCommand.analyze:
      return 'Commande « $spokenText » : ouvrir Nettoyage et relancer l’analyse. '
          'Aucune case ne sera cochée et aucun fichier ne sera supprimé.';
    case VoiceCommand.cleanCache:
      return 'Commande « $spokenText » : ouvrir Nettoyage pour choisir '
          'manuellement les caches. La confirmation de suppression restera '
          'obligatoire.';
    case VoiceCommand.openTools:
      return 'Commande « $spokenText » : ouvrir l’onglet Outils. Aucune '
          'analyse ni suppression ne sera lancée.';
    case VoiceCommand.stop:
      return 'Commande « $spokenText » : aucune opération automatique n’est '
          'interrompue. Aucune action lancée.';
    case VoiceCommand.unknown:
      return spokenText.trim().isEmpty
          ? 'Aucune parole reconnue. Aucune action effectuée.'
          : 'Commande non reconnue : « $spokenText ». Essaie : analyser, '
                'nettoyer le cache, ouvrir les outils, arrêter.';
  }
}

VoiceCommandResult interpretVoiceText(String spokenText) {
  final command = parseVoiceCommand(spokenText);
  return VoiceCommandResult(
    command: command,
    spokenText: spokenText.trim(),
    message: voiceCommandMessage(command, spokenText.trim()),
  );
}

/// Erreur lisible quand le service vocal Android est absent ou indisponible.
class VoiceServiceException implements Exception {
  const VoiceServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class VoiceService {
  VoiceService._();

  static const MethodChannel _channel = MethodChannel(kVoiceChannel);

  /// Écoute unique (push-to-talk) : le dialogue système gère le microphone.
  /// Renvoie uniquement le texte reconnu.
  static Future<String> listen() async {
    final map = await _channel.invokeMapMethod<dynamic, dynamic>('listen');
    if (map == null) {
      throw const VoiceServiceException(
        'Service vocal absent : aucune commande reçue.',
      );
    }
    final error = map['error'];
    if (error is String && error.isNotEmpty) {
      throw VoiceServiceException(error);
    }
    final text = map['text'];
    if (text is String && text.trim().isNotEmpty) return text.trim();
    throw const VoiceServiceException(
      'Aucune parole reconnue : aucune action effectuée.',
    );
  }
}

/// Écran des commandes vocales : le bouton « ÉCOUTER » ouvre UNE reconnaissance
/// vocale Android. Chaque commande est confirmée avant la moindre action.
class VoiceCommandScreen extends StatefulWidget {
  const VoiceCommandScreen({super.key});

  @override
  State<VoiceCommandScreen> createState() => _VoiceCommandScreenState();
}

class _VoiceCommandScreenState extends State<VoiceCommandScreen> {
  String _status = 'Appuie sur « ÉCOUTER » pour dicter une commande.';
  bool _listening = false;

  Future<void> _listen() async {
    if (_listening) return;
    HapticSettings.tap();
    setState(() {
      _listening = true;
      _status = 'Ouverture de la saisie vocale Android…';
    });
    try {
      final text = await VoiceService.listen();
      if (!mounted) return;
      final result = interpretVoiceText(text);
      if (!result.needsConfirmation || !context.mounted) {
        setState(() => _status = result.message);
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirmer la commande'),
          content: Text(result.message, style: const TextStyle(fontSize: 13)),
          actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          actions: [
            AccessibleButton(
              label: 'ANNULER',
              icon: Icons.close,
              filled: false,
              onPressed: () => Navigator.pop(ctx, false),
            ),
            AccessibleButton(
              label: 'EXÉCUTER',
              icon: Icons.check,
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      );
      if (confirmed == true) _execute(result);
    } on VoiceServiceException catch (e) {
      if (!mounted) return;
      setState(() => _status = e.message);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(
        () => _status =
            e.message ?? 'Service vocal indisponible sur cet appareil.',
      );
    } on MissingPluginException catch (_) {
      if (!mounted) return;
      setState(
        () => _status =
            'Service vocal indisponible : le plugin Android '
            'n’est pas installé. Aucune action effectuée.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _status = 'Écoute impossible : $e. Aucune action effectuée.',
      );
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  void _execute(VoiceCommandResult result) {
    switch (result.command) {
      case VoiceCommand.analyze:
        voiceNotice.value = result.message;
        cleanScanRequest.value++;
        requestedTabIndex.value = kCleaningTab;
        break;
      case VoiceCommand.cleanCache:
        voiceNotice.value = result.message;
        requestedTabIndex.value = kCleaningTab;
        break;
      case VoiceCommand.openTools:
        requestedTabIndex.value = kToolsTab;
        break;
      case VoiceCommand.stop:
      case VoiceCommand.unknown:
        break;
    }
    if (result.command != VoiceCommand.stop) {
      if (mounted) Navigator.of(context).pop();
    } else if (mounted) {
      setState(() => _status = result.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Commandes vocales')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Écoute ponctuelle',
            icon: Icons.mic_none,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Un seul appui = une seule écoute via l’écran Android. '
                  'Aucune écoute continue, aucune permission micro supplémentaire '
                  'demandée par l’application, aucun audio envoyé à nos serveurs.',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                AccessibleButton(
                  label: 'ÉCOUTER',
                  icon: Icons.mic,
                  tooltip: 'Ouvrir la saisie vocale Android pour une commande',
                  onPressed: _listening ? null : _listen,
                  busy: _listening,
                ),
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _status,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.ink(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SectionCard(
            title: 'Commandes reconnues',
            icon: Icons.record_voice_over,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '« analyser » · « nettoyer le cache »',
                  style: TextStyle(fontSize: 13),
                ),
                Text(
                  '« ouvrir les outils » · « arrêter »',
                  style: TextStyle(fontSize: 13),
                ),
                SizedBox(height: 8),
                Text(
                  'Une confirmation explicite est demandée avant toute action.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          const SectionCard(
            title: 'Limite honnête',
            icon: Icons.info_outline,
            child: Text(
              'La reconnaissance vocale est fournie par Android. Si aucun '
              'service vocal n’est installé ou accessible, l’application '
              'l’indique et ne lance rien. Le texte reconnu est traité '
              'localement ; seul le service système peut traiter l’audio '
              'selon ses propres règles.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
