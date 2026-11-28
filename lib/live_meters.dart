import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'widgets.dart';

/// Icône batterie redessinée : contour net, remplissage réel, éclair discret en
/// charge. Aucune police d'icône, aucun asset, aucun décalage de baseline.
class BatteryGlyph extends StatelessWidget {
  final double percent;
  final bool charging;
  final Color color;
  final double size;

  const BatteryGlyph({
    super.key,
    required this.percent,
    required this.charging,
    required this.color,
    this.size = 24,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: percent < 0
          ? 'Batterie non disponible'
          : 'Batterie ${percent.toStringAsFixed(0)} %${charging ? ', en charge' : ''}',
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _BatteryPainter(
            percent: percent,
            charging: charging,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _BatteryPainter extends CustomPainter {
  final double percent;
  final bool charging;
  final Color color;

  const _BatteryPainter({
    required this.percent,
    required this.charging,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = math.max(1.5, size.width * 0.075);
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(stroke, size.height * 0.18, size.width - stroke * 3.2, size.height * 0.64),
      Radius.circular(size.width * 0.12),
    );
    final outlinePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color;
    canvas.drawRRect(body, outlinePaint);

    // Borne positive.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          size.width - stroke * 2.2,
          size.height * 0.38,
          stroke * 1.6,
          size.height * 0.24,
        ),
        Radius.circular(stroke * 0.5),
      ),
      Paint()..color = color,
    );

    if (percent < 0) return;
    final level = (percent / 100).clamp(0.0, 1.0);
    if (level <= 0) return;
    final inner = body.deflate(stroke * 1.3);
    final fillWidth = inner.width * level;
    canvas.clipRRect(body);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(inner.left, inner.top, fillWidth, inner.height),
        Radius.circular(size.width * 0.07),
      ),
      Paint()..color = color,
    );
    if (charging) {
      final bolt = Path()
        ..moveTo(size.width * 0.52, size.height * 0.2)
        ..lineTo(size.width * 0.38, size.height * 0.53)
        ..lineTo(size.width * 0.5, size.height * 0.53)
        ..lineTo(size.width * 0.44, size.height * 0.82)
        ..lineTo(size.width * 0.66, size.height * 0.46)
        ..lineTo(size.width * 0.53, size.height * 0.46)
        ..close();
      canvas.drawPath(
        bolt,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BatteryPainter old) =>
      old.percent != percent || old.charging != charging || old.color != color;
}

/// Tuile batterie avec glyphe dessiné, hauteur identique aux autres tuiles.
class BatteryStatTile extends StatelessWidget {
  final double percent;
  final bool charging;
  final Color color;

  const BatteryStatTile({
    super.key,
    required this.percent,
    required this.charging,
    required this.color,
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
          BatteryGlyph(
            percent: percent,
            charging: charging,
            color: color,
          ),
          const SizedBox(height: 10),
          Text(
            percent < 0 ? '—' : '${percent.toStringAsFixed(0)} %',
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Text(
            'Batterie',
            style: TextStyle(fontSize: 12),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              charging ? 'En charge' : 'Sur batterie',
              style: TextStyle(
                color: AppColors.muted(context),
                fontSize: 10,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Jauge circulaire à hauteur fixe : CPU et RAM en direct, sans texte qui
/// déplace la ligne suivante.
class LiveGauge extends StatelessWidget {
  final String label;
  final double percent;
  final String detail;
  final Color color;
  final Color backgroundColor;
  final double size;

  const LiveGauge({
    super.key,
    required this.label,
    required this.percent,
    required this.detail,
    required this.color,
    required this.backgroundColor,
    this.size = 96,
  });

  @override
  Widget build(BuildContext context) {
    final value = percent.clamp(0.0, 100.0);
    return Semantics(
      label: '$label ${value.toStringAsFixed(0)} pour cent, $detail',
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              painter: _GaugePainter(
                percent: value,
                color: color,
                backgroundColor: backgroundColor,
              ),
              child: const SizedBox.expand(),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${value.toStringAsFixed(0)} %',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink(context),
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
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

class _GaugePainter extends CustomPainter {
  final double percent;
  final Color color;
  final Color backgroundColor;

  const _GaugePainter({
    required this.percent,
    required this.color,
    required this.backgroundColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(8, 8, size.width - 16, size.height - 16);
    final background = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..color = backgroundColor;
    canvas.drawArc(rect, 0, math.pi * 2, false, background);
    final foreground = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * (percent / 100),
      false,
      foreground,
    );
  }

  @override
  bool shouldRepaint(covariant _GaugePainter old) =>
      old.percent != percent ||
      old.color != color ||
      old.backgroundColor != backgroundColor;
}
