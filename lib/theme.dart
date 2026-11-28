import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_history.dart';
import 'widgets.dart';

/// Quatre thèmes persistés localement : clair (défaut), or/sombre, bleu nuit
/// et personnalisé. Aucune donnée utilisateur n'est envoyée : seuls de petits
/// réglages locaux sont stockés dans les préférences de l'application.
class ThemeSettings {
  ThemeSettings._();

  static const int modeLight = 0;
  static const int modeDarkGold = 1;
  static const int modeNightBlue = 2;
  static const int modeCustom = 3;

  /// Clé historique : 0 = clair, 1 = or/sombre, 2 = bleu nuit, 3 = personnalisé.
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
      if (stored == modeLight ||
          stored == modeDarkGold ||
          stored == modeNightBlue ||
          stored == modeCustom) {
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
    if (value != modeLight &&
        value != modeDarkGold &&
        value != modeNightBlue &&
        value != modeCustom) {
      return;
    }
    mode.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getInt(prefKey);
      await prefs.setInt(prefKey, value);
      await settingsHistory.record(
        key: prefKey,
        oldValue: old,
        newValue: value,
        source: 'apparence',
      );
    } catch (e) {
      debugPrint('ThemeSettings.setMode: $e');
    }
  }

  /// Conserve l'ancien vocabulaire pour les appelants historiques.
  static Future<void> setDarkMode(bool value) =>
      setMode(value ? modeDarkGold : modeLight);
}

/// Analyse une couleur hexadécimale strictement au format `#RRGGBB`.
/// Renvoie null pour toute autre valeur (aucune couleur inventée).
Color? parseHexColor(String? raw) {
  if (raw == null) return null;
  final value = raw.trim();
  if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) return null;
  return Color(int.parse('FF${value.substring(1).toUpperCase()}', radix: 16));
}

/// Normalise une couleur saisie en `#RRGGBB` majuscule, ou null si invalide.
String? normalizeHexColor(String? raw) {
  final color = parseHexColor(raw);
  if (color == null) return null;
  return '#${color.value.toRadixString(16).substring(2).toUpperCase()}';
}

/// Couleurs du thème personnalisé. Valeurs par défaut sûres : fond sombre
/// chaud, texte ivoire et accent or, tous lisibles même si la saisie échoue.
@immutable
class CustomThemeColors {
  const CustomThemeColors({
    required this.accentHex,
    required this.bgHex,
    required this.textHex,
  });

  factory CustomThemeColors.defaults() => const CustomThemeColors(
        accentHex: CustomThemeSettings.defaultAccent,
        bgHex: CustomThemeSettings.defaultBg,
        textHex: CustomThemeSettings.defaultText,
      );

  final String accentHex;
  final String bgHex;
  final String textHex;

  Color get accent => parseHexColor(accentHex) ?? const Color(0xFFC9A227);
  Color get background => parseHexColor(bgHex) ?? const Color(0xFF17120A);
  Color get text => parseHexColor(textHex) ?? const Color(0xFFF6E7B4);

  Map<String, String> toPrefs() => <String, String>{
        CustomThemeSettings.prefAccent: accentHex,
        CustomThemeSettings.prefBg: bgHex,
        CustomThemeSettings.prefText: textHex,
      };
}

/// Trois couleurs choisies par l'utilisateur, stockées localement. Les clés
/// sont indépendantes de `theme_mode` : les modes 0/1/2 restent inchangés.
class CustomThemeSettings {
  CustomThemeSettings._();

  static const String prefAccent = 'custom_accent';
  static const String prefBg = 'custom_bg';
  static const String prefText = 'custom_text';

  static const String defaultAccent = '#C9A227';
  static const String defaultBg = '#17120A';
  static const String defaultText = '#F6E7B4';

  static final ValueNotifier<CustomThemeColors> colors =
      ValueNotifier<CustomThemeColors>(CustomThemeColors.defaults());

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      colors.value = CustomThemeColors(
        accentHex: normalizeHexColor(prefs.getString(prefAccent)) ??
            defaultAccent,
        bgHex: normalizeHexColor(prefs.getString(prefBg)) ?? defaultBg,
        textHex: normalizeHexColor(prefs.getString(prefText)) ?? defaultText,
      );
    } catch (e) {
      debugPrint('CustomThemeSettings.load: $e');
      colors.value = CustomThemeColors.defaults();
    }
  }

  /// Applique les trois couleurs après validation stricte. Renvoie false si
  /// une saisie est invalide : rien n'est alors modifié.
  static Future<bool> apply(String accent, String bg, String text) async {
    final a = normalizeHexColor(accent);
    final b = normalizeHexColor(bg);
    final t = normalizeHexColor(text);
    if (a == null || b == null || t == null) return false;
    final next = CustomThemeColors(accentHex: a, bgHex: b, textHex: t);
    colors.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final entry in next.toPrefs().entries) {
        final old = prefs.getString(entry.key);
        await prefs.setString(entry.key, entry.value);
        await settingsHistory.record(
          key: entry.key,
          oldValue: old,
          newValue: entry.value,
          source: 'couleurs personnalisées',
        );
      }
    } catch (e) {
      debugPrint('CustomThemeSettings.apply: $e');
    }
    return true;
  }
}

/// Taille du texte, réglable sans jamais réduire les cibles tactibles (48 dp).
class TextScaleSettings {
  TextScaleSettings._();

  static const String prefKey = 'text_scale';
  static const double normal = 1.0;
  static const double large = 1.15;
  static const double extraLarge = 1.30;
  static const List<double> options = <double>[normal, large, extraLarge];

  static final ValueNotifier<double> scale = ValueNotifier<double>(normal);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getDouble(prefKey);
      scale.value = (stored != null && options.contains(stored)) ? stored : normal;
    } catch (e) {
      debugPrint('TextScaleSettings.load: $e');
      scale.value = normal;
    }
  }

  static Future<void> set(double value) async {
    if (!options.contains(value)) return;
    scale.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getDouble(prefKey);
      await prefs.setDouble(prefKey, value);
      await settingsHistory.record(
        key: prefKey,
        oldValue: old,
        newValue: value,
        source: 'taille du texte',
      );
    } catch (e) {
      debugPrint('TextScaleSettings.set: $e');
    }
  }

  static String label(double value) {
    switch (value) {
      case large:
        return 'GRAND';
      case extraLarge:
        return 'TRÈS GRAND';
      default:
        return 'NORMAL';
    }
  }
}

/// Mode kiosque : simplement une interface sans barres système. Ce n'est PAS
/// un verrouillage de sécurité : Android reste accessible et le nettoyage, la
/// surveillance et le monitoring continuent exactement comme d'habitude.
class KioskSettings {
  KioskSettings._();

  static const String prefKey = 'kiosk_mode';

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(prefKey) ?? false;
    } catch (e) {
      debugPrint('KioskSettings.load: $e');
      enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getBool(prefKey);
      await prefs.setBool(prefKey, value);
      await settingsHistory.record(
        key: prefKey,
        oldValue: old,
        newValue: value,
        source: 'mode kiosque',
      );
    } catch (e) {
      debugPrint('KioskSettings.setEnabled: $e');
    }
  }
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
      final old = prefs.getBool(prefKey);
      await prefs.setBool(prefKey, value);
      await settingsHistory.record(
        key: prefKey,
        oldValue: old,
        newValue: value,
        source: 'faible encre',
      );
    } catch (e) {
      debugPrint('LowInkSettings.setEnabled: $e');
    }
  }
}

/// Contraste très élevé : palette indépendante, persistée localement. Les
/// quatre modes de thème existants sont conservés : cette bascule ne fait que
/// surcharger la palette (fonds noirs, texte blanc, bordures franches).
class HighContrastSettings {
  HighContrastSettings._();

  static const String prefKey = 'high_contrast';

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(false);

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(prefKey) ?? false;
    } catch (e) {
      debugPrint('HighContrastSettings.load: $e');
      enabled.value = false;
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getBool(prefKey);
      await prefs.setBool(prefKey, value);
      await settingsHistory.record(
        key: prefKey,
        oldValue: old,
        newValue: value,
        source: 'contraste élevé',
      );
    } catch (e) {
      debugPrint('HighContrastSettings.setEnabled: $e');
    }
  }
}

/// Applique la palette Very High Contrast à un ThemeData déjà construit.
/// Bordures, fonds, texte, boutons et icônes suivent la palette sémantique.
ThemeData applyHighContrast(ThemeData theme, bool enabled) {
  if (!enabled) return theme;
  final base = theme.copyWith(
    extensions: const <ThemeExtension<AppPalette>>[highContrastPalette],
    colorScheme: ColorScheme.fromSeed(
      seedColor: highContrastPalette.primary,
      brightness: Brightness.dark,
      primary: highContrastPalette.primary,
      onPrimary: highContrastPalette.onPrimary,
      secondary: highContrastPalette.sky,
      onSecondary: Colors.black,
      tertiary: highContrastPalette.mint,
      onTertiary: Colors.black,
      surface: highContrastPalette.surface,
      onSurface: highContrastPalette.ink,
      outline: highContrastPalette.outline,
      error: highContrastPalette.destructive,
      onError: Colors.black,
    ),
    scaffoldBackgroundColor: highContrastPalette.background,
    canvasColor: highContrastPalette.surface,
    cardColor: highContrastPalette.surface,
    dividerColor: highContrastPalette.outline,
    hintColor: highContrastPalette.muted,
    splashFactory: NoSplash.splashFactory,
    textTheme: Typography.material2021().black.apply(
          bodyColor: highContrastPalette.ink,
          displayColor: highContrastPalette.ink,
        ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      elevation: 0,
      centerTitle: true,
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      selectedItemColor: highContrastPalette.primary,
      unselectedItemColor: Colors.white,
      backgroundColor: Colors.black,
      type: BottomNavigationBarType.fixed,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.black,
      titleTextStyle: const TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.w800,
      ),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
    ),
  );
  return applyLowInk(base, true);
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

/// Luminance perçue simple, suffisante pour choisir un contraste lisible
/// sans dépendre d'un calcul colorimétrique complexe.
bool _isDarkColor(Color color) {
  final brightness =
      0.299 * color.red + 0.587 * color.green + 0.114 * color.blue;
  return brightness < 128;
}

/// Quatrième thème : les trois couleurs choisies sont appliquées partout via
/// `AppColors`/`AppPalette` (voir widgets.dart). Les autres couleurs sémantiques
/// sont dérivées de ces trois valeurs, jamais inventées à partir du réseau.
ThemeData buildCustomTheme() {
  final chosen = CustomThemeSettings.colors.value;
  final accent = chosen.accent;
  final background = chosen.background;
  final ink = chosen.text;
  final dark = _isDarkColor(background);
  final mixTarget = dark ? Colors.white : Colors.black;
  final surface = Color.lerp(background, mixTarget, dark ? 0.07 : 0.04)!;
  final deep = Color.lerp(background, mixTarget, dark ? 0.12 : 0.08)!;
  final outline = Color.lerp(background, accent, 0.35)!;
  final muted = ink.withAlpha(190);
  final onPrimary = _isDarkColor(accent)
      ? const Color(0xFFFFFFFF)
      : const Color(0xFF1A1408);
  final palette = AppPalette(
    primary: accent,
    gold: accent,
    goldLight: ink,
    sky: accent,
    mint: kMint,
    background: background,
    backgroundDeep: deep,
    surface: surface,
    ink: ink,
    muted: muted,
    destructive: kDarkDestructive,
    onPrimary: onPrimary,
    outline: outline,
    custom: true,
  );
  final brightness = dark ? Brightness.dark : Brightness.light;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    extensions: <ThemeExtension<AppPalette>>[palette],
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      primary: accent,
      onPrimary: onPrimary,
      secondary: accent,
      onSecondary: onPrimary,
      tertiary: kMint,
      surface: surface,
      onSurface: ink,
      surfaceTint: accent,
      outline: outline,
    ),
    scaffoldBackgroundColor: background,
    canvasColor: surface,
    cardColor: surface,
    dividerColor: outline,
    hintColor: muted,
    textTheme: (dark
            ? Typography.material2021().black
            : Typography.material2021().white)
        .apply(bodyColor: ink, displayColor: ink),
    appBarTheme: AppBarTheme(
      backgroundColor: surface,
      foregroundColor: ink,
      elevation: 0,
      centerTitle: true,
    ),
    bottomNavigationBarTheme: BottomNavigationBarThemeData(
      selectedItemColor: accent,
      unselectedItemColor: muted,
      backgroundColor: surface,
      type: BottomNavigationBarType.fixed,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      titleTextStyle: TextStyle(
        color: ink,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
      contentTextStyle: TextStyle(color: ink, fontSize: 13),
    ),
  );
}
