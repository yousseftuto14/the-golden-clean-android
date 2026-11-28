import 'package:flutter/material.dart';

import 'config.dart';
import 'models.dart';
import 'services.dart';
import 'state.dart';
import 'widgets.dart';

/// Dialogue de mise à jour explicite : deux choix, texte lisible, puis
/// confirmation d'installation séparée. Rien n'est installé sans accord.
Future<void> showUpdateDialog(BuildContext context, ReleaseInfo release) async {
  final choice = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface(ctx),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.backgroundDeep(ctx),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.system_update, color: AppColors.primary(ctx)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Mise à jour disponible',
              style: TextStyle(color: AppColors.ink(ctx), fontSize: 17, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Version ${release.version}  ·  ${formatBytes(release.size)}',
                style: TextStyle(
                  color: AppColors.primary(ctx),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Notes de la version :',
                style: TextStyle(color: AppColors.ink(ctx), fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                release.notes.isEmpty ? 'Nouvelle version disponible.' : release.notes,
                style: TextStyle(color: AppColors.ink(ctx), fontSize: 13),
              ),
              const SizedBox(height: 12),
              Text(
                'Choisis : GITHUB (page de téléchargement) ou TÉLÉCHARGER '
                '(le APK sera enregistré dans Téléchargements/The Golden Clean '
                'et visible dans ton gestionnaire de fichiers).',
                style: TextStyle(color: AppColors.muted(ctx), fontSize: 12),
              ),
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => Navigator.pop(ctx, 'github'),
          child: const Text('GITHUB'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary(ctx),
            foregroundColor: AppColors.onPrimary(ctx),
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => Navigator.pop(ctx, 'download'),
          child: const Text('TÉLÉCHARGER'),
        ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => Navigator.pop(ctx, 'later'),
          child: const Text('PLUS TARD'),
        ),
      ],
    ),
  );

  if (!context.mounted) return;
  if (choice == 'github') {
    await _openGithub(context, release);
    return;
  }
  if (choice != 'download') {
    updateStatusNotifier.value = 'Mise à jour reportée. Tu pourras la relancer dans À propos.';
    return;
  }
  await _runDownload(context, release);
}

Future<void> _openGithub(BuildContext context, ReleaseInfo release) async {
  final url = release.htmlUrl.isEmpty
      ? 'https://github.com/${AppConfig.githubRepo}/releases'
      : release.htmlUrl;
  updateStatusNotifier.value = 'Ouverture de GitHub…';
  final ok = await StatsService.openUrl(url);
  if (!context.mounted) return;
  updateStatusNotifier.value = ok
      ? 'GitHub ouvert dans le navigateur.'
      : 'Ouvre ce lien dans un navigateur : $url';
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        ok
            ? 'Page GitHub ouverte. Tu peux télécharger l’APK toi-même.'
            : 'Impossible d’ouvrir le navigateur. Lien : $url',
      ),
      duration: const Duration(seconds: 6),
    ),
  );
}

Future<void> _runDownload(BuildContext context, ReleaseInfo release) async {
  BuildContext? dialogCtx;
  StateSetter? setDialogState;
  var progress = 0.0;
  var detail = 'Connexion à GitHub…';

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      dialogCtx = ctx;
      return StatefulBuilder(
        builder: (ctx, setter) {
          setDialogState = setter;
          return AlertDialog(
            backgroundColor: AppColors.surface(ctx),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(
              'Téléchargement en cours',
              style: TextStyle(color: AppColors.ink(ctx), fontSize: 17, fontWeight: FontWeight.w700),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Version ${release.version} · ${release.assetName}',
                  style: TextStyle(color: AppColors.ink(ctx), fontSize: 13),
                ),
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  value: progress > 0 ? progress : null,
                  minHeight: 10,
                  backgroundColor: AppColors.backgroundDeep(ctx),
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.primary(ctx)),
                ),
                const SizedBox(height: 10),
                Text(
                  detail,
                  style: TextStyle(color: AppColors.ink(ctx), fontSize: 13),
                ),
              ],
            ),
          );
        },
      );
    },
  );

  updateStatusNotifier.value = 'Téléchargement de la version ${release.version}…';
  try {
    final path = await UpdateService.download(
      release,
      onProgress: (p) {
        progress = p;
        detail = 'Téléchargement : ${(p * 100).toStringAsFixed(0)} %';
        setDialogState?.call(() {});
      },
    );
    detail = 'Signature SHA-256 vérifiée. Préparation de l’installation…';
    setDialogState?.call(() {});
    updateStatusNotifier.value =
        'Version ${release.version} vérifiée (SHA-256 OK).';

    if (dialogCtx != null && dialogCtx!.mounted) {
      Navigator.of(dialogCtx!).pop();
    }
    if (!context.mounted) return;
    await _showInstallDialog(context, release, path);
  } catch (e) {
    if (dialogCtx != null && dialogCtx!.mounted) {
      Navigator.of(dialogCtx!).pop();
    }
    updateStatusNotifier.value = 'Mise à jour impossible : $e';
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface(ctx),
        title: const Text('Téléchargement refusé'),
        content: Text(
          '$e\n\nRien n’a été installé. Tu peux réessayer ou passer par GitHub.',
          style: TextStyle(color: AppColors.ink(ctx), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('FERMER'),
          ),
        ],
      ),
    );
  }
}

Future<void> _showInstallDialog(
  BuildContext context,
  ReleaseInfo release,
  String path,
) async {
  final choice = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface(ctx),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(
        'Installation prête',
        style: TextStyle(color: AppColors.ink(ctx), fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'La version ${release.version} est téléchargée et vérifiée (SHA-256 OK).',
            style: TextStyle(color: AppColors.ink(ctx), fontSize: 13),
          ),
          const SizedBox(height: 10),
          Text(
            'Android va afficher sa confirmation système : il faut l’accepter '
            'pour installer l’application. Aucune installation ne se fait sans toi.',
            style: TextStyle(color: AppColors.muted(ctx), fontSize: 12),
          ),
          const SizedBox(height: 10),
          Text(
            'Fichier : $path',
            style: TextStyle(color: AppColors.primary(ctx), fontSize: 11),
          ),
        ],
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => Navigator.pop(ctx, 'later'),
          child: const Text('PLUS TARD'),
        ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => Navigator.pop(ctx, 'github'),
          child: const Text('GITHUB'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary(ctx),
            foregroundColor: AppColors.onPrimary(ctx),
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => Navigator.pop(ctx, 'install'),
          child: const Text('INSTALLER'),
        ),
      ],
    ),
  );

  if (!context.mounted) return;
  if (choice == 'github') {
    await _openGithub(context, release);
    return;
  }
  if (choice != 'install') {
    updateStatusNotifier.value = 'APK vérifié. Installation reportée.';
    return;
  }

  updateStatusNotifier.value = 'Ouverture de l’installateur Android…';
  final ok = await StatsService.installApk(path);
  updateStatusNotifier.value = ok
      ? 'Installateur ouvert · confirme sur ton téléphone'
      : 'Ouvre manuellement le fichier : $path';
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface(ctx),
      title: const Text('Confirme sur ton téléphone'),
      content: Text(
        ok
            ? 'L’installateur Android s’ouvre. Accepte la confirmation système '
                'pour terminer la mise à jour vers la version ${release.version}.'
            : 'L’installateur ne s’est pas ouvert. Ouvre ce fichier toi-même : $path',
        style: TextStyle(color: AppColors.ink(ctx), fontSize: 13),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
