import 'package:flutter/material.dart';

import 'clean_history.dart';
import 'clean_profiles.dart';
import 'config.dart';
import 'models.dart';
import 'permissions.dart';
import 'services.dart';
import 'theme.dart';
import 'widgets.dart';

/// Couleurs du thème courant, converties en hexadécimal pour un document
/// autonome (aucune image, aucune feuille de style externe, aucun réseau).
@immutable
class HtmlReportTheme {
  final String name;
  final String background;
  final String surface;
  final String ink;
  final String muted;
  final String primary;
  final String outline;

  const HtmlReportTheme({
    required this.name,
    required this.background,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.primary,
    required this.outline,
  });

  static String _hex(Color color) =>
      '#${(color.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  /// Lit exactement le thème appliqué par `main.dart` : les quatre modes sont
  /// couverts, sans valeur inventée.
  factory HtmlReportTheme.current() {
    final mode = ThemeSettings.mode.value;
    final lowInk = LowInkSettings.enabled.value;
    final AppPalette palette;
    final String name;
    switch (mode) {
      case ThemeSettings.modeLight:
        palette = lightPalette;
        name = 'Clair';
        break;
      case ThemeSettings.modeDarkGold:
        palette = darkPalette;
        name = 'Or / sombre';
        break;
      case ThemeSettings.modeNightBlue:
        palette = nightPalette;
        name = 'Bleu nuit';
        break;
      default:
        final chosen = CustomThemeSettings.colors.value;
        final background = chosen.background;
        final accent = chosen.accent;
        final dark = _isDark(background);
        final mixTarget = dark ? Colors.white : Colors.black;
        final surface = Color.lerp(background, mixTarget, dark ? 0.07 : 0.04)!;
        final outline = Color.lerp(background, accent, 0.35)!;
        palette = AppPalette(
          primary: accent,
          gold: accent,
          goldLight: chosen.text,
          sky: accent,
          mint: kMint,
          background: background,
          backgroundDeep:
              Color.lerp(background, mixTarget, dark ? 0.12 : 0.08)!,
          surface: surface,
          ink: chosen.text,
          muted: chosen.text.withAlpha(190),
          destructive: kDarkDestructive,
          onPrimary: _isDark(accent)
              ? const Color(0xFFFFFFFF)
              : const Color(0xFF1A1408),
          outline: outline,
          custom: true,
        );
        name = 'Personnalisé';
        break;
    }
    final suffix = lowInk ? ' · faible encre' : '';
    return HtmlReportTheme(
      name: '$name$suffix',
      background: _hex(palette.background),
      surface: _hex(palette.surface),
      ink: _hex(palette.ink),
      muted: _hex(palette.muted),
      primary: _hex(palette.primary),
      outline: _hex(palette.outline),
    );
  }

  static bool _isDark(Color color) {
    final luminance =
        0.299 * color.red + 0.587 * color.green + 0.114 * color.blue;
    return luminance < 128;
  }
}

/// Génère un rapport HTML autonome à partir des seules données présentes sur
/// l'appareil. Toute valeur injectée est échappée avant insertion.
class HtmlReport {
  HtmlReport._();

  static String escape(Object? value) {
    final text = value?.toString() ?? '';
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  static String _row(String label, Object? value) =>
      '<tr><th>${escape(label)}</th><td>${escape(value)}</td></tr>';

  static String _section(String title, String body) =>
      '<section><h2>${escape(title)}</h2>$body</section>';

  static String _state(String state) => switch (state) {
        'granted' => 'Accordée',
        'denied' => 'Non accordée',
        _ => 'Non applicable sur cet appareil',
      };

  static Future<String> build() async {
    // Lectures uniquement : aucun nettoyage, aucune écriture de préférences.
    final stats = await StatsService.getStats();
    final permissions = await PermissionService.getPermissionStatuses();
    final profiles = await CleanProfiles.loadProfiles();
    final days = cleanHistory.last30Days();
    final theme = HtmlReportTheme.current();
    final generatedAt = DateTime.now().toIso8601String();

    final statsRows = StringBuffer()
      ..write(_row('Version de l’application', AppConfig.version))
      ..write(_row('Version rapportée par Android', stats.versionName))
      ..write(_row('Paquet', stats.packageName))
      ..write(_row('CPU utilisé', '${stats.cpuPercent.toStringAsFixed(1)} %'))
      ..write(_row('Mémoire utilisée', formatBytes(stats.usedMemory)))
      ..write(_row('Mémoire totale', formatBytes(stats.totalMemory)))
      ..write(_row('Stockage libre', formatBytes(stats.freeStorage)))
      ..write(_row('Stockage total', formatBytes(stats.totalStorage)))
      ..write(_row('Réseau reçu', formatBytes(stats.rxBytes)))
      ..write(_row('Réseau émis', formatBytes(stats.txBytes)))
      ..write(_row('Batterie', stats.batteryPercent < 0
          ? 'Non disponible'
          : '${stats.batteryPercent.toStringAsFixed(0)} %'
              '${stats.isCharging ? ' · en charge' : ''}'));

    final activeDays = days.where((d) => !d.isEmpty).toList();
    final historyBuffer = StringBuffer()
      ..write('<p>${activeDays.length} jour(s) avec nettoyage sur 30, '
          '${cleanHistory.cleanCountLast30Days} nettoyage(s), '
          '${formatBytes(cleanHistory.totalFreedBytesLast30Days)} libérés.</p>');
    if (activeDays.isEmpty) {
      historyBuffer.write('<p>Aucun nettoyage enregistré sur cette période.</p>');
    } else {
      historyBuffer
        ..write('<table><thead><tr><th>Jour</th><th>Libéré</th>'
            '<th>Nettoyages</th><th>Fichiers</th></tr></thead><tbody>')
        ..write(activeDays
            .map(
              (d) => '<tr><td>${escape(d.day.toIso8601String().substring(0, 10))}</td>'
                  '<td>${escape(formatBytes(d.freedBytes))}</td>'
                  '<td>${d.cleanCount}</td><td>${d.deletedFiles}</td></tr>',
            )
            .join())
        ..write('</tbody></table>');
    }

    final profileBuffer = StringBuffer();
    if (profiles.isEmpty) {
      profileBuffer.write('<p>Aucun profil enregistré.</p>');
    } else {
      profileBuffer
        ..write('<table><thead><tr><th>Profil</th><th>Catégories</th></tr>'
            '</thead><tbody>')
        ..write(profiles
            .map(
              (p) => '<tr><td>${escape(p.name)}</td>'
                  '<td>${escape(p.ids.join(', '))}</td></tr>',
            )
            .join())
        ..write('</tbody></table>');
    }

    final permissionBuffer = StringBuffer()
      ..write('<table><thead><tr><th>Autorisation</th><th>État réel</th>'
          '</tr></thead><tbody>')
      ..write(_row('Android SDK', permissions.sdk))
      ..write(_row('Notifications', _state(permissions.notifications)))
      ..write(_row('Tous les fichiers', _state(permissions.allFiles)))
      ..write(_row('Stockage (ancien modèle)', _state(permissions.legacyStorage)))
      ..write(_row('Installer des APK inconnus',
          _state(permissions.installUnknown)))
      ..write('</tbody></table>')
      ..write('<p>Aucune autorisation dangereuse n’est demandée '
          'automatiquement. L’installation d’un APK reste soumise à la '
          'confirmation d’Android.</p>');

    const limits = '<ul>'
        '<li>Pas de root : aucun accès à /data ni au /cache système.</li>'
        '<li>Aucun processus tiers n’est fermé : leur mémoire est seulement lue.</li>'
        '<li>Aucune installation silencieuse : confirmation Android obligatoire.</li>'
        '<li>Whitelist stricte et choix explicite des catégories avant suppression.</li>'
        '<li>Journal honnête de chaque action, conservé sur l’appareil.</li>'
        '<li>Aucune télémétrie : seul GitHub Releases est contacté pour les mises à jour.</li>'
        '</ul>';

    final themeCss = '<style>'
        ':root{color-scheme:${_isDarkHex(theme.background) ? 'dark' : 'light'}}'
        'body{margin:0;padding:24px;background:${theme.background};'
        'color:${theme.ink};font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;line-height:1.5}'
        'main{max-width:920px;margin:0 auto}'
        'header{border-bottom:3px solid ${theme.primary};padding-bottom:12px;margin-bottom:20px}'
        'h1{margin:0;font-size:26px}h2{font-size:17px;margin:0 0 10px;color:${theme.primary}}'
        'section{background:${theme.surface};border:1px solid ${theme.outline};'
        'border-radius:14px;padding:16px;margin-bottom:16px}'
        'table{width:100%;border-collapse:collapse;font-size:13px}'
        'th,td{text-align:left;padding:7px 8px;border-bottom:1px solid ${theme.outline};vertical-align:top}'
        'th{color:${theme.muted};font-weight:600;width:38%}'
        'thead th{color:${theme.primary};width:auto}'
        'p,li{font-size:13px}ul{padding-left:20px;margin:0}'
        'footer{color:${theme.muted};font-size:11px;text-align:center;padding:8px 0 20px}'
        '</style>';

    final buffer = StringBuffer()
      ..write('<!doctype html><html lang="fr"><head><meta charset="utf-8">')
      ..write('<meta name="viewport" content="width=device-width,initial-scale=1">')
      ..write('<title>Rapport The Golden Clean · v${escape(AppConfig.version)}</title>')
      ..write(themeCss)
      ..write('</head><body><main><header><h1>The Golden Clean</h1>')
      ..write('<p>Rapport local · version ${escape(AppConfig.version)} · '
          'thème ${escape(theme.name)} · généré le ${escape(generatedAt)}</p>')
      ..write('</header>')
      ..write(_section('État de l’appareil', '<table>$statsRows</table>'))
      ..write(_section('Historique des 30 derniers jours', historyBuffer.toString()))
      ..write(_section('Profils de nettoyage', profileBuffer.toString()))
      ..write(_section('Autorisations Android', permissionBuffer.toString()))
      ..write(_section('Limites de sécurité', limits))
      ..write('<footer>Document généré localement, sans réseau et sans '
          'donnée inventée. Aucun secret ni jeton n’est inclus.</footer>')
      ..write('</main></body></html>');

    return buffer.toString();
  }

  static bool _isDarkHex(String hex) {
    final raw = hex.replaceFirst('#', '');
    final value = int.tryParse(raw, radix: 16);
    if (value == null) return true;
    final r = (value >> 16) & 0xFF;
    final g = (value >> 8) & 0xFF;
    final b = value & 0xFF;
    return 0.299 * r + 0.587 * g + 0.114 * b < 128;
  }
}
