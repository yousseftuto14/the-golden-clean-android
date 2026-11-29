# The Golden Clean — Android natif (Flutter) v3.18.0

Application Android native Flutter, signée **The Golden Clean / THE GOLDEN CLEAN**.
Développée par **Youssef Tuto14**.

## Design bleu / ciel / clair
- Fond `#EAF3FF`, primaire `#2563EB`, ciel `#38BDF8`, cartes blanches.
- Navigation basse à 7 onglets : Accueil, Processus, Nettoyage, Stockage, Journal, Outils, À propos.
- Jauges, courbes et cartes dessinées en Dart (aucun widget tiers).
- Cibles tactiles ≥ 48 dp, tooltips et Semantics, retour haptique désactivable.

## Nettoyage réel (sans root)
Le plugin Kotlin `DeviceStatsPlugin` analyse et nettoie 7 catégories :
1. Cache interne de The Golden Clean.
2. Miniatures d'images et vidéos.
3. Caches publics des applications (`Android/data/*/cache`).
4. Fichiers résiduels `.tmp`, `.part`, `crdownload`, vignettes obsolètes.
5. Anciens APK dans `Téléchargements` (optionnel, décochable).
6. Anciens téléchargements (> 180 jours).
7. Anciennes captures d'écran (> 180 jours).

Chaque catégorie affiche le nombre de fichiers, la taille et des exemples.
Aucune case n'est cochée automatiquement : un résumé exact est affiché avant suppression.
Chaque nettoyage est **écrit dans le Journal** avec horodatage.
L'autorisation « Tous les fichiers » est demandée via l'écran Android officiel.

Limite honnête : sans root, Android interdit la suppression des caches système
(`/data`, `/cache`) et des dossiers privés des autres applications.

## Outils avancés
- Doublons détectés par taille puis SHA-256.
- Gros fichiers anciens (> 25 Mo, < 180 jours).
- Suppression définitive après résumé, ou mise en quarantaine réversible.
- Whitelist persistante et restauration depuis la quarantaine.
- Export du journal en TXT, JSON et CSV dans `Téléchargements/TheGoldenClean`.
- Historique des versions installées affiché dans À propos.

## Mises à jour stables et sûres
- Vérification de `https://api.github.com/repos/yousseftuto14/the-golden-clean-android/releases/latest` au lancement.
- Release stable actuelle : [TheGoldenClean-Android-3.18.0.apk](https://github.com/yousseftuto14/the-golden-clean-android/releases/download/v3.18.0/TheGoldenClean-Android-3.18.0.apk) — 56,1 Mo, signée GPG.
- Notification Android à deux actions : **GITHUB** ou **TÉLÉCHARGER**.
- Téléchargement dans `Téléchargements/TheGoldenClean`, visible dans le gestionnaire de fichiers.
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
