import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'config.dart';
import 'screens.dart';
import 'services.dart';
import 'widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const YoussefTuto14App());
}

class YoussefTuto14App extends StatelessWidget {
  const YoussefTuto14App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: AppConfig.appName,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: kPrimary,
          primary: kPrimary,
          secondary: kSky,
          surface: Colors.white,
        ),
        scaffoldBackgroundColor: kBackground,
        appBarTheme: const AppBarTheme(
          backgroundColor: kPrimary,
          foregroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
        ),
        bottomNavigationBarTheme: const BottomNavigationBarThemeData(
          selectedItemColor: kPrimary,
          unselectedItemColor: Colors.black45,
          backgroundColor: Colors.white,
          type: BottomNavigationBarType.fixed,
        ),
      ),
      home: const MainShell(),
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
    AboutScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _autoUpdate();
  }

  Future<void> _autoUpdate() async {
    updateStatusNotifier.value = 'Recherche de mise à jour…';
    final release = await UpdateService.checkLatest(
      android: defaultTargetPlatform == TargetPlatform.android,
    );
    if (release == null) {
      updateStatusNotifier.value =
          'Application à jour (v${AppConfig.version}) · vérification auto activée';
      return;
    }

    updateStatusNotifier.value =
        'Version ${release.version} trouvée · téléchargement automatique…';
    try {
      final path = await UpdateService.download(release);
      updateStatusNotifier.value =
          'Version ${release.version} vérifiée (SHA-256 OK) · ouverture de l’installateur…';
      await StatsService.showNotification(
        'Mise à jour Youssef Tuto14',
        'Version ${release.version} prête. Confirme l’installation sur Android.',
      );
      final ok = await StatsService.installApk(path);
      updateStatusNotifier.value = ok
          ? 'Installateur ouvert · confirme sur ton téléphone'
          : 'APK vérifié dans $path · ouvre-le pour installer';
    } catch (e) {
      updateStatusNotifier.value = 'Mise à jour impossible : $e';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appName),
        actions: [
          IconButton(
            tooltip: 'À propos',
            onPressed: () => setState(() => _index = 5),
            icon: const Icon(Icons.info),
          ),
        ],
      ),
      body: IndexedStack(index: _index, children: _pages),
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
            icon: Icon(Icons.info),
            label: 'À propos',
          ),
        ],
      ),
    );
  }
}
