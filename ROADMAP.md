# Feuille de route — The Golden Clean Android (nettoyeur propre & fiable)

> Objectif : faire évoluer la v3.0.0 vers un nettoyeur complet, honnête, rapide,
> sécurisé et irréprochable sur l'ergonomie, les icônes, les touches et
> l'accessibilité. Travail **par briques**, jamais de modification massive aveugle.

## Règles non négociables (épinglées à chaque étape)

1. **Honnêteté** : aucun octet ni gain de RAM inventé. Chaque nombre vient d'une mesure réelle.
2. **Limites Android** : sans root, ni `/data`, ni `/cache` système, ni dossiers privés des autres apps.
3. **Installation** : confirmation système Android obligatoire, jamais contournée.
4. **Mises à jour** : vérification → téléchargement → SHA-256 → notification → installateur. Rejet si hash invalide.
5. **Accessibilité** : cible tactile ≥ 48×48 dp, tooltip + `Semantics`, focus visible, retour Android géré, haptique discret et désactivable.
6. **Sécurité** : whitelist, aucune case sensible cochée par défaut, résumé exact avant suppression, journal horodaté.

> Note : le message de spécification fourni a été tronqué à la fin
> (`export (TXT/JSON/CSV`). Les exports sont prévus dans la phase 6 selon ce format.

---

## Phase 1 — Fondation accessibilité & sécurité (EN COURS)
- [x] `ui_kit.dart` : boutons 48 dp, `Semantics`, `Tooltip`, haptique centralisé.
- [x] Haptique désactivable et persistée (`shared_preferences`).
- [x] Retour Android : retour à l'accueil au lieu de quitter depuis un autre onglet.
- [x] Nettoyage : plus aucune catégorie cochée automatiquement.
- [x] Résumé exact (fichiers + octets) avant suppression.
- [ ] Focus visible vérifié sur TV/clavier (`FocusTraversalGroup`).

## Phase 2 — Catégories de nettoyage étendues
- [ ] Caches publics (existant, à durcir whitelist).
- [ ] Temporaires : `.tmp`, `.temp`, `.part`, `.crdownload`, `.log`, `.bak`.
- [ ] Miniatures orphelines.
- [ ] Installateurs `.apk` / `.xapk` / `.obb` (détection déjà installé / obsolète).
- [ ] Dossiers vides (hors dossiers standards protégés).
- [ ] Résidus d'apps désinstallées (avec avertissement explicite).
- [ ] Fichiers 0 octet / corrompus.

## Phase 3 — Doublons & similaires
- [ ] Groupe par taille exacte → hash partiel → SHA-256 complet.
- [ ] Règles : garder plus ancien / plus récent / dossier prioritaire / manuel.
- [ ] Garde-fou anti-suppression totale du groupe.
- [ ] Images quasi identiques (hash perceptuel, seuil prudent, optionnel).

## Phase 4 — Gros fichiers, captures, vieux téléchargements
- [ ] Seuils 50 / 200 / 500 Mo / 1 Go configurables.
- [ ] Tri taille / date / nom, aperçu sécurisé, sélection multiple.
- [ ] Âge > 7 / 30 / 90 jours.

## Phase 5 — Liste blanche & quarantaine
- [ ] Exclusion par chemin, dossier, extension.
- [ ] Quarantaine locale temporaire puis suppression définitive.
- [ ] Restauration depuis la quarantaine.

## Phase 6 — Journal & exports
- [ ] Filtres catégorie / statut, recherche, détails d'erreur.
- [ ] Export TXT / JSON / CSV et copie rapide du chemin.

## Phase 7 — Mises à jour & finition
- [ ] Barre de progression de téléchargement.
- [ ] Contrôle d'intégrité strict (déjà en place, à tester avec hash invalide).
- [ ] Vérification finale `flutter analyze` + build release + publication.

---

## Matrice générative (structure des +2 200 idées)
Au lieu d'écrire 2 200 lignes, chaque fonctionnalité est générée par le croisement :

- **12 catégories** : caches, temporaires, téléchargements partiels, installateurs,
  doublons exacts, images similaires, gros fichiers, captures, vieux `Download`,
  dossiers vides, résidus d'apps, fichiers vides/corrompus.
- **15 règles** : âge 7/30/90 j, taille 10/100/500 Mo, extension, motif de nom,
  dossier d'origine, déjà installé/obsolète, garder ancien/récent, whitelist,
  ignorer < 24 h, tri décroissant.
- **12 actions** : compteur+taille+exemples, cases individuel/lot, aperçu,
  quarantaine, suppression confirmée, restauration, whitelist, copie du chemin,
  export TXT/JSON/CSV, notification, journal, annulation.

Chaque élément livré doit être mesurable réellement et journalisé.

---

## Politique de publication : stable uniquement
- Décision utilisateur : **plus aucune pré-release**. Toute version publiée est stable.
- Chaque release utilisation un tag `vX.Y.Z`, `prerelease = false`, `draft = false`.
- `releases/latest` pointe donc toujours sur la version stable courante.
- Le comparateur de versions (`models.dart` et `updater.py`) reste compatible bêta pour
  l'historique, mais aucune nouvelle bêta ne sera publiée.
- Version courante : **3.17.0 stable** (identité The Golden Clean, icône dorée, splash
  screen natif Android + Flutter, thème or/clair premium **et thème sombre doré
  persisté**, notification à deux actions GitHub / Télécharger, APK enregistré dans
  `Téléchargements/The Golden Clean`, dialogue de mise à jour lisible, confirmation
  d'installation séparée, outils doublons / gros fichiers / quarantaine / whitelist /
  export, 7 catégories, historique des versions, **graphique de l'espace réellement
  libéré**, **section « Ce que l'application ne fait pas » dans À propos**).

## Phase 9 — v3.14.0 (livrée, stable)
- [x] Corbeille applicative : quarantaine locale réelle, restauration et vidage
      après résumé exact et confirmation explicite, sans prétendre à une corbeille
      système Android globale.
- [x] Carte thermique (treemap `CustomPainter`) des dossiers réellement les plus
      lourds, calcul hors UI, limites strictes, progression réelle, annulation,
      tooltips/Semantics, aucune suppression depuis la carte.
- [x] Historique des réglages persistant (`settings_history_v1`, rotation 100),
      horodatage ISO, validation stricte et export TXT/JSON/CSV local.
- [x] Statistiques horaires : 24 buckets construits uniquement depuis les
      horodatages réels des nettoyages, total réel et état vide explicite.
- [x] Arborescence SAF lazy : navigation dossier par dossier, tailles à la demande,
      progression/annulation, whitelist, clavier/touches physiques et unique action
      sûre = mise en quarantaine par déplacement après confirmation.

## Phase 10 — v3.15.0 (livrée, stable)
- [x] Correction du freeze/crash de « Analyser les doublons » : hachage SHA-256
      déporté sur `scanExecutor` Kotlin, progression throttlée, annulation
      effective, verrou anti-scans concurrents, gardes `mounted` et error boundary.
- [x] Signature GPG affichée (empreinte et URL de clé fournies) avec copie et
      ouverture de la clé ; vérification automatique restée taille + SHA-256.
- [x] Historique des versions réellement présentes (APK + traces locales +
      version système), état vide explicite, actions honnêtes.
- [x] Thème photo local persistant, fond `Image.file` en `Stack` avec voile et
      contraste calculé, quatre thèmes/contraste élevé/RTL/cadrage préservés.

## Phase 11 — v3.16.0 (livrée, stable)
- [x] Dashboard temps réel : jauges CPU/RAM et courbe à hauteurs fixes, icône
      batterie `CustomPainter`, version discrète, thèmes/contraste/RTL intacts.
- [x] Processus : `getProcesses()` fusionne ActivityManager et UsageStatsManager
      (PACKAGE_USAGE_STATS), libellés PackageManager, recherche nom/package/PID,
      mémoire absente affichée « RAM — » jamais estimée.
- [x] Nettoyage : « ANALYSE COMPLÈTE », favoris épinglés persistés, résumé exact.
- [x] Stockage : RAM en direct par polling léger, catégories réelles et gros
      fichiers mesurés en lecture seule.
- [x] Outils : LAN masqué derrière « Avancé », OTG détecté via UsbManager,
      copie SAF après confirmation et résumé exact.
- [x] Hibernation : sélection illimitée des candidats, « TOUT SÉLECTIONNER »,
      exclusions statiques/dynamiques vérifiées aussi côté natif.
- [x] Historique des permissions, mode dyslexie, comparateur de versions et sons
      système désactivables, tous locaux et sans télémétrie.

## Phase 12 — v3.17.0 (livrée, stable)
- [x] Suggestions contextuelles issues du scan réel, de l'historique horaire,
      de l'espace libre StatFs et des favoris ; sélection explicite, jamais
      d'action automatique ni de chiffre inventé.
- [x] Mode compact persistant, densité réduite et cibles 48 dp conservées,
      sans décalage au démarrage, compatible 4 thèmes / contraste / RTL /
      dyslexie.
- [x] Étiquettes et couleurs `#RRGGBB` locales, intégrées à l'export/import
      signé des réglages, identifiants natifs inchangés.
- [x] Commandes vocales ponctuelles via `RecognizerIntent` (canal
      `com.youssef.tuto14/voice`), parseur FR et confirmation explicite ;
      aucun audio envoyé, aucune permission micro ajoutée, zéro télémétrie.
- [x] Assistant de mise à jour stable : deux releases réelles, taille,
      SHA-256, empreinte GPG et état vide hors réseau ; pas de vérification
      OpenPGP automatique.

## Phase 8 — Finition v3.7.0 (livrée)
- [x] Thème sombre doré sélectionnable dans À propos, persisté via `shared_preferences`
      (`ValueNotifier<bool>` branché sur `MaterialApp`), clair par défaut.
- [x] Historique des `freedBytes` réels renvoyés par `StatsService.cleanSelected`,
      liste horodatée bornée à 30 entrées, graphique en barres et total réel.
- [x] Transparence « Ce que l'application ne fait pas » : root, `/data`, `/cache`,
      processus tiers, dossiers privés, installation silencieuse, télémétrie,
      `MANAGE_EXTERNAL_STORAGE` et quarantaine restaurable décrits honnêtement.
