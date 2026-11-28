import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'config.dart';
import 'screens.dart';
import 'services.dart';
import 'splash_screen.dart';
import 'state.dart';
import 'tools_screen.dart';
import 'ui_kit.dart';
import 'update_dialog.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await HapticSettings.load();
  runApp(const TheGoldenCleanApp());
}

class TheGoldenCleanApp extends StatelessWidget {
  const TheGoldenCleanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: AppConfig.appName,
      theme: ThemeData(
        useMaterial3: true,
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
      ),
      home: const GoldenSplashScreen(child: MainShell()),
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
    ToolsScreen(),
    AboutScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _autoUpdate();
  }

  Future<void> _autoUpdate() async {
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

  @override
  Widget build(BuildContext context) {
    return PopScope<bool>(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, result) {
        // Retour Android : on revient d'abord à l'accueil au lieu de quitter.
        if (!didPop && _index != 0) {
          HapticSettings.tap();
          setState(() => _index = 0);
        }
      },
      child: Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appName),
        actions: [
          AccessibleIconButton(
            icon: Icons.info,
            label: 'À propos et mises à jour',
            onPressed: () => setState(() => _index = 6),
            color: const Color(0xFFFFF9E6),
          ),
        ],
      ),
      body: FocusTraversalGroup(
        child: IndexedStack(index: _index, children: _pages),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.dashboard),
            label: 'Accueil',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.memory),
            label: 'Processus',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.cleaning_services),
            label: 'Nettoyage',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.storage),
            label: 'Stockage',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.article),
            label: 'Journal',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.build),
            label: 'Outils',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.info),
            label: 'À propos',
          ),
        ],
      ),
      ),
    );
  }
}
