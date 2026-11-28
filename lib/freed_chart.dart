import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'clean_history.dart';
import 'i18n.dart';
import 'models.dart';
import 'widgets.dart';

/// Camembert dessiné en Dart pur (CustomPainter), sans dépendance graphique.
/// Les parts proviennent exclusivement des octets réellement mesurés par
/// `StatsService.cleanSelected` et conservés dans `CleanHistory`.
class FreedPieChart extends StatelessWidget {
  final List<CategoryFreed> slices;
  final Color accent;
  final double diameter;
  final bool highContrast;

  const FreedPieChart({
    super.key,
    required this.slices,
    required this.accent,
    this.diameter = 190,
    this.highContrast = false,
  });

  static Color sliceColor(Color accent, int index, bool highContrast) {
    final hsv = HSVColor.fromColor(accent);
    final hue = (hsv.hue + index * 47.0) % 360;
    return HSVColor.fromAHSV(
      1,
      hue,
      math.max(0.55, hsv.saturation),
      highContrast ? 0.95 : math.min(0.92, hsv.value + 0.08),
    ).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final total = slices.fold<int>(0, (sum, slice) => sum + slice.bytes);
    if (total <= 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          tr('Aucun nettoyage pour le moment'),
          style: TextStyle(fontSize: 13, color: AppColors.muted(context)),
        ),
      );
    }

    final semantic = slices
        .map(
          (s) =>
              '${s.label} : ${formatBytes(s.bytes)} '
              '(${(s.bytes * 100 / total).toStringAsFixed(1)} %)',
        )
        .join(' · ');
    return Semantics(
      label: '${tr('Camembert des octets libérés')} : $semantic',
      child: Tooltip(
        message: semantic,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: SizedBox(
                width: diameter,
                height: diameter,
                child: CustomPaint(
                  painter: _PiePainter(
                    slices: slices,
                    total: total,
                    accent: accent,
                    highContrast: highContrast,
                  ),
                  child: Center(
                    child: Text(
                      formatBytes(total),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink(context),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < slices.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: sliceColor(accent, i, highContrast),
                        border: Border.all(
                          color: AppColors.outline(context),
                          width: 1,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        slices[i].label,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.ink(context),
                        ),
                      ),
                    ),
                    Text(
                      '${formatBytes(slices[i].bytes)} · '
                      '${(slices[i].bytes * 100 / total).toStringAsFixed(1)} %',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink(context),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PiePainter extends CustomPainter {
  final List<CategoryFreed> slices;
  final int total;
  final Color accent;
  final bool highContrast;

  const _PiePainter({
    required this.slices,
    required this.total,
    required this.accent,
    required this.highContrast,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, 0, size.width, size.height);
    final stroke = size.width * (highContrast ? 0.30 : 0.26);
    final inner = rect.deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    var start = -math.pi / 2;
    for (var i = 0; i < slices.length; i++) {
      final sweep = slices[i].bytes * math.pi * 2 / total;
      final paint = base..color = FreedPieChart.sliceColor(accent, i, highContrast);
      canvas.drawArc(inner, start, sweep, false, paint);
      // Séparateur franc : utile aussi en contraste élevé.
      final end = start + sweep;
      final radius = inner.width / 2;
      final center = inner.center;
      canvas.drawLine(
        center,
        center + Offset(radius * math.cos(end), radius * math.sin(end)),
        Paint()
          ..color = highContrast ? Colors.black : Colors.white.withAlpha(180)
          ..strokeWidth = highContrast ? 2.5 : 1.2,
      );
      start = end;
    }
  }

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) =>
      oldDelegate.slices != slices ||
      oldDelegate.total != total ||
      oldDelegate.accent != accent ||
      oldDelegate.highContrast != highContrast;
}
