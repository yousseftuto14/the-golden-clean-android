import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui_kit.dart';
import 'widgets.dart';

/// Types d'autorisation affichés à l'utilisateur. Aucune demande n'est
/// déclenchée automatiquement ici : seuls des boutons explicites ouvrent les
/// réglages système.
enum PermissionKind {
  notifications,
  allFiles,
  legacyStorage,
  installUnknown,
}

extension PermissionKindInfo on PermissionKind {
  String get channelValue => switch (this) {
        PermissionKind.notifications => 'notifications',
        PermissionKind.allFiles => 'all_files',
        PermissionKind.legacyStorage => 'legacy_storage',
        PermissionKind.installUnknown => 'install_unknown',
      };

  String get label => switch (this) {
        PermissionKind.notifications => 'Notifications',
        PermissionKind.allFiles => 'Tous les fichiers',
        PermissionKind.legacyStorage => 'Stockage (ancien modèle)',
        PermissionKind.installUnknown => 'Installer des APK inconnus',
      };

  String get explanation => switch (this) {
        PermissionKind.notifications =>
          "Nécessaire pour les notifications de mise à jour. Sur Android 13+, "
              "l'état est lu réellement ; en dessous, l'autorisation n'existe pas.",
        PermissionKind.allFiles =>
          "MANAGE_EXTERNAL_STORAGE est utilisé uniquement pour les caches "
              "publics et les fichiers que vous sélectionnez. Ouvre l'écran "
              "officiel Android, sans demande silencieuse.",
        PermissionKind.legacyStorage =>
          "WRITE_EXTERNAL_STORAGE (maxSdkVersion 29) concerne seulement les "
              "anciennes versions d'Android. Aucun réglage dédié n'est ouvert.",
        PermissionKind.installUnknown =>
          "L'installation d'une mise à jour passe toujours par la confirmation "
              "d'Android. L'application ne peut pas installer silencieusement.",
      };
}

/// États renvoyés par le plugin : valeur réelle du système, jamais estimée.
class PermissionStatuses {
  final int sdk;
  final String notifications;
  final String allFiles;
  final String legacyStorage;
  final String installUnknown;

  const PermissionStatuses({
    required this.sdk,
    required this.notifications,
    required this.allFiles,
    required this.legacyStorage,
    required this.installUnknown,
  });

  static String _state(dynamic raw) {
    final value = raw is String ? raw : 'not_applicable';
    return <String>['granted', 'denied', 'not_applicable'].contains(value)
        ? value
        : 'not_applicable';
  }

  factory PermissionStatuses.fromMap(Map<dynamic, dynamic> map) =>
      PermissionStatuses(
        sdk: (map['sdk'] as num?)?.toInt() ?? 0,
        notifications: _state(map['notifications']),
        allFiles: _state(map['manageExternalStorage']),
        legacyStorage: _state(map['writeExternalStorage']),
        installUnknown: _state(map['installUnknownApps']),
      );

  String stateFor(PermissionKind kind) => switch (kind) {
        PermissionKind.notifications => notifications,
        PermissionKind.allFiles => allFiles,
        PermissionKind.legacyStorage => legacyStorage,
        PermissionKind.installUnknown => installUnknown,
      };

  bool get anyUnknown => <String>[
        notifications,
        allFiles,
        legacyStorage,
        installUnknown,
      ].contains('not_applicable');
}

/// Pont natif dédié aux autorisations. Canal distinct de ceux des stats, des
/// réglages et du LAN : aucun gestionnaire existant n'est remplacé.
class PermissionService {
  PermissionService._();

  static const MethodChannel _channel =
      MethodChannel('com.youssef.tuto14/permissions');

  static Future<PermissionStatuses> getPermissionStatuses() async {
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>(
        'getPermissionStatuses',
      );
      return PermissionStatuses.fromMap(map ?? <dynamic, dynamic>{});
    } catch (e) {
      debugPrint('getPermissionStatuses: $e');
      return const PermissionStatuses(
        sdk: 0,
        notifications: 'not_applicable',
        allFiles: 'not_applicable',
        legacyStorage: 'not_applicable',
        installUnknown: 'not_applicable',
      );
    }
  }

  /// Demande POST_NOTIFICATIONS uniquement quand c'est nécessaire (Android 13+).
  /// Aucune demande automatique au démarrage du minuteur : l'action vient de
  /// l'utilisateur via le guide d'accessibilité ou la carte du tableau de bord.
  static Future<bool> requestNotifications() async {
    try {
      return await _channel.invokeMethod<bool>('requestNotifications') ?? false;
    } catch (e) {
      debugPrint('requestNotifications: $e');
      return false;
    }
  }

  /// Sélecteur SAF d'une image : le plugin copie le fichier dans filesDir et
  /// renvoie un chemin local. Annulation renvoie null sans modifier le réglage.
  static Future<String?> pickPhotoBackground() async {
    try {
      return await _channel.invokeMethod<String>('pickPhotoBackground');
    } catch (e) {
      debugPrint('pickPhotoBackground: $e');
      return null;
    }
  }

  /// Ouvre les réglages système (jamais une demande d'autorisation).
  static Future<bool> openPermissionSettings(PermissionKind kind) async {
    if (kind == PermissionKind.legacyStorage) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'openPermissionSettings', {'kind': kind.channelValue},
          ) ??
          false;
    } catch (e) {
      debugPrint('openPermissionSettings: $e');
      return false;
    }
  }
}

String _stateLabel(String state) => switch (state) {
      'granted' => 'Accordée',
      'denied' => 'Non accordée',
      'loading' => 'Lecture en cours…',
      _ => 'Non applicable sur cet appareil',
    };

/// Carte réutilisable, affichée dans À propos. Chaque ligne montre l'état réel,
/// une explication claire et un bouton vers les réglages quand ils existent.
class PermissionsCard extends StatefulWidget {
  const PermissionsCard({super.key});

  @override
  State<PermissionsCard> createState() => _PermissionsCardState();
}

class _PermissionsCardState extends State<PermissionsCard> {
  // Valeur initiale explicite « en cours » : même nombre de lignes avant et
  // après la lecture, donc aucune variations de hauteur après le premier frame.
  PermissionStatuses _statuses = const PermissionStatuses(
    sdk: 0,
    notifications: 'loading',
    allFiles: 'loading',
    legacyStorage: 'loading',
    installUnknown: 'loading',
  );

  @override
  void initState() {
    super.initState();
    PermissionService.getPermissionStatuses().then((value) {
      if (!mounted) return;
      setState(() => _statuses = value);
    });
  }

  void _reload() {
    HapticSettings.tap();
    PermissionService.getPermissionStatuses().then((value) {
      if (!mounted) return;
      setState(() => _statuses = value);
    });
  }

  Future<void> _open(PermissionKind kind) async {
    HapticSettings.tap();
    final ok = await PermissionService.openPermissionSettings(kind);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Réglages système ouverts. Aucune autorisation n’a été accordée automatiquement.'
              : 'Impossible d’ouvrir ces réglages sur cet appareil.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: 'Autorisations Android',
      icon: Icons.admin_panel_settings,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _statuses.sdk == 0
                ? 'Lecture des états réels auprès d’Android…'
                : 'Android SDK ${_statuses.sdk}. États lus dans le système, '
                    'jamais supposés. Aucune autorisation n’est demandée '
                    'automatiquement depuis cet écran.',
            style: TextStyle(fontSize: 12, color: AppColors.muted(context)),
          ),
          const SizedBox(height: 12),
          for (final kind in PermissionKind.values) ...[
            _PermissionRow(
              kind: kind,
              state: _statuses.stateFor(kind),
              onOpen: kind == PermissionKind.legacyStorage ? null : () => _open(kind),
            ),
            const SizedBox(height: 10),
          ],
          AccessibleButton(
            label: 'ACTUALISER LES ÉTATS',
            icon: Icons.refresh,
            filled: false,
            tooltip: 'Relire les autorisations auprès d’Android',
            onPressed: _reload,
          ),
        ],
      ),
    );
  }
}

class _PermissionRow extends StatelessWidget {
  final PermissionKind kind;
  final String state;
  final VoidCallback? onOpen;

  const _PermissionRow({
    required this.kind,
    required this.state,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final granted = state == 'granted';
    final color = granted
        ? AppColors.mint(context)
        : (state == 'denied'
            ? AppColors.destructive(context)
            : AppColors.muted(context));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.backgroundDeep(context),
        border: Border.all(color: AppColors.outline(context)),
        borderRadius: BorderRadius.circular(
          AppColors.cornerRadius(context, 12),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  kind.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink(context),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  border: Border.all(color: color),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _stateLabel(state),
                  style: TextStyle(fontSize: 11, color: color),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            kind.explanation,
            style: TextStyle(fontSize: 11, color: AppColors.muted(context)),
          ),
          if (onOpen != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: AccessibleButton(
                label: 'RÉGLAGES SYSTÈME',
                icon: Icons.open_in_new,
                filled: false,
                tooltip: 'Ouvrir le réglage Android pour ${kind.label}',
                onPressed: onOpen,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
