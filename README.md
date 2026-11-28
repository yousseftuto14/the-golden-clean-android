# Youssef Tuto14 — Android (Flutter)

Application native Android Flutter, signée **Youssef Tuto14 / YOU2SEF TU TO 14**.

Version **2.0.0+1** · package `com.youssef.tuto14.android`.

## Design
Bleu / ciel / clair : fond `#EAF3FF`, primaire `#2563EB`, ciel `#38BDF8`, cartes blanches, navigation basse à 5 onglets.

## Mises à jour
`lib/services.dart` interroge `https://api.github.com/repos/yousseftuto14/YoussefTuto14Android/releases/latest`.
Aucune installation sans accord ; le SHA-256 de l'APK est vérifié avant installation.

## Compiler
```
flutter analyze
flutter build apk --release
```
Ou `build-apk.bat`.

Sans root, l'app ne peut pas fermer les autres applications ni vider leurs caches.
