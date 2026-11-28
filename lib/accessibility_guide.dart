import 'package:flutter/material.dart';

import 'hibernation.dart';
import 'i18n.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Aide honnête sur le service d'accessibilité et le badge « restreinte ».
///
/// Vérité technique : Android interdit à une application d'activer elle-même
/// son service d'accessibilité, et interdit de retirer le badge « application
/// restreinte » d'un APK installé hors du Play Store. Aucun contournement
/// n'est prétendu ni tenté ici : l'utilisateur active le service lui-même.
class AccessibilityGuideScreen extends StatefulWidget {
  const AccessibilityGuideScreen({super.key});

  @override
  State<AccessibilityGuideScreen> createState() => _AccessibilityGuideScreenState();
}

class _AccessibilityGuideScreenState extends State<AccessibilityGuideScreen> {
  bool _granted = false;
  bool _adbMode = false;
  bool _checking = true;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final granted = await HibernationService.isAccessibilityGranted();
    final config = await HibernationService.getAutoConfig();
    if (!mounted) return;
    setState(() {
      _granted = granted;
      _adbMode = config.adbMode;
      _checking = false;
      _message = granted
          ? tr('Service d’accessibilité activé (état lu dans Android).')
          : tr('Service non activé (état lu dans Android).');
    });
  }

  Future<void> _openSettings({required bool service}) async {
    HapticSettings.tap();
    final ok = service
        ? await HibernationService.openAccessibilityServiceSettings()
        : await HibernationService.openAccessibilitySettings();
    if (!mounted) return;
    setState(() {
      _message = ok
          ? service
              ? 'Tentative d’ouverture de la fiche du service. Si Android '
                  'n’affiche pas notre service, cherche « The Golden Clean » '
                  'dans la liste des services installés.'
              : 'Réglages d’accessibilité ouverts. Active le service toi-même.'
          : 'Android n’a pas ouvert cet écran. Ouvre Réglages > Accessibilité.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Guide d’accessibilité'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: tr('Guide d’accessibilité'),
            icon: Icons.accessibility_new,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr(
                    'Android interdit à une application d’activer elle-même '
                    'son service d’accessibilité et de retirer le badge '
                    '« application restreinte ». Cette aide ne contourne rien '
                    ': tu actives le service toi-même dans les réglages.',
                  ),
                  style: const TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 14),
                Semantics(
                  label: _granted
                      ? tr('Service activé')
                      : tr('Service non activé'),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
                    decoration: BoxDecoration(
                      color: AppColors.backgroundDeep(context),
                      borderRadius: BorderRadius.circular(
                        AppColors.cornerRadius(context, 12),
                      ),
                      border: Border.all(color: AppColors.outline(context)),
                    ),
                    child: Text(
                      _checking
                          ? tr('Vérification en cours…')
                          : (_granted
                              ? tr('ACTIVÉ · service GoldenCleanAccessibilityService')
                              : tr('NON ACTIVÉ · service GoldenCleanAccessibilityService')),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _granted ? AppColors.mint(context) : AppColors.ink(context),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Étapes exactes :',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                _Step(tr('1. Ouvre Réglages > Accessibilité > Services installés.')),
                _Step(tr('2. Cherche « The Golden Clean » (service '
                    'GoldenCleanAccessibilityService).')),
                _Step(tr('3. Active l’interrupteur, puis accepte le dialogue '
                    'système Android.')),
                _Step(tr('4. Reviens ici : le badge doit passer à « activé ». '
                    'Sinon, l’activation n’a pas été accordée.')),
                _Step(tr('5. Pour un APK hors Play Store, Android peut afficher '
                    '« application restreinte ». Ce badge est imposé par Android '
                    'et ne peut pas être retiré par l’application.')),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AccessibleButton(
                      label: tr('OUVRIR LES RÉGLAGES'),
                      icon: Icons.settings_accessibility,
                      tooltip: 'Ouvrir Réglages > Accessibilité sur Android',
                      onPressed: () => _openSettings(service: false),
                    ),
                    AccessibleButton(
                      label: tr('OUVRIR LA FICHE DU SERVICE'),
                      icon: Icons.open_in_new,
                      filled: false,
                      tooltip: 'Tenter d’ouvrir directement la fiche du service',
                      onPressed: () => _openSettings(service: true),
                    ),
                    AccessibleButton(
                      label: tr('REVÉRIFIER'),
                      icon: Icons.refresh,
                      filled: false,
                      tooltip: 'Relire l’état réel du service dans Android',
                      onPressed: _refresh,
                    ),
                  ],
                ),
                if (_message.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(_message, style: const TextStyle(fontSize: 12)),
                ],
                if (_adbMode)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      tr('Mode ADB/Shizuku détecté comme réellement disponible. '
                          'Aucune commande n’est lancée automatiquement par '
                          'l’application ; seule une action manuelle explicite '
                          'depuis cet environnement peut modifier ce réglage '
                          'système.'),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  final String text;

  const _Step(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        label: text,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.check_circle_outline, size: 18, color: AppColors.primary(context)),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
          ],
        ),
      ),
    );
  }
}
