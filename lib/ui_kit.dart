import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'compact_mode.dart';
import 'settings_history.dart';
import 'widgets.dart';

/// Taille minimale obligatoire pour toute cible tactile (Android / accessibilité).
const double kMinTouchTarget = 48.0;

/// Retour haptique discret, centralisé et désactivable par l'utilisateur.
class HapticSettings {
  HapticSettings._();

  static final ValueNotifier<bool> enabled = ValueNotifier<bool>(true);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    enabled.value = prefs.getBool('haptic_enabled') ?? true;
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    final prefs = await SharedPreferences.getInstance();
    const key = 'haptic_enabled';
    final old = prefs.getBool(key);
    await prefs.setBool(key, value);
    await settingsHistory.record(
      key: key,
      oldValue: old,
      newValue: value,
      source: 'retour haptique',
    );
  }

  static void tap() {
    if (enabled.value) {
      HapticFeedback.selectionClick();
    }
  }

  static void light() {
    if (enabled.value) {
      HapticFeedback.lightImpact();
    }
  }
}

/// Bouton-icône accessible : 48 dp, tooltip, Semantics, haptique.
class AccessibleIconButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final bool destructive;
  final String? tooltip;

  const AccessibleIconButton({
    super.key,
    required this.icon,
    required this.label,
    this.onPressed,
    this.color,
    this.destructive = false,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = destructive
        ? AppColors.destructive(context)
        : (color ?? AppColors.primary(context));
    final semanticLabel = tooltip ?? label;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel,
      child: IconButton(
        tooltip: semanticLabel,
        constraints: const BoxConstraints(
          minWidth: kMinTouchTarget,
          minHeight: kMinTouchTarget,
        ),
        padding: EdgeInsets.zero,
        iconSize: 22,
        color: resolved,
        onPressed: () {
          HapticSettings.tap();
          onPressed?.call();
        },
        icon: Icon(icon),
      ),
    );
  }
}

/// Bouton d'action accessible avec libellé, icône et cible tactile >= 48 dp.
class AccessibleButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool filled;
  final bool destructive;
  final bool busy;
  final String? tooltip;

  const AccessibleButton({
    super.key,
    required this.label,
    required this.icon,
    this.onPressed,
    this.filled = true,
    this.destructive = false,
    this.busy = false,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final semanticLabel = tooltip ?? label;
    final enabled = onPressed != null && !busy;
    final background = destructive
        ? AppColors.destructive(context)
        : (filled ? AppColors.primary(context) : AppColors.surface(context));
    final foreground = (destructive || filled)
        ? AppColors.onPrimary(context)
        : AppColors.primary(context);

    final lowInk = AppColors.lowInk(context);
    final highContrast = AppColors.highContrast(context);
    final metrics = compactMetrics(CompactModeScope.of(context));
    final radius = Radius.circular(AppColors.cornerRadius(context, 12));
    final style = filled || destructive
        ? ElevatedButton.styleFrom(
            backgroundColor: background,
            disabledBackgroundColor: lowInk
                ? background
                : background.withAlpha(80),
            disabledForegroundColor: foreground,
            foregroundColor: foreground,
            elevation: lowInk ? 0 : null,
            shadowColor: lowInk ? Colors.transparent : null,
            minimumSize: const Size(72, kMinTouchTarget),
            padding: EdgeInsets.symmetric(
              horizontal: metrics.buttonHorizontalPadding,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(radius),
            ),
          )
        : OutlinedButton.styleFrom(
            foregroundColor: foreground,
            side: BorderSide(
              color: lowInk
                  ? AppColors.outline(context)
                  : AppColors.primary(context).withAlpha(90),
              width: highContrast ? 2.5 : 1,
            ),
            minimumSize: const Size(72, kMinTouchTarget),
            padding: EdgeInsets.symmetric(
              horizontal: metrics.buttonHorizontalPadding,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(radius),
            ),
          );

    final Widget button = busy
        ? ElevatedButton(
            onPressed: null,
            style: style,
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: (filled || destructive)
                    ? AppColors.onPrimary(context)
                    : AppColors.primary(context),
              ),
            ),
          )
        : filled || destructive
        ? ElevatedButton.icon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon, size: metrics.iconSize),
            label: Text(label),
          )
        : OutlinedButton.icon(
            onPressed: onPressed,
            style: style,
            icon: Icon(icon, size: metrics.iconSize),
            label: Text(label),
          );

    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: Tooltip(
        message: semanticLabel,
        child: SizedBox(height: kMinTouchTarget, child: button),
      ),
    );
  }
}

/// Case à cocher accessible : hauteur confortable, libellé et taille explicites.
class AccessibleCheckboxTile extends StatelessWidget {
  final bool value;
  final ValueChanged<bool?>? onChanged;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color? iconColor;

  /// Action secondaire optionnelle (ex. épingler en favori), cible 48 dp.
  final Widget? action;

  const AccessibleCheckboxTile({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.iconColor,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final iconTint = iconColor ?? AppColors.sky(context);
    return Semantics(
      checked: value,
      enabled: onChanged != null,
      label: '$title. $subtitle',
      child: Tooltip(
        message: subtitle,
        child: CheckboxListTile(
          value: value,
          onChanged: (v) {
            HapticSettings.tap();
            onChanged?.call(v);
          },
          activeColor: AppColors.primary(context),
          checkColor: AppColors.onPrimary(context),
          side: AppColors.highContrast(context)
              ? const BorderSide(color: Colors.white, width: 2.5)
              : null,
          secondary: action == null
              ? Icon(icon, color: iconTint, size: 24)
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, color: iconTint, size: 24),
                    action!,
                  ],
                ),
          title: Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
          isThreeLine: true,
        ),
      ),
    );
  }
}

/// Interrupteur accessible (utilisé pour les réglages comme le haptique).
class AccessibleSwitchTile extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final String title;
  final String subtitle;
  final IconData icon;

  const AccessibleSwitchTile({
    super.key,
    required this.value,
    required this.onChanged,
    required this.title,
    required this.subtitle,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: value,
      label: '$title. $subtitle',
      child: Tooltip(
        message: subtitle,
        child: SwitchListTile(
          value: value,
          onChanged: (v) {
            HapticSettings.light();
            onChanged(v);
          },
          activeColor: AppColors.primary(context),
          secondary: Icon(icon, color: AppColors.primary(context), size: 24),
          title: Text(title, style: const TextStyle(fontSize: 13)),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 11)),
        ),
      ),
    );
  }
}
