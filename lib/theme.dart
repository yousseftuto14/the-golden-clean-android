import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widgets.dart';

/// Trois thèmes persistés localement : clair (défaut), or/sombre et bleu nuit.
/// Aucune donnée utilisateur n'est envoyée : seul un petit entier est stocké
/// dans les préférences de l'application.
class ThemeSettings {
  ThemeSettings._();

  static const int modeLight = 0;
  static const int modeDarkGold = 1;
  static const int modeNightBlue = 2;

  /// Nouvelle clé : 0 = clair, 1 = or/sombre, 2 = bleu nuit.
  static const String prefKey = 'theme_mode';

  /// Ancienne clé booléenne. Elle n'est pas supprimée et reste lisible pour
  /// les versions précédentes : true correspondait au mode or/sombre.
  static const String legacyPrefKey = 'dark_mode_enabled';

  static final ValueNotifier<int> mode = ValueNotifier<int>(modeLight);

  static bool get isDarkMode => mode.value != modeLight;

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getInt(prefKey);
      if (stored == modeLight || stored == modeDarkGold || stored == modeNightBlue) {
        mode.value = stored!;
        return;
      }
      // Migration propre de l'ancien booléen, sans effacer l'ancienne clé.
      final migrated = prefs.getBool(legacyPrefKey) == true
          ? modeDarkGold
          : modeLight;
      mode.value = migrated;
      await prefs.setInt(prefKey, migrated);
    } catch (e) {
      debugPrint('ThemeSettings.load: $e');
      mode.value = modeLight;
    }
  }

  static Future<void> setMode(int value) async {
    if (value != modeLight && value != modeDarkGold && value != modeNightBlue) {
      return;
    }
    mode.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefKey, value);
    } catch (e) {
      debugPrint('ThemeSettings.setMode: $e');
    }
  }

  /// Conserve l'ancien vocabulaire pour les appelants historiques.
  static Future<void> setDarkMode(bool value) =>
      setMode(value ? modeDarkGold : modeLight);
}

/// Mode « faible encre » : uniquement visuel. Il réduit ombres, dégradés et
/// transparences, sans toucher au nettoyage, à la surveillance des stats ni au
/// splash natif Android. Compatible avec les trois thèmes.
class LowInkSettings {
  LowInkSettings._();

  static const String prefKey = 'low_ink';

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(prefKey) ?? false;
    } catch (e) {
      debugPrint('LowInkSettings.load: $e');
      enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKey, value);
    } catch (e) {
      debugPrint('LowInkSettings.setEnabled: $e');
    }
  }
}

/// Applique le mode faible encre à un ThemeData déjà construit. Les palettes
/// sémantiques sont remplacées par une copie à `lowInk = true` : les widgets
/// personnalisés lisent ce drapeau via `AppColors.lowInk(context)` et se
/// reconstruisent donc avec le thème, sans dépendance circulaire.
ThemeData applyLowInk(ThemeData theme, bool enabled) {
  if (!enabled) return theme;
  final extensions = Map<Object, ThemeExtension<dynamic>>.from(theme.extensions);
  for (final key in extensions.keys.toList()) {
    final value = extensions[key];
    if (value is AppPalette) extensions[key] = value.copyWith(lowInk: true);
  }
  return theme.copyWith(
    extensions: extensions.values,
    splashFactory: NoSplash.splashFactory,
    cardTheme: theme.cardTheme.copyWith(
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: theme.dialogTheme.copyWith(
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    appBarTheme: theme.appBarTheme.copyWith(
      elevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
  );
}

ThemeData buildLightTheme() {
  return ThemeData(
    useMaterial3: true,
    extensions: const <ThemeExtension<AppPalette>>[lightPalette],
    colorScheme: ColorScheme.fromSeed(
      seedColor: kGold,
      primary: kPrimary,
      secondary: kGold,
      tertiary: kMint,
      surface: Colors.white,
    ),
    scaffoldBackgroundColor: kBackground,
    appBarTheme: const AppBarTheme(
      backgroundColor: kPrimary,
      foregroundColor: Color(0xFFFFF9E6),
      elevation: 0,
      centerTitle: true,
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      selectedItemColor: kPrimary,
      unselectedItemColor: Color(0xFF8C7A55),
      backgroundColor: Colors.white,
      type: BottomNavigationBarType.fixed,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      titleTextStyle: const TextStyle(
        color: kInk,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      contentTextStyle: const TextStyle(color: kInk, fontSize: 13),
    ),
  );
}

ThemeData buildDarkTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    extensions: const <ThemeExtension<AppPalette>>[darkPalette],
    colorScheme: ColorScheme.fromSeed(
      seedColor: kDarkGold,
      brightness: Brightness.dark,
      primary: kDarkGold,
      onPrimary: kDarkBackground,
      secondary: kDarkGold,
      onSecondary: kDarkBackground,
      tertiary: kDarkMint,
      onTertiary: kDarkBackground,
      surface: kDarkSurface,
      onSurface: kDarkText,
      surfaceTint: kDarkGold,
      outline: kDarkOutline,
    ),
    scaffoldBackgroundColor: kDarkBackground,
    canvasColor: kDarkSurface,
    cardColor: kDarkSurface,
    dividerColor: kDarkOutline,
    hintColor: kDarkMuted,
    textTheme: Typography.material2021().black.apply(
          bodyColor: kDarkText,
          displayColor: kDarkText,
        ),
    appBarTheme: const AppBarTheme(
      backgroundColor: kDarkSurface,
      foregroundColor: kDarkText,
      elevation: 0,
      centerTitle: true,
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      selectedItemColor: kDarkGold,
      unselectedItemColor: kDarkMuted,
      backgroundColor: kDarkSurface,
      type: BottomNavigationBarType.fixed,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: kDarkSurface,
      titleTextStyle: const TextStyle(
        color: kDarkText,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      contentTextStyle: const TextStyle(color: kDarkText, fontSize: 13),
    ),
  );
}

ThemeData buildNightTheme() {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    extensions: const <ThemeExtension<AppPalette>>[nightPalette],
    colorScheme: ColorScheme.fromSeed(
      seedColor: kNightGold,
      brightness: Brightness.dark,
      primary: kNightGold,
      onPrimary: kNightBackground,
      secondary: kNightGold,
      onSecondary: kNightBackground,
      tertiary: kNightMint,
      onTertiary: kNightBackground,
      surface: kNightSurface,
      onSurface: kNightText,
      surfaceTint: kNightGold,
      outline: kNightOutline,
    ),
    scaffoldBackgroundColor: kNightBackground,
    canvasColor: kNightSurface,
    cardColor: kNightSurface,
    dividerColor: kNightOutline,
    hintColor: kNightSecondary,
    textTheme: Typography.material2021().black.apply(
          bodyColor: kNightText,
          displayColor: kNightText,
        ),
    appBarTheme: const AppBarTheme(
      backgroundColor: kNightSurface,
      foregroundColor: kNightText,
      elevation: 0,
      centerTitle: true,
    ),
    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      selectedItemColor: kNightGold,
      unselectedItemColor: kNightSecondary,
      backgroundColor: kNightSurface,
      type: BottomNavigationBarType.fixed,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: kNightSurface,
      titleTextStyle: const TextStyle(
        color: kNightText,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      contentTextStyle: const TextStyle(color: kNightText, fontSize: 13),
    ),
  );
}
