/// Configuration globale de The Golden Clean.
class AppConfig {
  static const String appName = 'The Golden Clean';
  static const String brand = 'The Golden Clean';
  static const String version = '3.16.0';

  /// Dépôt GitHub hébergeant les Releases de la version Android.
  static const String githubRepo = 'yousseftuto14/the-golden-clean-android';

  static const String channel = 'com.youssef.tuto14/stats';
  static const String apkAssetSuffix = '.apk';
  static const String exeAssetSuffix = '.exe';

  /// Empreinte publique de la clé OpenPGP qui signe les releases Android.
  /// Valeur fournie par le mainteneur : aucun calcul ni vérification
  /// automatique n'est effectuée avec cette constante.
  static const String gpgFingerprint =
      'DE5E0B8823480D26ED4573B877432C7527C78345';
  static const String gpgKeyUid =
      'The Golden Clean Release <releases@users.noreply.github.com>';
  static const String gpgPublicKeyUrl =
      'https://github.com/yousseftuto14/the-golden-clean/releases/download/'
      'v5.6.0/TheGoldenClean-public-key.asc';

  /// Les signatures détachées `.asc` sont publiées à chaque release. La
  /// vérification automatique dans l'application reste taille + SHA-256 :
  /// une vérification OpenPGP complète nécessite un outil externe (gpg).
  static const String gpgHonestNotice =
      'Vérification automatique dans l’application : taille + SHA-256. '
      'La signature OpenPGP (empreinte $gpgFingerprint) doit être '
      'vérifiée avec un outil externe tel que gpg ; l’application ne '
      'télécharge ni n’importe de clé automatiquement.';

  /// Lien vers la page de la release correspondant à une version donnée.
  /// Le tag est construit uniquement à partir de caractères de version sûrs.
  static String releaseUrl(String version) =>
      'https://github.com/$githubRepo/releases/tag/v$version';
}
