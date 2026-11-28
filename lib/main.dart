import 'dart:async';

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
          background: kBackground,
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
    AboutScreen(),
  ];

  @override
  void initState() {
    super.initState();
    _checkOnStartup();
  }

  Future<void> _checkOnStartup() async {
    final release = await UpdateService.checkLatest(
      android: defaultTargetPlatform == TargetPlatform.android,
    );
    if (release == null || !mounted) return;
    await Future<void>.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    await showUpdateDialog(context, release);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(AppConfig.appName),
        actions: [
          IconButton(
            tooltip: 'Mises à jour',
            onPressed: () => setState(() => _index = 4),
            icon: const Icon(Icons.system_update),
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
            label: 'Tableau de bord',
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
            icon: Icon(Icons.info),
            label: 'À propos',
          ),
        ],
      ),
    );
  }
}
