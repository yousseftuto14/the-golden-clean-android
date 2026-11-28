import 'package:flutter/foundation.dart';

/// Statut global des mises à jour, partagé entre l'accueil, À propos et le dialogue.
final ValueNotifier<String> updateStatusNotifier =
    ValueNotifier<String>('Recherche de mise à jour…');
