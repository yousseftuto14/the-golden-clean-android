import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sons courts fournis par le système (SystemSound) : aucune dépendance lourde,
/// aucun fichier audio embarqué, aucun fichier créé. Le son système respecte
/// le mode silencieux et le volume de l'appareil — aucune tentative de contourner
/// ce réglage.
const String kSoundFeedbackPrefKey = 'sound_feedback_v1';

class SoundFeedback {
  SoundFeedback._();

  static const SystemSoundType _type = SystemSoundType.click;
  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(kSoundFeedbackPrefKey) ?? true;
    } catch (e) {
      enabled.value = true;
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kSoundFeedbackPrefKey, value);
    } catch (e) {
      debugPrint('SoundFeedback.setEnabled: $e');
    }
  }

  static void _play() {
    if (!enabled.value) return;
    try {
      SystemSound.play(_type);
    } catch (e) {
      debugPrint('SoundFeedback: $e');
    }
  }

  /// Fin d'un scan réel (doublons, gros fichiers, amovible…).
  static void scanCompleted() => _play();

  /// Mise à jour détectée ou téléchargement terminé et vérifié.
  static void updateReady() => _play();
}
