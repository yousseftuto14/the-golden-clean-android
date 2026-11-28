import 'dart:math';

import 'package:flutter/material.dart';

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

/// Couleurs sémantiques résolues depuis le [Theme] courant.
/// Le mode clair reste le défaut ; le mode sombre est choisi dans À propos.
class AppColors {
  const AppColors._();

  static bool dark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color primary(BuildContext context) =>
      dark(context) ? kDarkGold : kPrimary;

  static Color gold(BuildContext context) =>
      dark(context) ? kDarkGold : kGold;

  static Color goldLight(BuildContext context) =>
      dark(context) ? kDarkText : kGoldLight;

  static Color sky(BuildContext context) => dark(context) ? kDarkSky : kSky;

  static Color mint(BuildContext context) => dark(context) ? kDarkMint : kMint;

  static Color background(BuildContext context) =>
      dark(context) ? kDarkBackground : kBackground;

  static Color backgroundDeep(BuildContext context) =>
      dark(context) ? kDarkSurfaceSoft : kBackgroundDeep;

  static Color surface(BuildContext context) =>
      dark(context) ? kDarkSurface : Colors.white;

  static Color ink(BuildContext context) => dark(context) ? kDarkText : kInk;

  static Color muted(BuildContext context) =>
      dark(context) ? kDarkMuted : Colors.black54;

  static Color destructive(BuildContext context) =>
      dark(context) ? kDarkDestructive : const Color(0xFFD81B60);

  /// Couleur de premier plan sur un bouton plein (or).
  static Color onPrimary(BuildContext context) =>
      dark(context) ? kDarkBackground : Colors.white;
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
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: AppColors.surface(context),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary(context).withAlpha(18),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.backgroundDeep(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: AppColors.primary(context), size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      color: AppColors.ink(context),
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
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
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withAlpha(22),
        borderRadius: BorderRadius.circular(16),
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
        painter: _SparkPainter(values: values, color: color),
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
    final label = 'Historique des nettoyages : ${values.length} nettoyage(s), '
        '${formatBytes(total.round())} libérés au total';
    return Semantics(
      label: label,
      child: Tooltip(
        message: label,
        child: SizedBox(
          height: height,
          child: CustomPaint(
            painter: _FreedBarsPainter(values: values, color: color),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _FreedBarsPainter extends CustomPainter {
  final List<double> values;
  final Color color;

  const _FreedBarsPainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxValue = values.reduce(max);
    if (maxValue <= 0) return;

    const gap = 6.0;
    final barWidth =
        max(2.0, (size.width - gap * (values.length - 1)) / values.length);
    final baseline = size.height;
    canvas.drawLine(
      Offset(0, baseline - 0.5),
      Offset(size.width, baseline - 0.5),
      Paint()
        ..color = color.withAlpha(60)
        ..strokeWidth = 1,
    );
    for (var i = 0; i < values.length; i++) {
      final barHeight = (values[i] / maxValue) * (size.height - 16);
      final x = i * (barWidth + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, baseline - barHeight, barWidth, barHeight),
          const Radius.circular(4),
        ),
        Paint()..color = color.withAlpha(i == values.length - 1 ? 255 : 170),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FreedBarsPainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}

class _SparkPainter extends CustomPainter {
  final List<double> values;
  final Color color;

  const _SparkPainter({required this.values, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxValue = values.reduce(max).clamp(1.0, 100.0);
    final step = size.width / max(values.length - 1, 1);
    final points = <Offset>[
      for (var i = 0; i < values.length; i++)
        Offset(i * step, size.height - (values[i] / maxValue) * size.height * 0.9),
    ];
    final fill = Path()
      ..moveTo(0, size.height)
      ..lineTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      fill.lineTo(p.dx, p.dy);
    }
    fill
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()..color = color.withAlpha(40),
    );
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
      oldDelegate.values != values || oldDelegate.color != color;
}
