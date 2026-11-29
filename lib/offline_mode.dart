import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clé dédiée au mode hors ligne forcé. Aucune autre clé existante n'est
/// réutilisée : les réglages déjà enregistrés restent lisibles tels quels.
const String kOfflineForcedKey = 'offline_forced_v1';

/// Décision réseau calculée avant tout appel HTTP. Le mode hors ligne bloque
/// les appels automatiques ; une vérification explicitement demandée par
/// l'utilisateur reste autorisée et doit être signalée clairement dans l'UI.
@immutable
class NetworkDecision {
  const NetworkDecision({required this.allowed, required this.reason});

  final bool allowed;
  final String reason;
}

NetworkDecision decideNetworkAccess({
  required bool offlineForced,
  required bool explicitRequest,
}) {
  if (!offlineForced) {
    return const NetworkDecision(
      allowed: true,
      reason: 'Accès réseau normal (aucun envoi de données utilisateur).',
    );
  }
  if (explicitRequest) {
    return const NetworkDecision(
      allowed: true,
      reason:
          'Mode hors ligne forcé : une vérification explicitement demandée '
          'est autorisée. Aucun autre appel réseau automatique.',
    );
  }
  return const NetworkDecision(
    allowed: false,
    reason: 'Mode hors ligne forcé : aucun appel réseau automatique.',
  );
}

/// Réglage persistant, chargé avant le premier frame dans `main()`.
class OfflineModeSettings {
  OfflineModeSettings._();

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(kOfflineForcedKey) ?? false;
    } catch (e) {
      debugPrint('OfflineModeSettings.load: $e');
      enabled.value = false;
    }
  }

  static Future<void> set(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kOfflineForcedKey, value);
    } catch (e) {
      debugPrint('OfflineModeSettings.set: $e');
    }
  }
}

/// Lit une valeur de préférence stockée sous forme JSON sans jamais faire
/// confiance à son type. Utilisé aussi par la réparation locale.
bool isJsonPreferenceValid(String key, Object? value) {
  if (value == null) return true;
  if (value is! String) return false;
  try {
    jsonDecode(value);
    return true;
  } catch (_) {
    return false;
  }
}
