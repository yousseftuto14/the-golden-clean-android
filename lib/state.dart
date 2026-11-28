import 'package:flutter/foundation.dart';

/// Statut global des mises à jour, partagé entre l'accueil, À propos et le dialogue.
final ValueNotifier<String> updateStatusNotifier =
    ValueNotifier<String>('Recherche de mise à jour…');

/// Verrou global : évite deux dialogues ou deux téléchargements simultanés
/// (vérification automatique + bouton manuel).
final ValueNotifier<bool> updateBusy = ValueNotifier<bool>(false);

/// Demande d'ouverture d'un onglet (minuteur « nettoyer maintenant »).
/// Aucun nettoyage n'est déclenché : seul l'affichage change.
final ValueNotifier<int?> requestedTabIndex = ValueNotifier<int?>(null);
