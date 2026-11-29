import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'clean_history.dart';
import 'compact_mode.dart';
import 'config.dart';
import 'custom_labels.dart';
import 'dashboard_order.dart';
import 'dyslexia.dart';
import 'emergency_stop.dart';
import 'error_boundary.dart';
import 'favorites.dart';
import 'global_search.dart';
import 'hibernation.dart';
import 'i18n.dart';
import 'local_repair.dart';
import 'offline_mode.dart';
import 'permission_history.dart';
import 'photo_background.dart';
import 'screens.dart';
import 'services.dart';
import 'session_timer.dart';
import 'settings_history.dart';
import 'sound_feedback.dart';
import 'splash_screen.dart';
import 'state.dart';
import 'suggestion_history.dart';
import 'theme.dart';
import 'tools_screen.dart';
import 'ui_kit.dart';
import 'update_dialog.dart';
import 'voice_commands.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await HapticSettings.load();
  await ThemeSettings.load();
  await CustomThemeSettings.load();
  await LowInkSettings.load();
  await HighContrastSettings.load();
  await LanguageSettings.load();
  await TextScaleSettings.load();
  await KioskSettings.load();
  await CompactModeSettings.load();
  await CustomLabels.load();
  // Nouveaux réglages chargés AVANT le premier frame : ni l'ordre des cartes,
  // ni le minuteur ni la densité ne peuvent provoquer un décalage après le
  // démarrage.
  await DashboardOrderSettings.load();
  await SessionTimerService.load();
  await PhotoBackgroundSettings.load();
  await CleaningFavorites.load();
  await PermissionHistory.load();
  await DyslexiaSettings.load();
  await SoundFeedback.load();
  await cleanHistory.load();
  await settingsHistory.load();
  await OfflineModeSettings.load();
  await suggestionHistory.load();
  // Détection en lecture seule : aucune réparation n'est appliquée sans
  // confirmation explicite dans l'écran dédié.
  await LocalRepair.detect();
  EmergencyStop.registerNativeFallbacks();
  // Aucune erreur de build ne doit laisser un écran blanc : la vue de secours
  // affiche le détail lisible tandis que les logs conservent la stacktrace.
  ErrorWidget.builder = (details) => ErrorFallbackView(
    message:
        'Une partie de l’interface a rencontré une erreur. '
        'Aucune action n’a été effectuée automatiquement.',
    detail: details.exceptionAsString(),
  );
  runApp(const TheGoldenCleanApp());
}

class TheGoldenCleanApp extends StatelessWidget {
  const TheGoldenCleanApp({super.key});

  @override
  Widget build(BuildContext context) {
    // La bascule de thème est appliquée au MaterialApp sans reconstruire
    // la navigation : le splash et les dialogues restent inchangés.
    return ValueListenableBuilder<bool>(
      valueListenable: CompactModeSettings.enabled,
      builder: (context, compact, _) => ValueListenableBuilder<int>(
        valueListenable: ThemeSettings.mode,
        builder: (context, mode, _) => ValueListenableBuilder<CustomThemeColors>(
          valueListenable: CustomThemeSettings.colors,
          builder: (context, customColors, _) => ValueListenableBuilder<bool>(
            valueListenable: LowInkSettings.enabled,
            builder: (context, lowInk, _) => ValueListenableBuilder<bool>(
              valueListenable: HighContrastSettings.enabled,
              builder: (context, highContrast, _) =>
                  ValueListenableBuilder<double>(
                    valueListenable: TextScaleSettings.scale,
                    builder: (context, scale, _) =>
                        ValueListenableBuilder<String>(
                          valueListenable: LanguageSettings.code,
                          builder: (context, language, _) =>
                              ValueListenableBuilder<bool>(
                                valueListenable: DyslexiaSettings.enabled,
                                builder: (context, dyslexia, _) {
                                  // Les quatre thèmes restent intacts ; le contraste élevé et
                                  // le mode faible encre ne surchargent que la couche visuelle.
                                  final baseDark =
                                      mode == ThemeSettings.modeCustom
                                      ? buildCustomTheme()
                                      : (mode == ThemeSettings.modeNightBlue
                                            ? buildNightTheme()
                                            : buildDarkTheme());
                                  return MaterialApp(
                                    debugShowCheckedModeBanner: false,
                                    title: AppConfig.appName,
                                    theme: applyCompactDensity(
                                      DyslexiaSettings.apply(
                                        applyHighContrast(
                                          applyLowInk(
                                            buildLightTheme(),
                                            lowInk,
                                          ),
                                          highContrast,
                                        ),
                                        dyslexia,
                                      ),
                                      compact,
                                    ),
                                    darkTheme: applyCompactDensity(
                                      DyslexiaSettings.apply(
                                        applyHighContrast(
                                          applyLowInk(baseDark, lowInk),
                                          highContrast,
                                        ),
                                        dyslexia,
                                      ),
                                      compact,
                                    ),
                                    themeMode: mode == ThemeSettings.modeLight
                                        ? ThemeMode.light
                                        : ThemeMode.dark,
                                    // RTL complet quand l'arabe est choisi. Aucun identifiant
                                    // technique ni canal n'est modifié par ce réglage.
                                    builder: (context, child) =>
                                        CompactModeScope(
                                          compact: compact,
                                          child: Directionality(
                                            textDirection:
                                                language ==
                                                    LanguageSettings.arabic
                                                ? TextDirection.rtl
                                                : TextDirection.ltr,
                                            child: MediaQuery(
                                              data: MediaQuery.of(context)
                                                  .copyWith(
                                                    textScaler:
                                                        TextScaler.linear(
                                                          scale,
                                                        ),
                                                  ),
                                              child: PhotoBackgroundLayer(
                                                child:
                                                    child ??
                                                    const SizedBox.shrink(),
                                              ),
                                            ),
                                          ),
                                        ),
                                    home: const GoldenSplashScreen(
                                      child: MainShell(),
                                    ),
                                  );
                                },
                              ),
                        ),
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _index = 0;

  static const _pages = <Widget>[
    DashboardScreen(),
    ProcessesScreen(),
    CleaningScreen(),
    StorageScreen(),
    LogScreen(),
    AppErrorBoundary(label: 'Outils', child: ToolsScreen()),
    AboutScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _openFromWidget();
    _autoUpdate();
    KioskSettings.enabled.addListener(_onKioskChanged);
    requestedTabIndex.addListener(_onTabRequested);
    _applyKioskUi(KioskSettings.enabled.value);
  }

  @override
  void dispose() {
    KioskSettings.enabled.removeListener(_onKioskChanged);
    requestedTabIndex.removeListener(_onTabRequested);
    super.dispose();
  }

  /// Le minuteur peut demander l'onglet Nettoyage sans jamais lancer de
  /// suppression : la demande est consommée une seule fois.
  void _onTabRequested() {
    final index = requestedTabIndex.value;
    if (index == null || index < 0 || index >= _pages.length || !mounted) {
      return;
    }
    requestedTabIndex.value = null;
    setState(() => _index = index);
  }

  void _onKioskChanged() {
    _applyKioskUi(KioskSettings.enabled.value);
    if (mounted) setState(() {});
  }

  /// Interface immersive, jamais un verrouillage : Android et les autres
  /// applications restent accessibles, le nettoyage continue normalement.
  void _applyKioskUi(bool active) {
    if (active) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      );
    }
  }

  Future<void> _confirmExitKiosk() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Quitter le mode kiosque ?')),
        content: Text(
          tr(
            'Les barres Android et la navigation de l’application '
            'réapparaîtront. Le nettoyage et la surveillance ne sont jamais '
            'arrêtés.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('ANNULER')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('QUITTER')),
          ),
        ],
      ),
    );
    if (confirmed == true) await KioskSettings.setEnabled(false);
  }

  /// Le widget demande l'ouverture de l'écran Hibernation quand le service
  /// d'accessibilité n'est pas actif. La demande est consommée une seule fois.
  Future<void> _openFromWidget() async {
    final requested = await HibernationService.takeOpenRequest();
    if (!requested || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const HibernationScreen()),
      );
    });
  }

  Future<void> _autoUpdate() async {
    // Mode hors ligne forcé : aucun appel réseau automatique au lancement.
    if (OfflineModeSettings.enabled.value) {
      updateStatusNotifier.value =
          'Mode hors ligne forcé · aucune vérification automatique';
      return;
    }
    // Un seul flux de mise à jour à la fois, même si l'utilisateur appuie
    // plusieurs fois sur "Vérifier les mises à jour".
    if (updateBusy.value) return;
    updateBusy.value = true;
    try {
      updateStatusNotifier.value = 'Recherche de mise à jour…';
      final release = await UpdateService.checkLatest(
        android: defaultTargetPlatform == TargetPlatform.android,
      );
      if (!mounted) return;
      if (release == null) {
        updateStatusNotifier.value =
            'Application à jour (v${AppConfig.version}) · vérification auto activée';
        return;
      }

      updateStatusNotifier.value =
          'Version ${release.version} trouvée · choix du téléchargement…';
      SoundFeedback.updateReady();
      // Notification avec deux actions directes : GitHub ou téléchargement.
      await StatsService.showNotification(
        'Mise à jour disponible',
        'Version ${release.version} : choisis GitHub ou Télécharger.',
        url: release.htmlUrl,
        downloadUrl: release.downloadUrl,
        assetName: release.assetName,
      );
      // Dialogue explicite : texte lisible, deux choix, puis confirmation d'installation.
      if (!mounted) return;
      await showUpdateDialog(context, release);
    } finally {
      updateBusy.value = false;
    }
  }

  /// Arrêt d'urgence : annule les scans et l'hibernation en cours via les
  /// mécanismes existants, suspend les actions en attente et revient à
  /// l'accueil. Le rapport affiché dit honnêtement qu'une suppression déjà
  /// terminée ne peut pas être annulée.
  Future<void> _emergency() async {
    HapticSettings.light();
    final report = await EmergencyStop.trigger();
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _index = 0);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Arrêt d’urgence effectué'),
        content: SingleChildScrollView(
          child: Text(report, style: const TextStyle(fontSize: 13)),
        ),
        actions: [
          AccessibleButton(
            label: 'FERMER',
            icon: Icons.close,
            filled: false,
            tooltip: 'Fermer le rapport sans relancer d’analyse',
            onPressed: () => Navigator.pop(ctx),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kiosk = KioskSettings.enabled.value;
    return PopScope<bool>(
      canPop: !kiosk && _index == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        // En mode kiosque, le premier retour demande à quitter ce mode plutôt
        // que de revenir à l'accueil ou de fermer l'application.
        if (kiosk) {
          _confirmExitKiosk();
          return;
        }
        // Retour Android : on revient d'abord à l'accueil au lieu de quitter.
        if (_index != 0) {
          HapticSettings.tap();
          setState(() => _index = 0);
        }
      },
      child: Scaffold(
        appBar: kiosk
            ? null
            : AppBar(
                title: const GlobalSearchField(),
                actions: [
                  AccessibleIconButton(
                    icon: Icons.mic_none,
                    label: tr('Commandes vocales'),
                    tooltip: 'Ouvrir les commandes vocales (écoute ponctuelle)',
                    onPressed: () {
                      HapticSettings.tap();
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const VoiceCommandScreen(),
                        ),
                      );
                    },
                    color: const Color(0xFFFFF9E6),
                  ),
                  AccessibleIconButton(
                    icon: Icons.info,
                    label: tr('À propos et mises à jour'),
                    onPressed: () => setState(() => _index = 6),
                    color: const Color(0xFFFFF9E6),
                  ),
                ],
              ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (kiosk)
              SafeArea(
                bottom: false,
                child: Container(
                  color: AppColors.surface(context),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'MODE KIOSQUE · ce n’est PAS un verrouillage de '
                        'sécurité : Android reste accessible. Le nettoyage '
                        'et la surveillance restent actifs.',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppColors.muted(context),
                        ),
                      ),
                      const SizedBox(height: 8),
                      AccessibleButton(
                        label: tr('QUITTER LE MODE KIOSQUE'),
                        icon: Icons.exit_to_app,
                        filled: false,
                        onPressed: _confirmExitKiosk,
                        tooltip: tr(
                          'Demander confirmation puis quitter le mode kiosque',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (!kiosk)
              GlobalSearchResults(
                onSelect: (tab) => setState(() => _index = tab),
              ),
            Expanded(
              child: FocusTraversalGroup(
                child: IndexedStack(index: _index, children: _pages),
              ),
            ),
            // Bouton d'urgence visible en permanence, y compris en mode
            // kiosque : aucune action vitale n'est cachée derrière un geste.
            SafeArea(
              top: false,
              child: Container(
                color: AppColors.surface(context),
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                child: ValueListenableBuilder<bool>(
                  valueListenable: EmergencyStop.actionsSuspended,
                  builder: (context, suspended, _) => AccessibleButton(
                    label: suspended
                        ? 'ARRÊT D’URGENCE · ACTIONS SUSPENDUES'
                        : 'ARRÊT D’URGENCE',
                    icon: Icons.emergency,
                    destructive: true,
                    tooltip:
                        'Annuler les scans et l’hibernation en cours puis '
                        'revenir à l’accueil',
                    onPressed: _emergency,
                  ),
                ),
              ),
            ),
          ],
        ),
        bottomNavigationBar: kiosk
            ? null
            : BottomNavigationBar(
                currentIndex: _index,
                onTap: (i) => setState(() => _index = i),
                items: [
                  BottomNavigationBarItem(
                    icon: Icon(Icons.dashboard),
                    label: tr('Accueil'),
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.memory),
                    label: tr('Processus'),
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.cleaning_services),
                    label: tr('Nettoyage'),
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.storage),
                    label: tr('Stockage'),
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.article),
                    label: tr('Journal'),
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.build),
                    label: tr('Outils'),
                  ),
                  BottomNavigationBarItem(
                    icon: Icon(Icons.info),
                    label: tr('À propos'),
                  ),
                ],
              ),
      ),
    );
  }
}
