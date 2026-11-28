# Youssef Tuto14 — Android natif (Flutter) v3.0.0

Application Android native Flutter, signée **Youssef Tuto14 / YOU2SEF TU TO 14**.

## Design bleu / ciel / clair
- Fond `#EAF3FF`, primaire `#2563EB`, ciel `#38BDF8`, cartes blanches.
- Navigation basse à 6 onglets : Accueil, Processus, Nettoyage, Stockage, Journal, À propos.
- Jauges, courbes et cartes dessinées en Dart (aucun widget tiers).

## Nettoyage réel (sans root)
Le plugin Kotlin `DeviceStatsPlugin` analyse et nettoie 5 catégories :
1. Cache interne de Youssef Tuto14.
2. Miniatures d'images et vidéos.
3. Caches publics des applications (`Android/data/*/cache`).
4. Fichiers résiduels `.tmp`, `.part`, `crdownload`, vignettes obsolètes.
5. Anciens APK dans `Téléchargements` (optionnel, décochable).

Chaque catégorie affiche le nombre de fichiers, la taille et des exemples.
Chaque nettoyage est **écrit dans le Journal** avec horodatage.
L'autorisation « Tous les fichiers » est demandée via l'écran Android officiel.

Limite honnête : sans root, Android interdit la suppression des caches système
(`/data`, `/cache`) et des dossiers privés des autres applications.

## Mises à jour entièrement automatiques
- Vérification de `https://api.github.com/repos/yousseftuto14/YoussefTuto14Android/releases/latest` au lancement.
- Téléchargement automatique puis vérification **SHA-256**.
- Notification Android puis ouverture automatique de l'installateur.
- Android impose toujours une confirmation sur l'écran système : c'est une
  protection du système d'exploitation, impossible à contourner sans root.

## Plugin natif
- RAM, CPU (`/proc/stat`), réseau (TrafficStats), stockage (StatFs), batterie.
- Processus visibles (`ActivityManager.getProcessMemoryInfo`).
- Analyse/nettoyage avec whitelist stricte, journal persistant, notification.

## Compiler
```
flutter analyze
flutter build apk --release
```
Ou double-cliquer sur `build-apk.bat` (copie l'APK sur le Bureau).

Version : 3.0.0+2 · package `com.youssef.tuto14.android` · minSdk 24 · targetSdk 36.
