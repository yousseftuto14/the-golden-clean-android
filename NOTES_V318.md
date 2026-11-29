# Notes locales — v3.18.0 (versionCode 23)

Version stable uniquement. Aucune publication, aucun accès au profil ou site
GitHub n'a été effectué : ces actions restent explicitement hors périmètre.

## Identifiants techniques inchangés
- Package Dart : `youssef_tuto14` (pubspec, imports et tests).
- Canaux : `com.youssef.tuto14/stats`, `/settings`, `/lansync`, `/permissions`,
  `/hibernation`, `/tools-progress`, `/force-stop-progress`, `/tree-browser`,
  `/folder-compare`, `/voice`.
- Package Kotlin : `com.youssef.tuto14.android`, `applicationId`/`namespace`
  et canal de notification `youssef_tuto14_updates` inchangés.
- Identifiants des catégories Kotlin (`app_cache`, `thumbnails`, `app_caches`,
  `temp_files`, `old_apks`, `old_downloads`, `old_screenshots`) non modifiés.
  Les identifiants `tool.*` de la carte sont locaux et ne traversent aucun
  MethodChannel.
- Empreinte GPG : `DE5E0B8823480D26ED4573B877432C7527C78345`.

## Décisions d'architecture
- `lib/emergency_stop.dart` : registre d'annulations nommées, exécutées
  séquentiellement et attendues (timeout par callback), avec un seul rapport
  partagé en cas d'appuis simultanés. Les écrans invalident leurs résultats
  tardifs par un numéro de génération : aucune coroutine orpheline ne réécrit
  l'interface après annulation. Les annulations natives passent par les méthodes
  déjà présentes (`cancelFuzzyScan`, `cancelSizes`, `cancelRemovableScan`,
  `cancelForceStop`). Le nettoyage confirmé côté natif reste irréversible et
  le rapport le dit explicitement.
- `lib/offline_mode.dart` : la décision réseau est calculée avant tout appel
  HTTP dans `UpdateService`. Les vérifications automatiques (démarrage,
  assistant, comparateur) sont bloquées quand le réglage est actif ; seules les
  vérifications explicitement demandées et acceptées passent, avec avertissement.
  Le téléchargement d'un APK reste refusé en mode hors ligne.
- `lib/suggestion_history.dart` : stockage JSON borné dans une clé dédiée,
  exports générés localement, échappement CSV contre les formules, purge
  manuelle confirmée. Aucune donnée n'est envoyée.
- `lib/module_map.dart` : la carte lit des valeurs réelles (scan, préférences,
  historique, autorisations, SAF/OTG). L'indisponibilité est toujours expliquée.
- `lib/local_repair.dart` : validation de la valeur brute, sauvegarde datée
  préalable, restauration uniquement depuis une copie valide, journal local et
  `logEvent`. L'historique de nettoyage n'est jamais supprimé ; sans sauvegarde
  valide, la valeur corrompue est conservée et signalée.
- Deux correctifs de robustesse directement liés aux tests du bouton d'urgence :
  `SectionCard` fournit désormais un ancêtre `Material` transparent aux
  `ListTile`, et l'historique CPU du tableau de bord est une liste extensible.

## Limites honnêtes
- L'annulation d'urgence agit au prochain point d'arrêt des scans natifs : un
  fichier déjà supprimé par une confirmation précédente ne peut pas être restauré.
- Le scan de nettoyage (`scanCleanables`) reste synchrône côté plugin : les
  annulations de parcours s'appliquent aux analyses à annulation native déjà
  présentes ; la génération Dart garantit qu'un résultat tardif est ignoré.
- La réparation ne reconstruit pas une donnée absente : elle ne restaure que
  depuis une sauvegarde locale datée et validée.
- Le mode hors ligne ne coupe pas le réseau Android : il empêche les appels
  automatiques de l'application.

## Commandes vérifiées (Flutter 3.50.1 stable)
```
flutter pub get
flutter analyze        -> No issues found!
flutter test           -> All tests passed! (77 tests)
flutter build apk --release -> BUILD SUCCESSFUL
aapt2 dump badging build\app\outputs\flutter-apk\app-release.apk
  -> versionCode='23' versionName='3.18.0' application-label:'The Golden Clean'
```
