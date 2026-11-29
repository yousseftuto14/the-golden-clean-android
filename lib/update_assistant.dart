import 'package:flutter/material.dart';

import 'config.dart';
import 'gpg_card.dart';
import 'models.dart';
import 'offline_mode.dart';
import 'services.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Assistant de mise à jour stable : procédure lisible + deux dernières
/// releases réellement publiées. Aucune vérification OpenPGP automatique.
class UpdateAssistantScreen extends StatefulWidget {
  const UpdateAssistantScreen({super.key});

  @override
  State<UpdateAssistantScreen> createState() => _UpdateAssistantScreenState();
}

class _UpdateAssistantScreenState extends State<UpdateAssistantScreen> {
  List<ReleaseInfo> _releases = <ReleaseInfo>[];
  bool _loading = true;
  String _message = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool explicit = false}) async {
    final offline = OfflineModeSettings.enabled.value;
    if (offline && !explicit) {
      if (!mounted) return;
      setState(() {
        _releases = <ReleaseInfo>[];
        _loading = false;
        _message =
            'Mode hors ligne forcé : aucun appel réseau automatique. '
            'Utilise « VÉRIFIER EXPLICITEMENT » pour accepter un avertissement '
            'et lire l’API une seule fois.';
      });
      return;
    }
    if (offline && explicit) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Mode hors ligne forcé'),
          content: const Text(
            'Un seul appel HTTPS vers GitHub Releases va être effectué. '
            'Aucun téléchargement automatique, aucune donnée envoyée.',
            style: TextStyle(fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ANNULER'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('VÉRIFIER QUAND MÊME'),
            ),
          ],
        ),
      );
      if (accepted != true) return;
    }
    setState(() {
      _loading = true;
      _message = '';
    });
    final releases = await UpdateService.fetchRecentStableReleases(
      limit: 2,
      explicit: explicit,
    );
    if (!mounted) return;
    setState(() {
      _releases = releases;
      _loading = false;
      _message = releases.isEmpty
          ? 'Aucune release stable lue : hors réseau, API indisponible ou '
                'aucune publication. Aucune valeur n’est inventée.'
          : '';
    });
  }

  Future<void> _open(String url, String fallbackMessage) async {
    final opened = await StatsService.openUrl(url);
    if (!mounted || opened) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(fallbackMessage)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Assistant mise à jour'),
        actions: [
          AccessibleIconButton(
            icon: Icons.refresh,
            label: 'Relire les deux dernières releases stables',
            onPressed: _loading ? null : _load,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionCard(
            title: 'Procédure stable uniquement',
            icon: Icons.verified_user,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                _Step(1, 'Ouvre la page GitHub Releases en HTTPS.'),
                _Step(2, 'Vérifie le tag stable (ni bêta ni brouillon).'),
                _Step(3, 'Compare la taille publiée et le digest SHA-256.'),
                _Step(
                  4,
                  'Vérifie la signature GPG avec gpg et l’empreinte affichée.',
                ),
                _Step(
                  5,
                  'Installe ensuite seulement : Android demande confirmation.',
                ),
                SizedBox(height: 8),
                Text(
                  'L’application ne prétend pas vérifier OpenPGP automatiquement '
                  'et ne fait pas d’installation silencieuse.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          ValueListenableBuilder<bool>(
          valueListenable: OfflineModeSettings.enabled,
          builder: (context, offline, _) => SectionCard(
            title: 'Mode hors ligne forcé',
            icon: Icons.wifi_off,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  offline
                      ? 'Actif : la lecture automatique de l’API est bloquée.'
                      : 'Inactif : la lecture automatique est autorisée.',
                  style: const TextStyle(fontSize: 12),
                ),
                if (offline) ...[
                  const SizedBox(height: 10),
                  AccessibleButton(
                    label: 'VÉRIFIER EXPLICITEMENT',
                    icon: Icons.wifi_off,
                    filled: false,
                    tooltip: 'Afficher l’avertissement puis lire l’API une fois',
                    onPressed: _loading ? null : () => _load(explicit: true),
                  ),
                ],
              ],
            ),
          ),
        ),
        SectionCard(
            title: 'Deux dernières releases stables',
            icon: Icons.history,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_releases.isEmpty)
                  Text(
                    _message,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.muted(context),
                    ),
                  )
                else
                  for (final release in _releases)
                    _ReleaseCard(
                      release: release,
                      onPage: () => _open(
                        release.htmlUrl.isEmpty
                            ? 'https://github.com/${AppConfig.githubRepo}/releases'
                            : release.htmlUrl,
                        'Ouverture impossible : l’URL de la release est affichée.',
                      ),
                      onKey: () => _open(
                        AppConfig.gpgPublicKeyUrl,
                        'Ouverture impossible : l’URL de la clé est affichée.',
                      ),
                    ),
                const SizedBox(height: 12),
                AccessibleButton(
                  label: 'RÉESSAYER',
                  icon: Icons.refresh,
                  filled: false,
                  tooltip: 'Relire l’API GitHub Releases',
                  onPressed: _loading ? null : _load,
                ),
              ],
            ),
          ),
          const GpgSignatureCard(),
          const SectionCard(
            title: 'Limites honnêtes',
            icon: Icons.info_outline,
            child: Text(
              'Les notes, tags, tailles et empreintes affichés proviennent '
              'uniquement de l’API GitHub. La vérification automatique dans '
              'l’application reste taille + SHA-256. Une signature OpenPGP '
              'complète nécessite un outil externe (gpg). Aucune bêta n’est '
              'proposée et aucune donnée n’est envoyée ailleurs que vers '
              'GitHub Releases pour cette lecture.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.text);

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 24,
          child: Text(
            '$number.',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.primary(context),
            ),
          ),
        ),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
      ],
    ),
  );
}

class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({
    required this.release,
    required this.onPage,
    required this.onKey,
  });

  final ReleaseInfo release;
  final VoidCallback onPage;
  final VoidCallback onKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.backgroundDeep(context),
        borderRadius: BorderRadius.circular(
          AppColors.cornerRadius(context, 14),
        ),
        border: Border.all(color: AppColors.outline(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            release.version.isEmpty ? 'Tag non publié' : 'v${release.version}',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.primary(context),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Notes : ${release.notes.isEmpty ? 'Aucune note publiée' : release.notes}',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          Text(
            'Taille : ${release.size > 0 ? formatBytes(release.size) : 'Non publiée'}',
            style: const TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          SelectableText(
            'SHA-256 : ${release.sha256.isEmpty ? 'Non publié' : release.sha256}',
            style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AccessibleButton(
                label: 'PAGE RELEASE',
                icon: Icons.open_in_new,
                filled: false,
                tooltip:
                    'Ouvrir la page GitHub de la release ${release.version}',
                onPressed: onPage,
              ),
              AccessibleButton(
                label: 'CLÉ PUBLIQUE',
                icon: Icons.key,
                filled: false,
                tooltip:
                    'Ouvrir la clé publique GPG ${AppConfig.gpgPublicKeyUrl}',
                onPressed: onKey,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
