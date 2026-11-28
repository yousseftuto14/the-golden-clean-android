import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mode dyslexie : police espacée, interlignage généreux et contraste doux.
/// La taille des cibles (48 dp) et le cadrage ne changent pas.
const String kDyslexiaPrefKey = 'dyslexia_mode_v1';

class DyslexiaSettings {
  DyslexiaSettings._();

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(kDyslexiaPrefKey) ?? false;
    } catch (e) {
      enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kDyslexiaPrefKey, value);
    } catch (e) {
      debugPrint('DyslexiaSettings.setEnabled: $e');
    }
  }

  /// Applique l'espacement et l'interlignage sur toutes les familles de texte.
  /// Aucune couleur n'est modifiée ici : le contraste doux est obtenu en
  /// conservant les thèmes existants et en évitant les traits fins.
  static ThemeData apply(ThemeData theme, bool active) {
    if (!active) return theme;
    TextTheme spaced(TextTheme source) => source.copyWith(
          displayLarge: source.displayLarge?.copyWith(letterSpacing: 0.6, height: 1.45),
          displayMedium: source.displayMedium?.copyWith(letterSpacing: 0.6, height: 1.45),
          displaySmall: source.displaySmall?.copyWith(letterSpacing: 0.6, height: 1.45),
          headlineLarge: source.headlineLarge?.copyWith(letterSpacing: 0.5, height: 1.45),
          headlineMedium: source.headlineMedium?.copyWith(letterSpacing: 0.5, height: 1.45),
          headlineSmall: source.headlineSmall?.copyWith(letterSpacing: 0.5, height: 1.45),
          titleLarge: source.titleLarge?.copyWith(letterSpacing: 0.5, height: 1.4),
          titleMedium: source.titleMedium?.copyWith(letterSpacing: 0.4, height: 1.4),
          titleSmall: source.titleSmall?.copyWith(letterSpacing: 0.4, height: 1.4),
          bodyLarge: source.bodyLarge?.copyWith(letterSpacing: 0.5, height: 1.55),
          bodyMedium: source.bodyMedium?.copyWith(letterSpacing: 0.5, height: 1.55),
          bodySmall: source.bodySmall?.copyWith(letterSpacing: 0.4, height: 1.5),
          labelLarge: source.labelLarge?.copyWith(letterSpacing: 0.4, height: 1.35),
          labelMedium: source.labelMedium?.copyWith(letterSpacing: 0.4, height: 1.35),
          labelSmall: source.labelSmall?.copyWith(letterSpacing: 0.3, height: 1.35),
        );
    return theme.copyWith(
      textTheme: spaced(theme.textTheme),
      primaryTextTheme: spaced(theme.primaryTextTheme),
    );
  }
}
