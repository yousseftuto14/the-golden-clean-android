import 'dart:async';

import 'package:flutter/foundation.dart';

import 'hibernation.dart';
import 'removable.dart';
import 'services.dart';
import 'tree_browser.dart';

/// Arrêt d'urgence global. Toutes les annulations enregistrées sont exécutées
/// séquentiellement et attendues : aucune coroutine n'est laissée orpheline.
/// Une demande en cours n'en déclenche pas une seconde.
class EmergencyStop {
  EmergencyStop._();

  static final Map<String, Future<void> Function()> _callbacks =
      <String, Future<void> Function()>{};
  static final ValueNotifier<int> request = ValueNotifier<int>(0);
  static final ValueNotifier<bool> actionsSuspended = ValueNotifier<bool>(false);
  static final ValueNotifier<String> lastReport = ValueNotifier<String>('');

  static const Duration _callbackTimeout = Duration(seconds: 5);
  static bool _stopping = false;
  static bool _nativeRegistered = false;
  static Completer<String>? _activeStop;

  static int get registeredCount => _callbacks.length;

  /// Enregistre une annulation locale (scan en cours, hibernation, outil).
  /// L'identifiant est stable : réenregistrer remplace l'ancien callback.
  static void register(String id, Future<void> Function() callback) {
    if (id.trim().isEmpty) return;
    _callbacks[id] = callback;
  }

  static void unregister(String id) => _callbacks.remove(id);

  /// Les annulations natives sont enregistrées une seule fois au démarrage.
  /// Elles utilisent exclusivement les canaux et méthodes existants.
  static void registerNativeFallbacks() {
    if (_nativeRegistered) return;
    _nativeRegistered = true;
    register('native.duplicates', () async {
      await StatsService.cancelFuzzyScan();
    });
    register('native.treeBrowser', () async {
      await TreeBrowserService.cancelSizes();
    });
    register('native.removable', () async {
      await RemovableService.cancel();
    });
    register('native.hibernation', () async {
      await HibernationService.cancelForceStop();
    });
  }

  /// Déclenche toutes les annulations puis suspend les actions en attente.
  /// Le rapport est honnête : une suppression déjà terminée et irréversible
  /// ne peut pas être annulée par ce bouton.
  static Future<String> trigger() async {
    if (_stopping) {
      // Deux appuis rapides attendent le même rapport : aucune annulation
      // n'est exécutée deux fois et aucun appel ne reste sans réponse.
      return _activeStop?.future ?? lastReport.value;
    }
    _stopping = true;
    _activeStop = Completer<String>();
    actionsSuspended.value = true;
    request.value++;
    final snapshot = Map<String, Future<void> Function()>.from(_callbacks);
    var ok = 0;
    var failed = 0;
    for (final entry in snapshot.entries) {
      try {
        await entry.value().timeout(
          _callbackTimeout,
          onTimeout: () => throw TimeoutException('Annulation trop lente'),
        );
        ok++;
      } catch (e) {
        failed++;
        debugPrint('EmergencyStop.${entry.key}: $e');
      }
    }
    final report =
        'Arrêt d’urgence : $ok annulation(s) confirmée(s), $failed échec(s). '
        'Les actions en attente sont désactivées et l’application revient à '
        'l’accueil. Relance une analyse pour réactiver les actions.\n'
        'Si une suppression a déjà été confirmée et terminée, elle est '
        'irréversible : l’arrêt d’urgence ne peut pas la défaire. '
        'Consulte le Journal pour connaître les suppressions réellement '
        'effectuées.';
    lastReport.value = report;
    final active = _activeStop;
    _activeStop = null;
    _stopping = false;
    active?.complete(report);
    return report;
  }

  /// Une nouvelle analyse explicite réactive les actions. L'appel est ignoré
  /// pendant un arrêt en cours pour ne pas réactiver une action annulée.
  static void beginOperation() {
    if (_stopping) return;
    actionsSuspended.value = false;
  }
}
