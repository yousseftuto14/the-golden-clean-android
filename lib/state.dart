import 'package:flutter/foundation.dart';

/// Statut global des mises à jour, partagé entre l'accueil, À propos et le dialogue.
final ValueNotifier<String> updateStatusNotifier =
    ValueNotifier<String>('Recherche de mise à jour…');

/// Verrou global : évite deux dialogues ou deux téléchargements simultanés
/// (vérification automatique + bouton manuel).
final ValueNotifier<bool> updateBusy = ValueNotifier<bool>(false);
