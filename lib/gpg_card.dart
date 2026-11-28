import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'config.dart';
import 'i18n.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Carte réutilisable (À propos et historique des versions) affichant
/// l'empreinte publique réelle fournie par le mainteneur. Aucune vérification
/// OpenPGP n'est effectuée dans l'application : elle reste manuelle externe.
class GpgSignatureCard extends StatelessWidget {
  const GpgSignatureCard({super.key});

  Future<void> _copyFingerprint(BuildContext context) async {
    await Clipboard.setData(
      const ClipboardData(text: AppConfig.gpgFingerprint),
    );
    if (!context.mounted) return;
    HapticSettings.light();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Empreinte GPG copiée.')),
    );
  }

  Future<void> _openKey(BuildContext context) async {
    final opened = await StatsService.openUrl(AppConfig.gpgPublicKeyUrl);
    if (!context.mounted) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Ouverture impossible ici. L’URL de la clé est affichée et '
            'sélectionnable ci-dessous.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: tr('Signature GPG des releases'),
      icon: Icons.key,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Clé publique de signature des releases Android '
            '(ed25519). Empreinte fournie par le mainteneur :',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          const SelectableText(
            AppConfig.gpgFingerprint,
            style: TextStyle(
              fontSize: 13,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          SelectableText(
            AppConfig.gpgKeyUid,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.muted(context),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AccessibleButton(
                label: tr('COPIER L’EMPREINTE'),
                icon: Icons.copy,
                filled: false,
                tooltip: 'Copier ${AppConfig.gpgFingerprint} dans le presse-papiers',
                onPressed: () => _copyFingerprint(context),
              ),
              AccessibleButton(
                label: tr('VOIR LA CLÉ'),
                icon: Icons.open_in_new,
                filled: false,
                tooltip: 'Ouvrir la clé publique ${AppConfig.gpgPublicKeyUrl}',
                onPressed: () => _openKey(context),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SelectableText(
            AppConfig.gpgPublicKeyUrl,
            style: TextStyle(
              fontSize: 11,
              color: AppColors.muted(context),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            AppConfig.gpgHonestNotice,
            style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
          ),
        ],
      ),
    );
  }
}
