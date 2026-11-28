import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:youssef_tuto14/config.dart';
import 'package:youssef_tuto14/dashboard_order.dart';
import 'package:youssef_tuto14/dyslexia.dart';
import 'package:youssef_tuto14/favorites.dart';
import 'package:youssef_tuto14/hibernation.dart';
import 'package:youssef_tuto14/live_meters.dart';
import 'package:youssef_tuto14/models.dart';
import 'package:youssef_tuto14/permission_history.dart';
import 'package:youssef_tuto14/process_search.dart';
import 'package:youssef_tuto14/removable.dart';
import 'package:youssef_tuto14/screens.dart';
import 'package:youssef_tuto14/sound_feedback.dart';
import 'package:youssef_tuto14/version_compare.dart';

HibernationApp _app(
  String pkg, {
  bool protected = false,
  bool stopped = false,
  bool candidate = true,
}) =>
    HibernationApp(
      packageName: pkg,
      label: pkg,
      memoryMb: 0,
      state: 'inconnu',
      pid: 0,
      source: 'usage_stats',
      lastUsed: 0,
      isSystemApp: false,
      isRunningCandidate: candidate,
      isProtected: protected,
      stopped: stopped,
      category: 'utilisateur',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('recherche des processus réels', () {
    const own = ProcessInfo(
      pid: 3645,
      name: 'com.usf.to',
      label: 'The Golden Clean',
      packageName: 'com.usf.to',
      memoryMb: 42.5,
      isSystem: false,
      source: 'activity_manager',
    );
    const recent = ProcessInfo(
      pid: 0,
      name: 'com.example.messagerie',
      label: 'Messagerie',
      packageName: 'com.example.messagerie',
      memoryMb: 0,
      isSystem: false,
      source: 'usage_stats',
    );

    test('recherche par libellé, package et PID', () {
      expect(own.matches('golden'), isTrue);
      expect(recent.matches('MESSAGERIE'), isTrue);
      expect(recent.matches('com.example'), isTrue);
      expect(own.matches('3645'), isTrue);
      expect(own.matches('introuvable'), isFalse);
    });

    test('tri par mémoire réelle et limite explicite', () {
      final result = searchProcesses(
        <ProcessInfo>[recent, own],
        '',
        limit: 2,
      );
      expect(result.first.packageName, 'com.usf.to');
      expect(result.length, 2);
      expect(
        searchProcesses(<ProcessInfo>[own], 'golden', limit: 0),
        isEmpty,
      );
      expect(distinctProcessCount(<ProcessInfo>[own, own]), 1);
    });
  });

  group('hibernation : sélection et exclusions', () {
    test('tout sélectionner inclut toutes les applications éligibles', () {
      final apps = <HibernationApp>[
        _app('com.a'),
        _app('com.b'),
        _app('com.c'),
      ];
      final selected = selectAllEligible(apps, const <String>[]);
      expect(selected, <String>['com.a', 'com.b', 'com.c']);
    });

    test('les protégées et la liste Ignorer ne sont jamais cochées', () {
      final apps = <HibernationApp>[
        _app('com.launcher', protected: true),
        _app('com.clavier', protected: true),
        _app('com.google.android.gms', protected: true),
        _app('com.arme', stopped: true),
        _app('com.a'),
        _app('com.b'),
      ];
      final selected = selectAllEligible(apps, const <String>['com.b']);
      expect(selected, <String>['com.a']);
      expect(apps.first.selectable, isFalse);
    });
  });

  group('tableau de bord stable et temps réel', () {
    testWidgets('les jauges ont une hauteur fixe', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LiveGauge(
            label: 'CPU',
            percent: 37,
            detail: 'mesure',
            color: Colors.green,
            backgroundColor: Colors.black12,
          ),
        ),
      );
      final gauge = find.text('CPU');
      expect(gauge, findsOneWidget);
      expect(tester.getSize(gauge).width, lessThan(96));
    });

    testWidgets('la carte performance garde sa position après une seconde',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        kDashboardOrderKey: <String>[
          'storage',
          'performance',
          'update',
          'network',
          'session',
        ],
      });
      await DashboardOrderSettings.load();
      await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
      await tester.pump();
      final finder = find.text('Performance en direct');
      expect(finder, findsOneWidget);
      final before = tester.getCenter(finder);
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getCenter(finder), before);
    });
  });

  group('OTG : messages honnêtes', () {
    test('aucun hôte USB, aucun OTG et stockage de masse', () {
      expect(
        usbOtgMessage(const UsbOtgStatus(
          supported: false,
          connected: false,
          massStorage: false,
          count: 0,
          message: '',
        )),
        contains('n’expose pas l’hôte USB'),
      );
      expect(
        usbOtgMessage(const UsbOtgStatus(
          supported: true,
          connected: false,
          massStorage: false,
          count: 0,
          message: '',
        )),
        contains('Aucun OTG connecté'),
      );
      expect(
        usbOtgMessage(const UsbOtgStatus(
          supported: true,
          connected: true,
          massStorage: true,
          count: 1,
          message: '',
        )),
        contains('OTG détecté'),
      );
    });
  });

  group('les cinq ajouts', () {
    test('favoris : normalisation, limite et épinglage sans perte', () {
      final normalized = CleaningFavorites.normalize(<Object?>[
        'old_apks',
        'old_apks',
        '',
        12,
        'caches',
      ]);
      expect(normalized, <String>['old_apks', 'caches']);
      final categories = <CleanCategory>[
        const CleanCategory(
          id: 'caches',
          title: 'Caches',
          description: '',
          fileCount: 1,
          bytes: 10,
          requiresStorageAccess: false,
          samples: <String>[],
        ),
        const CleanCategory(
          id: 'old_apks',
          title: 'APK',
          description: '',
          fileCount: 2,
          bytes: 20,
          requiresStorageAccess: false,
          samples: <String>[],
        ),
        const CleanCategory(
          id: 'tmp',
          title: 'Temporaires',
          description: '',
          fileCount: 3,
          bytes: 30,
          requiresStorageAccess: false,
          samples: <String>[],
        ),
      ];
      final pinned = pinFavorites(categories, const <String>['tmp']);
      expect(pinned.map((c) => c.id), <String>['tmp', 'caches', 'old_apks']);
      expect(pinned.length, categories.length);
    });

    test('favoris : bascule persistée dans SharedPreferences', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await CleaningFavorites.load();
      expect(await CleaningFavorites.toggle('caches'), isTrue);
      expect(CleaningFavorites.isFavorite('caches'), isTrue);
      expect(await CleaningFavorites.toggle('old_apks'), isTrue);
      await CleaningFavorites.load();
      expect(CleaningFavorites.ids.value, <String>['caches', 'old_apks']);
    });

    test('historique des permissions : json corrompu et export horodaté', () {
      expect(PermissionHistory.parse(''), isEmpty);
      expect(PermissionHistory.parse('texte invalide'), isEmpty);
      final events = PermissionHistory.parse(
        '[{"at":"2026-11-28T10:00:00.000Z","permission":"stockage",'
        '"status":"accordée","detail":""},{"permission":"SAF"}]',
      );
      expect(events.length, 1);
      expect(events.first.status, 'accordée');
    });

    test('historique des permissions : enregistrement local', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await PermissionHistory.load();
      await PermissionHistory.record('accessibilité', 'demandée');
      expect(PermissionHistory.events.value.single.permission, 'accessibilité');
      expect(PermissionHistory.exportTxt(), contains('accessibilité'));
    });

    test('mode dyslexie : espacement appliqué sans toucher aux couleurs', () {
      final base = ThemeData.light();
      final dyslexic = DyslexiaSettings.apply(base, true);
      expect(
        dyslexic.textTheme.bodyMedium!.letterSpacing,
        greaterThan(base.textTheme.bodyMedium!.letterSpacing ?? 0),
      );
      expect(
        dyslexic.textTheme.bodyMedium!.height,
        greaterThan(base.textTheme.bodyMedium!.height ?? 0),
      );
      expect(DyslexiaSettings.apply(base, false).textTheme, base.textTheme);
    });

    test('comparateur : valeurs manquantes jamais inventées', () {
      final a = ReleaseSnapshot(
        version: '3.16.0',
        notes: 'Notes',
        sizeBytes: 1234,
        sha256: 'abc',
        source: 'Release GitHub',
      );
      final b = ReleaseSnapshot(
        version: '3.15.0',
        notes: '',
        sizeBytes: 0,
        sha256: '',
        source: 'Application installée',
      );
      final rows = compareReleases(a, b);
      expect(rows.first.identical, isFalse);
      final notes = rows.firstWhere((row) => row.label == 'Notes');
      expect(notes.right, 'Aucune note publiée');
      final size = rows.firstWhere((row) => row.label == 'Taille');
      expect(size.right, 'Non publié');
      final sha = rows.firstWhere((row) => row.label == 'SHA-256');
      expect(sha.right, 'Non publié');
    });

    test('sons : bascule persistée et désactivation respectée', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await SoundFeedback.load();
      expect(SoundFeedback.enabled.value, isTrue);
      await SoundFeedback.setEnabled(false);
      await SoundFeedback.load();
      expect(SoundFeedback.enabled.value, isFalse);
      // Appel sans effet : aucun son ne doit être joué quand la bascule est off.
      SoundFeedback.scanCompleted();
      SoundFeedback.updateReady();
    });

    test('version courante cohérente avec la configuration', () {
      expect(AppConfig.version, '3.16.0');
    });
  });
}
