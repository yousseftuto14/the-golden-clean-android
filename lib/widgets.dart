import 'dart:math';

import 'package:flutter/material.dart';

import 'clean_history.dart';
import 'compact_mode.dart';
import 'models.dart';

// Palette claire historique (inchangée).
const Color kPrimary = Color(0xFF9A6B00);
const Color kGold = Color(0xFFC9A227);
const Color kGoldLight = Color(0xFFF6E7B4);
const Color kSky = Color(0xFFD9A441);
const Color kMint = Color(0xFF5E9E86);
const Color kBackground = Color(0xFFFAF6EA);
const Color kBackgroundDeep = Color(0xFFF0E4C6);
const Color kInk = Color(0xFF3A2E10);

// Palette sombre dorée : fond chaud très foncé, surface plus claire,
// or clair pour les accents et texte ivoire (contraste préservé).
const Color kDarkBackground = Color(0xFF17120A);
const Color kDarkSurface = Color(0xFF241B0D);
const Color kDarkSurfaceSoft = Color(0xFF2E2312);
const Color kDarkGold = Color(0xFFE3BA55);
const Color kDarkMint = Color(0xFF8FBF9F);
const Color kDarkSky = Color(0xFFD9A441);
const Color kDarkText = Color(0xFFF6E7B4);
const Color kDarkMuted = Color(0xFFC2B18A);
const Color kDarkOutline = Color(0xFF5B4826);
const Color kDarkDestructive = Color(0xFFFF8A80);

// Palette « Bleu Nuit » : fond très bleu, panneaux légèrement plus clairs,
// bordures franches, texte clair, or et sauge conservés.
const Color kNightBackground = Color(0xFF0B1220);
const Color kNightSurface = Color(0xFF121E33);
const Color kNightOutline = Color(0xFF2A3B5C);
const Color kNightText = Color(0xFFEAF1FF);
const Color kNightSecondary = Color(0xFF9FB3D9);
const Color kNightGold = Color(0xFFE3BA55);
const Color kNightGoldLight = Color(0xFFF6E7B4);
const Color kNightMint = Color(0xFF5E9E86);

/// Palette sémantique fournie par le [Theme] courant. Trois thèmes coexistent
/// (clair, or/sombre, bleu nuit) : les couleurs sont donc résolues depuis le
/// thème et non depuis une simple bascule clair/sombre.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.primary,
    required this.gold,
    required this.goldLight,
    required this.sky,
    required this.mint,
    required this.background,
    required this.backgroundDeep,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.destructive,
    required this.onPrimary,
    required this.outline,
    this.lowInk = false,
    this.custom = false,
    this.highContrast = false,
  });

  final Color primary;
  final Color gold;
  final Color goldLight;
  final Color sky;
  final Color mint;
  final Color background;
  final Color backgroundDeep;
  final Color surface;
  final Color ink;
  final Color muted;
  final Color destructive;
  final Color onPrimary;
  final Color outline;

  /// Mode faible encre, porté par le thème (voir `applyLowInk`).
  final bool lowInk;

  /// Vrai uniquement pour le 4e thème (couleurs choisies par l'utilisateur).
  final bool custom;

  /// Palette « Very High Contrast » : bordures et fonds renforcés, indépendante
  /// des quatre modes de thème (elle les surcharge sans les supprimer).
  final bool highContrast;

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? lightPalette;

  @override
  AppPalette copyWith({
    Color? primary,
    Color? gold,
    Color? goldLight,
    Color? sky,
    Color? mint,
    Color? background,
    Color? backgroundDeep,
    Color? surface,
    Color? ink,
    Color? muted,
    Color? destructive,
    Color? onPrimary,
    Color? outline,
    bool? lowInk,
    bool? custom,
    bool? highContrast,
  }) {
    return AppPalette(
      primary: primary ?? this.primary,
      gold: gold ?? this.gold,
      goldLight: goldLight ?? this.goldLight,
      sky: sky ?? this.sky,
      mint: mint ?? this.mint,
      background: background ?? this.background,
      backgroundDeep: backgroundDeep ?? this.backgroundDeep,
      surface: surface ?? this.surface,
      ink: ink ?? this.ink,
      muted: muted ?? this.muted,
      destructive: destructive ?? this.destructive,
      onPrimary: onPrimary ?? this.onPrimary,
      outline: outline ?? this.outline,
      lowInk: lowInk ?? this.lowInk,
      custom: custom ?? this.custom,
      highContrast: highContrast ?? this.highContrast,
    );
  }

  /// Les palettes sont discrètes : pas d'interpolation de couleurs pendant
  /// les transitions de thème.
  @override
  AppPalette lerp(AppPalette? other, double t) {
    if (other is! AppPalette || t < 0.5) return this;
    return other;
  }
}

const AppPalette lightPalette = AppPalette(
  primary: kPrimary,
  gold: kGold,
  goldLight: kGoldLight,
  sky: kSky,
  mint: kMint,
  background: kBackground,
  backgroundDeep: kBackgroundDeep,
  surface: Colors.white,
  ink: kInk,
  muted: Colors.black54,
  destructive: Color(0xFFD81B60),
  onPrimary: Colors.white,
  outline: Color(0xFFE8DDBF),
  lowInk: false,
);

const AppPalette darkPalette = AppPalette(
  primary: kDarkGold,
  gold: kDarkGold,
  goldLight: kDarkText,
  sky: kDarkSky,
  mint: kDarkMint,
  background: kDarkBackground,
  backgroundDeep: kDarkSurfaceSoft,
  surface: kDarkSurface,
  ink: kDarkText,
  muted: kDarkMuted,
  destructive: kDarkDestructive,
  onPrimary: kDarkBackground,
  outline: kDarkOutline,
  lowInk: false,
);

const AppPalette nightPalette = AppPalette(
  primary: kNightGold,
  gold: kNightGold,
  goldLight: kNightGoldLight,
  sky: kNightSecondary,
  mint: kNightMint,
  background: kNightBackground,
  backgroundDeep: kNightSurface,
  surface: kNightSurface,
  ink: kNightText,
  muted: kNightSecondary,
  destructive: Color(0xFFFF9A8A),
  onPrimary: kNightBackground,
  outline: kNightOutline,
  lowInk: false,
);

/// Palette « Very High Contrast » (WCAG AAA visuel) : fond noir, texte blanc,
/// accents jaune vif, bordures blanches. Aucune transition de couleur floue.
const AppPalette highContrastPalette = AppPalette(
  primary: Color(0xFFFFE600),
  gold: Color(0xFFFFE600),
  goldLight: Colors.white,
  sky: Color(0xFF66E0FF),
  mint: Color(0xFF66FFB2),
  background: Colors.black,
  backgroundDeep: Color(0xFF101010),
  surface: Color(0xFF0A0A0A),
  ink: Colors.white,
  muted: Color(0xFFE0E0E0),
  destructive: Color(0xFFFF8080),
  onPrimary: Colors.black,
  outline: Colors.white,
  lowInk: true,
  highContrast: true,
);

/// Couleurs sémantiques résolues depuis le [Theme] courant.
/// Le mode clair reste le défaut ; les deux modes sombres sont choisis dans À propos.
class AppColors {
  const AppColors._();

  static bool dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color primary(BuildContext context) => AppPalette.of(context).primary;

  static Color gold(BuildContext context) => AppPalette.of(context).gold;

  static Color goldLight(BuildContext context) =>
      AppPalette.of(context).goldLight;

  static Color sky(BuildContext context) => AppPalette.of(context).sky;

  static Color mint(BuildContext context) => AppPalette.of(context).mint;

  static Color background(BuildContext context) =>
      AppPalette.of(context).background;

  static Color backgroundDeep(BuildContext context) =>
      AppPalette.of(context).backgroundDeep;

  static Color surface(BuildContext context) => AppPalette.of(context).surface;

  static Color ink(BuildContext context) => AppPalette.of(context).ink;

  static Color muted(BuildContext context) => AppPalette.of(context).muted;

  static Color destructive(BuildContext context) =>
      AppPalette.of(context).destructive;

  /// Bordure des panneaux, adaptée au thème (Bleu Nuit : #2A3B5C).
  static Color outline(BuildContext context) => AppPalette.of(context).outline;

  /// Couleur de premier plan sur un bouton plein (or).
  static Color onPrimary(BuildContext context) =>
      AppPalette.of(context).onPrimary;

  /// Vrai quand le mode faible encre est actif (porté par le thème courant).
  static bool lowInk(BuildContext context) => AppPalette.of(context).lowInk;

  /// Vrai quand la palette Very High Contrast est active.
  static bool highContrast(BuildContext context) =>
      AppPalette.of(context).highContrast;

  /// Vrai quand le thème personnalisé est actif.
  static bool isCustom(BuildContext context) => AppPalette.of(context).custom;

  /// Rayon réduit en mode faible encre : bordures plus franches et moins de
  /// surfaces arrondies, sans changer la structure des écrans.
  static double cornerRadius(BuildContext context, double normal) =>
      lowInk(context) ? (normal / 2).clamp(6.0, 12.0) : normal;
}

/// En-tête de marque : dégradé en mode normal, fond uni + bordure plate en
/// mode faible encre. La couleur unie reste [kPrimary] pour préserver le
/// contraste du texte blanc dans les trois thèmes.
BoxDecoration brandDecoration(BuildContext context) {
  // Les trois thèmes historiques gardent exactement leurs couleurs ; seul le
  // thème personnalisé lit l'accent choisi via AppColors.
  final custom = AppColors.isCustom(context);
  final highContrast = AppColors.highContrast(context);
  final solid = highContrast
      ? Colors.black
      : (custom ? AppColors.primary(context) : kPrimary);
  if (AppColors.lowInk(context)) {
    return BoxDecoration(
      color: solid,
      borderRadius: BorderRadius.all(
        Radius.circular(AppColors.cornerRadius(context, 22)),
      ),
      border: Border.all(
        color: AppColors.outline(context),
        width: highContrast ? 2.5 : 1,
      ),
    );
  }
  return BoxDecoration(
    gradient: custom
        ? LinearGradient(
            colors: [
              solid,
              Color.lerp(solid, AppColors.ink(context), 0.25) ?? solid,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          )
        : const LinearGradient(
            colors: [kPrimary, kSky],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
    borderRadius: const BorderRadius.all(Radius.circular(22)),
  );
}

class SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const SectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final lowInk = AppColors.lowInk(context);
    final metrics = compactMetrics(CompactModeScope.of(context));
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        border: Border.all(
          color: AppColors.outline(context),
          width: AppColors.highContrast(context) ? 2.5 : (lowInk ? 1.5 : 1.0),
        ),
        borderRadius: BorderRadius.circular(
          AppColors.cornerRadius(context, 20),
        ),
        boxShadow: lowInk
            ? const <BoxShadow>[]
            : <BoxShadow>[
                BoxShadow(
                  color: AppColors.primary(context).withAlpha(18),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: Padding(
        padding: padding ?? EdgeInsets.all(metrics.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: EdgeInsets.all(metrics.iconBoxPadding),
                  decoration: BoxDecoration(
                    color: AppColors.backgroundDeep(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    color: AppColors.primary(context),
                    size: metrics.iconSize,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: AppColors.ink(context),
                      fontSize: metrics.titleFontSize,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: metrics.cardGap),
            // Fournit un ancêtre Material aux ListTile/SwitchListTile : sans
            // lui, Flutter signale que les effets d'encre sont masqués par le
            // DecoratedBox de la carte.
            Material(type: MaterialType.transparency, child: child),
          ],
        ),
      ),
    );
  }
}

class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final String? subtitle;

  const StatTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final lowInk = AppColors.lowInk(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: lowInk ? AppColors.backgroundDeep(context) : color.withAlpha(22),
        border: lowInk ? Border.all(color: AppColors.outline(context)) : null,
        borderRadius: BorderRadius.circular(
          AppColors.cornerRadius(context, 16),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 10),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          Text(
            label,
            style: TextStyle(color: AppColors.ink(context), fontSize: 12),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                subtitle!,
                style: TextStyle(color: AppColors.muted(context), fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }
}

class MetricBar extends StatelessWidget {
  final String label;
  final double percent;
  final Color color;
  final String trailing;

  const MetricBar({
    super.key,
    required this.label,
    required this.percent,
    required this.color,
    required this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final p = percent.clamp(0.0, 100.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: TextStyle(color: AppColors.ink(context), fontSize: 13),
              ),
              Text(
                trailing,
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(
              value: p / 100,
              minHeight: 10,
              backgroundColor: AppColors.backgroundDeep(context),
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ],
      ),
    );
  }
}

class Sparkline extends StatelessWidget {
  final List<double> values;
  final Color color;
  final double height;

  const Sparkline({
    super.key,
    required this.values,
    required this.color,
    this.height = 70,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: CustomPaint(
        painter: _SparkPainter(
          values: values,
          color: color,
          lowInk: AppColors.lowInk(context),
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// Barres réelles d'espace libéré : une barre par nettoyage enregistré.
/// Aucune valeur n'est calculée ni inventée ici : [values] provient uniquement
/// des `freedBytes` renvoyés par `StatsService.cleanSelected`.
class FreedBars extends StatelessWidget {
  final List<double> values;
  final Color color;
  final double height;

  const FreedBars({
    super.key,
    required this.values,
    required this.color,
    this.height = 110,
  });

  @override
  Widget build(BuildContext context) {
    final total = values.fold<double>(0, (sum, value) => sum + value);
    final label =
        'Historique des nettoyages : ${values.length} nettoyage(s), '
        '${formatBytes(total.round())} libérés au total';
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        child: SizedBox(
          height: height,
          child: CustomPaint(
            painter: _FreedBarsPainter(
              values: values,
              color: color,
              lowInk: AppColors.lowInk(context),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

/// Barres réelles par jour sur 30 journées calendaires.
/// Un jour sans nettoyage est une barre à zéro : aucune valeur n'est inventée.
class DailyFreedBars extends StatelessWidget {
  final List<DailyFreed> days;
  final Color color;
  final double height;

  const DailyFreedBars({
    super.key,
    required this.days,
    required this.color,
    this.height = 110,
  });

  @override
  Widget build(BuildContext context) {
    final active = days.where((d) => !d.isEmpty).length;
    final cleanings = days.fold<int>(0, (sum, d) => sum + d.cleanCount);
    final total = days.fold<int>(0, (sum, d) => sum + d.freedBytes);
    final label =
        '30 derniers jours : $active jour(s) avec nettoyage, '
        '$cleanings nettoyage(s), ${formatBytes(total)} libérés au total';
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: height,
              child: CustomPaint(
                painter: _FreedBarsPainter(
                  values: days.map((d) => d.freedBytes.toDouble()).toList(),
                  color: color,
                  lowInk: AppColors.lowInk(context),
                ),
                child: const SizedBox.expand(),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'J-29',
                  style: TextStyle(
                    fontSize: 10,
                    color: AppColors.muted(context),
                  ),
                ),
                Text(
                  'Aujourd’hui',
                  style: TextStyle(
                    fontSize: 10,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Barres horaires réelles : une barre par heure locale sur 24 heures.
/// Aucune heure n'est inventée : les valeurs viennent des horodatages des
/// nettoyages enregistrés dans l'historique local.
class HourlyFreedBars extends StatelessWidget {
  final List<HourlyFreed> hours;
  final Color color;
  final double height;

  const HourlyFreedBars({
    super.key,
    required this.hours,
    required this.color,
    this.height = 110,
  });

  @override
  Widget build(BuildContext context) {
    final active = hours.where((h) => !h.isEmpty).length;
    final cleanings = hours.fold<int>(0, (sum, h) => sum + h.cleanCount);
    final total = hours.fold<int>(0, (sum, h) => sum + h.freedBytes);
    final label =
        '24 heures : $active heure(s) avec nettoyage, '
        '$cleanings nettoyage(s), ${formatBytes(total)} libérés au total';
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: height,
              child: CustomPaint(
                painter: _FreedBarsPainter(
                  values: hours.map((h) => h.freedBytes.toDouble()).toList(),
                  color: color,
                  lowInk: AppColors.lowInk(context),
                ),
                child: const SizedBox.expand(),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '00 h',
                  style: TextStyle(
                    fontSize: 10,
                    color: AppColors.muted(context),
                  ),
                ),
                Text(
                  '12 h',
                  style: TextStyle(
                    fontSize: 10,
                    color: AppColors.muted(context),
                  ),
                ),
                Text(
                  '23 h',
                  style: TextStyle(
                    fontSize: 10,
                    color: AppColors.muted(context),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FreedBarsPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final bool lowInk;

  const _FreedBarsPainter({
    required this.values,
    required this.color,
    this.lowInk = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxValue = values.reduce(max);
    if (maxValue <= 0) return;

    const gap = 6.0;
    final barWidth = max(
      2.0,
      (size.width - gap * (values.length - 1)) / values.length,
    );
    final baseline = size.height;
    canvas.drawLine(
      Offset(0, baseline - 0.5),
      Offset(size.width, baseline - 0.5),
      Paint()
        ..color = color.withAlpha(lowInk ? 255 : 60)
        ..strokeWidth = 1,
    );
    for (var i = 0; i < values.length; i++) {
      final barHeight = (values[i] / maxValue) * (size.height - 16);
      final x = i * (barWidth + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, baseline - barHeight, barWidth, barHeight),
          Radius.circular(lowInk ? 1 : 4),
        ),
        Paint()
          ..color = color.withAlpha(
            lowInk ? 255 : (i == values.length - 1 ? 255 : 170),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FreedBarsPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.color != color ||
      oldDelegate.lowInk != lowInk;
}

class _SparkPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final bool lowInk;

  const _SparkPainter({
    required this.values,
    required this.color,
    this.lowInk = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxValue = values.reduce(max).clamp(1.0, 100.0);
    final step = size.width / max(values.length - 1, 1);
    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(
          i * step,
          size.height - (values[i] / maxValue) * size.height * 0.9,
        ),
    ];
    if (!lowInk) {
      final fill = Path()
        ..moveTo(0, size.height)
        ..lineTo(points.first.dx, points.first.dy);
      for (final p in points.skip(1)) {
        fill.lineTo(p.dx, p.dy);
      }
      fill
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(fill, Paint()..color = color.withAlpha(40));
    }
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.color != color ||
      oldDelegate.lowInk != lowInk;
}
