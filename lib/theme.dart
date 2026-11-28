import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'widgets.dart';

/// Thème clair (défaut) et thème sombre doré, persistés localement.
/// Aucune donnée utilisateur n'est envoyée : seul un booléen est stocké dans
/// les préférences de l'application.
class ThemeSettings {
  ThemeSettings._();

  static const String prefKey = 'dark_mode_enabled';

  /// Le clair reste le défaut, même si une préférence est absente ou illisible.
  static final ValueNotifier<bool> dark = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      dark.value = prefs.getBool(prefKey) ?? false;
    } catch (e) {
      debugPrint('ThemeSettings.load: $e');
      dark.value = false;
    }
  }

  static Future<void> setDarkMode(bool value) async {
    dark.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(prefKey, value);
    } catch (e) {
      debugPrint('ThemeSettings.setDarkMode: $e');
    }
  }
}

ThemeData buildLightTheme() {
  return ThemeData(
    useMaterial3: true,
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
