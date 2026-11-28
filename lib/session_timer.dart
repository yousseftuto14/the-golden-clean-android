import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';
import 'permissions.dart';
import 'services.dart';
import 'state.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Minuteur de session : jamais de déclenchement automatique de nettoyage.
/// À la fin, une notification locale est envoyée et l'action est journalisée.
class SessionSnapshot {
  final int minutes;
  final int remainingSeconds;
  final bool running;

  const SessionSnapshot({
    required this.minutes,
    required this.remainingSeconds,
    required this.running,
  });

  String get label {
    final seconds = remainingSeconds.clamp(0, 24 * 3600);
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:'
          '${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}

class SessionTimerService {
  SessionTimerService._();

  static const String prefMinutes = 'session_minutes';
  static const String prefEnd = 'session_end_ms';
  static const String prefRemaining = 'session_remaining_s';
  static const List<int> presets = <int>[30, 60, 90];

  static final ValueNotifier<SessionSnapshot> value =
      ValueNotifier<SessionSnapshot>(
    const SessionSnapshot(minutes: 30, remainingSeconds: 30 * 60, running: false),
  );

  static Timer? _tick;
  static int? _endsAtMs;
  static bool _finishedNotified = false;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final minutes = prefs.getInt(prefMinutes) ?? 30;
      final safeMinutes = minutes > 0 && minutes <= 480 ? minutes : 30;
      final end = prefs.getInt(prefEnd);
      final storedRemaining = prefs.getInt(prefRemaining);
      var remaining = storedRemaining ?? safeMinutes * 60;
      if (remaining < 0 || remaining > 480 * 60) remaining = safeMinutes * 60;
      var running = false;
      if (end != null) {
        final left = ((end - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
        if (left > 0) {
          running = true;
          _endsAtMs = end;
          remaining = left;
        } else {
          remaining = 0;
        }
      }
      value.value = SessionSnapshot(
        minutes: safeMinutes,
        remainingSeconds: remaining,
        running: running,
      );
      _finishedNotified = !running && remaining == 0;
      if (running) _startTicking();
    } catch (e) {
      debugPrint('SessionTimerService.load: $e');
    }
  }

  static Future<void> setMinutes(int minutes) async {
    final safe = minutes > 0 && minutes <= 480 ? minutes : 30;
    value.value = SessionSnapshot(
      minutes: safe,
      remainingSeconds: safe * 60,
      running: false,
    );
    _endsAtMs = null;
    _finishedNotified = false;
    _tick?.cancel();
    _tick = null;
    await _persist(remaining: safe * 60, end: null);
    await StatsService.logEvent('SESSION', 'Durée réglée : $safe min.');
  }

  static Future<void> start() async {
    if (value.value.running) return;
    var remaining = value.value.remainingSeconds;
    if (remaining <= 0) remaining = value.value.minutes * 60;
    _endsAtMs = DateTime.now().millisecondsSinceEpoch + remaining * 1000;
    _finishedNotified = false;
    value.value = SessionSnapshot(
      minutes: value.value.minutes,
      remainingSeconds: remaining,
      running: true,
    );
    await _persist(remaining: remaining, end: _endsAtMs);
    await StatsService.logEvent('SESSION', 'Minuteur démarré : ${value.value.label} restantes.');
    _startTicking();
  }

  static Future<void> pause() async {
    if (!value.value.running) return;
    _tick?.cancel();
    _tick = null;
    final left = _endsAtMs == null
        ? 0
        : ((_endsAtMs! - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
    final remaining = left > 0 ? left : 0;
    _endsAtMs = null;
    value.value = SessionSnapshot(
      minutes: value.value.minutes,
      remainingSeconds: remaining,
      running: false,
    );
    await _persist(remaining: remaining, end: null);
    await StatsService.logEvent('SESSION', 'Minuteur mis en pause à ${value.value.label}.');
  }

  static Future<void> reset() async {
    _tick?.cancel();
    _tick = null;
    _endsAtMs = null;
    _finishedNotified = false;
    final remaining = value.value.minutes * 60;
    value.value = SessionSnapshot(
      minutes: value.value.minutes,
      remainingSeconds: remaining,
      running: false,
    );
    await _persist(remaining: remaining, end: null);
    await StatsService.logEvent('SESSION', 'Minuteur réinitialisé.');
  }

  static void _startTicking() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  static Future<void> _onTick() async {
    if (_endsAtMs == null) {
      _tick?.cancel();
      _tick = null;
      return;
    }
    final left = ((_endsAtMs! - DateTime.now().millisecondsSinceEpoch) / 1000).ceil();
    if (left > 0) {
      value.value = SessionSnapshot(
        minutes: value.value.minutes,
        remainingSeconds: left,
        running: true,
      );
      await _persist(remaining: left, end: _endsAtMs);
      return;
    }
    _tick?.cancel();
    _tick = null;
    _endsAtMs = null;
    value.value = SessionSnapshot(
      minutes: value.value.minutes,
      remainingSeconds: 0,
      running: false,
    );
    await _persist(remaining: 0, end: null);
    if (_finishedNotified) return;
    _finishedNotified = true;
    await StatsService.logEvent('SESSION', 'Fin du minuteur : aucun nettoyage lancé automatiquement.');
    await StatsService.showSessionNotification(
      'Session terminée',
      'Ton minuteur est écoulé. Aucun nettoyage n’a été lancé automatiquement.',
    );
  }

  static Future<void> _persist({required int remaining, required int? end}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefMinutes, value.value.minutes);
      await prefs.setInt(prefRemaining, remaining);
      if (end == null) {
        await prefs.remove(prefEnd);
      } else {
        await prefs.setInt(prefEnd, end);
      }
    } catch (e) {
      debugPrint('SessionTimerService._persist: $e');
    }
  }
}

/// Carte affichée dans le tableau de bord. Aucune action destructive.
class SessionTimerCard extends StatefulWidget {
  const SessionTimerCard({super.key});

  @override
  State<SessionTimerCard> createState() => _SessionTimerCardState();
}

class _SessionTimerCardState extends State<SessionTimerCard> {
  final TextEditingController _custom = TextEditingController();

  @override
  void initState() {
    super.initState();
    _custom.text = '${SessionTimerService.value.value.minutes}';
  }

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  /// POST_NOTIFICATIONS n'est demandé qu'au démarrage volontaire du minuteur,
  /// jamais au lancement de l'application ni pendant un nettoyage.
  Future<void> _toggle() async {
    final running = SessionTimerService.value.value.running;
    if (running) {
      await SessionTimerService.pause();
      return;
    }
    final statuses = await PermissionService.getPermissionStatuses();
    if (statuses.sdk >= 33 && statuses.notifications == 'denied') {
      await PermissionService.requestNotifications();
    }
    await SessionTimerService.start();
  }

  Future<void> _applyCustom() async {
    final minutes = int.tryParse(_custom.text.trim()) ?? 0;
    if (minutes < 1 || minutes > 480) {
      setState(() {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Durée personnalisée : 1 à 480 minutes.')),
        );
      });
      return;
    }
    await SessionTimerService.setMinutes(minutes);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SessionSnapshot>(
      valueListenable: SessionTimerService.value,
      builder: (context, snapshot, _) {
        final running = snapshot.running;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: '${tr('Minuteur de session')} : ${snapshot.label}',
              child: Text(
                snapshot.label,
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary(context),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              running
                  ? tr('Compte à rebours en cours · aucun nettoyage automatique')
                  : (snapshot.remainingSeconds == 0
                      ? tr('Session terminée · ouvre le nettoyage si tu veux')
                      : tr('En pause · aucun nettoyage automatique')),
              style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final minutes in SessionTimerService.presets)
                  AccessibleButton(
                    label: '$minutes min',
                    icon: Icons.schedule,
                    filled: snapshot.minutes == minutes,
                    tooltip: 'Régler le minuteur sur $minutes minutes',
                    onPressed: () async {
                      await SessionTimerService.setMinutes(minutes);
                      _custom.text = '$minutes';
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                SizedBox(
                  width: 96,
                  child: TextField(
                    controller: _custom,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Min.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AccessibleButton(
                  label: tr('APPLIQUER'),
                  icon: Icons.check,
                  filled: false,
                  tooltip: 'Appliquer une durée personnalisée (1 à 480 minutes)',
                  onPressed: _applyCustom,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                AccessibleButton(
                  label: running ? tr('PAUSE') : tr('DÉMARRER'),
                  icon: running ? Icons.pause : Icons.play_arrow,
                  tooltip: running
                      ? 'Mettre le compte à rebours en pause'
                      : 'Démarrer le compte à rebours',
                  onPressed: _toggle,
                ),
                AccessibleButton(
                  label: tr('RÉINITIALISER'),
                  icon: Icons.restart_alt,
                  filled: false,
                  tooltip: 'Replacer le minuteur à sa durée réglée',
                  onPressed: SessionTimerService.reset,
                ),
                AccessibleButton(
                  label: tr('NETTOYER MAINTENANT'),
                  icon: Icons.cleaning_services,
                  filled: false,
                  tooltip: 'Ouvrir l’onglet Nettoyage sans rien lancer automatiquement',
                  onPressed: () {
                    HapticSettings.tap();
                    requestedTabIndex.value = 2;
                  },
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
