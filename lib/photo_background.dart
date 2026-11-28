import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n.dart';
import 'settings_history.dart';
import 'theme.dart';
import 'ui_kit.dart';
import 'widgets.dart';

/// Fond photo local persistant. Seuls les chemins absolus et les Uri locales
/// (`file:` / `content:`) sont acceptés : aucune URL réseau, aucune donnée
/// envoyée, aucun téléchargement.
class PhotoBackgroundSettings {
  PhotoBackgroundSettings._();

  static const String prefKey = 'photo_background';

  static final ValueNotifier<String> path = ValueNotifier<String>('');

  static bool isValid(String raw) {
    final value = raw.trim();
    if (value.isEmpty || value.length > 1024) return false;
    if (value.startsWith('/') || value.startsWith('file://')) return true;
    return value.startsWith('content://');
  }

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(prefKey) ?? '';
      path.value = isValid(stored) ? stored.trim() : '';
    } catch (e) {
      debugPrint('PhotoBackgroundSettings.load: $e');
      path.value = '';
    }
  }

  static Future<void> set(String raw) async {
    final next = raw.trim();
    if (!isValid(next)) return;
    path.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getString(prefKey);
      await prefs.setString(prefKey, next);
      await settingsHistory.record(
        key: prefKey,
        oldValue: old,
        newValue: next,
        source: 'fond photo local',
      );
    } catch (e) {
      debugPrint('PhotoBackgroundSettings.set: $e');
    }
  }

  static Future<void> clear() async {
    path.value = '';
    try {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getString(prefKey);
      await prefs.remove(prefKey);
      await settingsHistory.record(
        key: prefKey,
        oldValue: old,
        newValue: null,
        source: 'fond photo local',
      );
    } catch (e) {
      debugPrint('PhotoBackgroundSettings.clear: $e');
    }
  }

  /// Convertit une Uri locale en chemin de fichier lisible par Image.file.
  /// Une Uri `content:` reste gérée par le plugin natif qui copie l'image
  /// dans le stockage interne avant de renvoyer un chemin.
  static String? localFilePath(String raw) {
    if (raw.startsWith('file://')) return Uri.tryParse(raw)?.path;
    if (raw.startsWith('/')) return raw;
    return null;
  }
}

/// Contraste calculé sur une vignette 64×64 : aucun décodage pleine taille,
/// aucune dépendance externe, coloration déterministe.
class PhotoContrastHelper {
  PhotoContrastHelper._();

  static const int thumbnailSize = 64;

  static Future<double> averageLuminance(File file) async {
    try {
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: thumbnailSize,
        targetHeight: thumbnailSize,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (data == null) {
        frame.image.dispose();
        codec.dispose();
        return 0.5;
      }
      final pixels = data.buffer.asUint8List();
      var sum = 0.0;
      var count = 0;
      for (var i = 0; i + 2 < pixels.length; i += 4) {
        final r = pixels[i];
        final g = pixels[i + 1];
        final b = pixels[i + 2];
        sum += 0.2126 * r + 0.7152 * g + 0.0722 * b;
        count++;
      }
      frame.image.dispose();
      codec.dispose();
      if (count == 0) return 0.5;
      return (sum / count / 255).clamp(0.0, 1.0);
    } catch (e) {
      debugPrint('PhotoContrastHelper.averageLuminance: $e');
      return 0.5;
    }
  }

  /// Au-dessus du seuil, un texte sombre sur voile clair ; sinon texte clair
  /// sur voile sombre. Le contraste élevé reste géré par la palette du thème.
  static bool useDarkText(double luminance) => luminance > 0.55;

  static Color veilFor(double luminance) => useDarkText(luminance)
      ? const Color(0xB3FFFFFF)
      : const Color(0xB0000000);

  static Color textFor(double luminance) =>
      useDarkText(luminance) ? const Color(0xFF14100A) : const Color(0xFFFFFFFF);
}

/// Stack stable : la photo et le voile sont en `Positioned.fill`, donc aucune
/// hauteur ni position ne change à l'arrivée de l'image.
class PhotoBackgroundLayer extends StatefulWidget {
  const PhotoBackgroundLayer({super.key, required this.child});

  final Widget child;

  @override
  State<PhotoBackgroundLayer> createState() => _PhotoBackgroundLayerState();
}

class _PhotoBackgroundLayerState extends State<PhotoBackgroundLayer> {
  String _path = '';
  double _luminance = 0.5;

  @override
  void initState() {
    super.initState();
    _path = PhotoBackgroundSettings.path.value;
    PhotoBackgroundSettings.path.addListener(_onPathChanged);
    _refreshContrast();
  }

  @override
  void dispose() {
    PhotoBackgroundSettings.path.removeListener(_onPathChanged);
    super.dispose();
  }

  void _onPathChanged() {
    if (!mounted) return;
    setState(() => _path = PhotoBackgroundSettings.path.value);
    _refreshContrast();
  }

  Future<void> _refreshContrast() async {
    final filePath = PhotoBackgroundSettings.localFilePath(_path);
    if (filePath == null || filePath.isEmpty) {
      if (mounted) setState(() => _luminance = 0.5);
      return;
    }
    final file = File(filePath);
    if (!await file.exists()) {
      if (mounted) setState(() => _luminance = 0.5);
      return;
    }
    final luminance = await PhotoContrastHelper.averageLuminance(file);
    if (!mounted) return;
    setState(() => _luminance = luminance);
  }

  @override
  Widget build(BuildContext context) {
    final filePath = PhotoBackgroundSettings.localFilePath(_path);
    final hasPhoto = filePath != null && filePath.isNotEmpty;
    final highContrast = HighContrastSettings.enabled.value;
    final veil = highContrast
        ? const Color(0xE6000000)
        : PhotoContrastHelper.veilFor(_luminance);
    final textColor = highContrast
        ? const Color(0xFFFFFFFF)
        : PhotoContrastHelper.textFor(_luminance);

    Widget content = widget.child;
    if (hasPhoto && !highContrast) {
      content = DefaultTextStyle.merge(
        style: TextStyle(color: textColor),
        child: IconTheme(data: IconThemeData(color: textColor), child: content),
      );
    }

    return Stack(
      children: [
        if (hasPhoto)
          Positioned.fill(
            child: Image.file(
              File(filePath),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        if (hasPhoto) Positioned.fill(child: ColoredBox(color: veil)),
        Positioned.fill(child: content),
      ],
    );
  }
}

/// Carte des réglages du fond photo, affichée dans À propos.
class PhotoBackgroundCard extends StatefulWidget {
  const PhotoBackgroundCard({super.key, required this.onPick});

  final Future<void> Function() onPick;

  @override
  State<PhotoBackgroundCard> createState() => _PhotoBackgroundCardState();
}

class _PhotoBackgroundCardState extends State<PhotoBackgroundCard> {
  late String _path = PhotoBackgroundSettings.path.value;
  String _message = '';

  @override
  void initState() {
    super.initState();
    PhotoBackgroundSettings.path.addListener(_onChanged);
  }

  @override
  void dispose() {
    PhotoBackgroundSettings.path.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {
      _path = PhotoBackgroundSettings.path.value;
      _message = _path.isEmpty
          ? 'Fond photo retiré.'
          : 'Fond photo local appliqué.';
    });
  }

  Future<void> _pick() async {
    await widget.onPick();
  }

  @override
  Widget build(BuildContext context) {
    final active = _path.isNotEmpty;
    return SectionCard(
      title: tr('Fond photo local'),
      icon: Icons.photo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Image choisie sur l’appareil, copiée dans le stockage interne '
            'de l’application. Aucune photo n’est envoyée en ligne. Le '
            'contraste du texte est calculé depuis la luminance moyenne.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          Semantics(
            checked: active,
            label: tr('Activer le fond photo local'),
            child: Tooltip(
              message: tr('Afficher ou masquer la photo choisie'),
              child: SwitchListTile(
                value: active,
                onChanged: (value) async {
                  if (value) {
                    await _pick();
                  } else {
                    await PhotoBackgroundSettings.clear();
                  }
                },
                title: const Text('Fond photo', style: TextStyle(fontSize: 13)),
                subtitle: Text(
                  active
                      ? 'Actif · chemin local : $_path'
                      : 'Aucune image sélectionnée',
                  style: const TextStyle(fontSize: 11),
                ),
                secondary: const Icon(Icons.image),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AccessibleButton(
                label: tr('CHOISIR UNE PHOTO'),
                icon: Icons.add_photo_alternate,
                filled: false,
                tooltip: 'Choisir une image locale avec le sélecteur Android',
                onPressed: _pick,
              ),
              AccessibleButton(
                label: tr('RETIRER L’IMAGE'),
                icon: Icons.delete_outline,
                filled: false,
                tooltip: 'Retirer le fond photo et conserver les quatre thèmes',
                onPressed: active ? PhotoBackgroundSettings.clear : null,
              ),
            ],
          ),
          if (_message.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(_message, style: const TextStyle(fontSize: 12)),
          ],
        ],
      ),
    );
  }
}
