# The Golden Clean — Android natif (Flutter) v3.16.0

Application Android native Flutter, **The Golden Clean** — développée par Youssef.

## v3.16.0 (versionCode 21)
- Accueil : CPU/RAM en direct (jauges et courbe à hauteur fixe), icône batterie
  redessinée en `CustomPainter`, version affichée discrètement, thèmes/RTL conservés.
- Processus : `ActivityManager` + `UsageStatsManager` (si l'utilisateur l'active),
  libellés `PackageManager`, recherche nom/package/PID, état vide explicite.
- Nettoyage : catégories réelles, « ANALYSE COMPLÈTE », favoris épinglés persistés,
  récapitulatif exact avant suppression.
- Stockage : RAM et espace en direct, gros fichiers réels en lecture seule.
- Outils : LAN déplacé dans « Avancé », détection OTG via `UsbManager`, nettoyage
  et transfert SAF avec confirmation.
- Hibernation : « TOUT SÉLECTIONNER » / « HIBERNER LA SÉLECTION », exclusions
  strictes et garde-fou natif, sans root.
- Ajouts : historique local des permissions, mode dyslexie, comparateur de versions,
  sons système discrets désactivables.

## Design or / clair premium
- Fond ivoire `#FAF6EA`, or profond `#9A6B00`, doré `#C9A227`, cartes blanches.
- Icône dorée nouvelle génération et splash screen natif Android + Flutter.
- Navigation basse à 7 onglets : Accueil, Processus, Nettoyage, Stockage, Journal, Outils, À propos.
- Jauges, courbes et cartes dessinées en Dart (aucun widget tiers).
- Thème sombre doré (fond `#17120A`, surface `#241B0D`, or clair `#E3BA55`,
  texte ivoire `#F6E7B4`) activable dans À propos et persisté localement ;
  le thème clair reste le défaut.
- Cibles tactiles ≥ 48 dp, tooltips et Semantics, retour haptique désactivable.

## Nettoyage réel (sans root)
Le plugin Kotlin `DeviceStatsPlugin` analyse et nettoie 7 catégories :
1. Cache interne de l'application The Golden Clean.
2. Miniatures d'images et vidéos.
3. Caches publics des applications (`Android/data/*/cache`).
4. Fichiers résiduels `.tmp`, `.part`, `crdownload`, vignettes obsolètes.
5. Anciens APK dans `Téléchargements` (optionnel, décochable).
6. Anciens téléchargements (> 180 jours).
7. Anciennes captures d'écran (> 180 jours).

Chaque catégorie affiche le nombre de fichiers, la taille et des exemples.
Aucune case n'est cochée automatiquement : un résumé exact est affiché avant suppression.
Chaque nettoyage est **écrit dans le Journal** avec horodatage.
L'espace réellement libéré (`freedBytes`) est aussi conservé dans un historique
local borné (30 entrées) et affiché sous forme de barres dans l'onglet Nettoyage :
aucun chiffre n'est estimé, et « Aucun nettoyage pour le moment » s'affiche tant
qu'il n'y a pas de résultat réel.
L'autorisation « Tous les fichiers » est demandée via l'écran Android officiel.

Limite honnête : sans root, Android interdit la suppression des caches système
(`/data`, `/cache`) et des dossiers privés des autres applications. L'onglet
À propos résume explicitement ce que l'application ne fait pas : pas de root,
pas de fermeture des processus d'autres apps, pas d'installation silencieuse
d'APK, pas de télémétrie. La quarantaine déplace les fichiers choisis dans le
stockage interne de l'app (`filesDir/quarantine`) et permet de les restaurer.
Android n'ayant **pas de corbeille globale**, l'écran « Corbeille » liste les
éléments réels de cette quarantaine applicative : restauration et vidage après
confirmation explicite. Les fichiers SAF supprimés définitivement dépendent du
fournisseur (Google Files, fabricant…) : l'application ne promet pas leur retour.

## Outils avancés
- Doublons détectés par taille puis SHA-256, calcul **hors thread UI** avec
  progression réelle (nombre de fichiers examinés), annulation et verrou anti-doublon.
- Gros fichiers anciens (> 25 Mo, < 180 jours).
- Suppression définitive après résumé, ou mise en quarantaine réversible.
- Whitelist persistante et restauration depuis la quarantaine.
- Export du journal en TXT, JSON et CSV dans `Téléchargements/The Golden Clean`.
- Historique des versions réellement présentes : APK lus dans
  `Téléchargements/The Golden Clean`, traces locales SharedPreferences et version
  signalée par le système. Écran dédié avec date, taille, SHA-256 mesuré, chemin,
  état honnête, actions « ouvrir » (confirmation Android) et « voir la release ».
- Arborescence SAF en navigation différée : tailles réelles à la demande,
  progression/annulation, whitelist, quarantaine par déplacement réversible —
  jamais de suppression directe depuis l'arborescence.
- Carte thermique des dossiers les plus lourds dessinée en Dart (`CustomPainter`),
  alimentée par des tailles réelles calculées dans le plugin hors UI ; aucune
  suppression depuis la carte.
- Historique des réglages horodaté (clé, ancienne valeur, nouvelle valeur, source),
  consultable et exportable en TXT/JSON/CSV dans `Téléchargements/The Golden Clean`.
- Distribution horaire réelle des nettoyages (24 plages) dans l'onglet Nettoyage.

## Signature GPG (information, pas de vérification automatique)
- Empreinte publique : `DE5E0B8823480D26ED4573B877432C7527C78345` (ed25519,
  `The Golden Clean Release <releases@users.noreply.github.com>`).
- Clé publique : `https://github.com/yousseftuto14/the-golden-clean/releases/download/v5.6.0/TheGoldenClean-public-key.asc`.
- Affichée dans À propos et dans l'historique des versions, avec copie de
  l'empreinte et ouverture de la clé.
- La vérification automatique reste **taille + SHA-256** ; une vérification
  OpenPGP complète nécessite un outil externe (`gpg`). Aucune dépendance lourde
  ni téléchargement de clé n'est ajouté.

## Thème photo local
- Réglage persistant `photo_background` : image choisie via SAF, copiée dans le
  stockage interne de l'application, jamais envoyée en ligne.
- Fond affiché avec `Image.file` dans un `Stack` + voile ; contraste du texte
  calculé depuis la luminance moyenne d'une vignette 64×64 (helper Dart).
- Les quatre thèmes, le contraste élevé, le RTL arabe et les cibles 48 dp sont
  préservés ; hauteurs fixes, aucun décalage de cadrage.

## Mises à jour stables et sûres
- Vérification de `https://api.github.com/repos/yousseftuto14/the-golden-clean-android/releases/latest` au lancement.
- Notification Android à deux actions : **GITHUB** ou **TÉLÉCHARGER**.
- Téléchargement dans `Téléchargements/The Golden Clean`, visible dans le gestionnaire de fichiers.
- Vérification **taille + SHA-256**, écriture atomique, verrou anti-doublon.
- Dialogue lisible avec pourcentage, puis confirmation Android obligatoire.

## Plugin natif
- RAM, CPU (`/proc/stat`), réseau (TrafficStats), stockage (StatFs), batterie.
- Processus visibles (`ActivityManager.getProcessMemoryInfo`).
- Analyse/nettoyage avec whitelist stricte, journal persistant, notification.

## Compiler
```
flutter analyze
flutter build apk --release
```
