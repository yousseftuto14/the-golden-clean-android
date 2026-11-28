import 'package:flutter/foundation.dart';

/// Statut global des mises à jour, partagé entre l'accueil, À propos et le dialogue.
final ValueNotifier<String> updateStatusNotifier = ValueNotifier<String>(
  'Recherche de mise à jour…',
);

/// Verrou global : évite deux dialogues ou deux téléchargements simultanés
/// (vérification automatique + bouton manuel).
final ValueNotifier<bool> updateBusy = ValueNotifier<bool>(false);

/// Demande d'ouverture d'un onglet (minuteur « nettoyer maintenant »).
/// Aucun nettoyage n'est déclenché : seul l'affichage change.
final ValueNotifier<int?> requestedTabIndex = ValueNotifier<int?>(null);

/// Index des onglets de la navigation principale. Les commandes vocales
/// n'utilisent que ces constantes, jamais un identifiant de catégorie.
const int kDashboardTab = 0;
const int kCleaningTab = 2;
const int kToolsTab = 5;

/// Incrémenté par une commande vocale « analyser » : l'écran Nettoyage relance
/// son analyse existante, sans jamais sélectionner ni supprimer quoi que ce soit.
final ValueNotifier<int> cleanScanRequest = ValueNotifier<int>(0);

/// Message d'une commande vocale affiché dans l'écran concerné. Aucune action
/// n'est déclenchée par la simple présence de ce message.
final ValueNotifier<String> voiceNotice = ValueNotifier<String>('');
