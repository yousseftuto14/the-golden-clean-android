import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:youssef_tuto14/main.dart';

import 'package:youssef_tuto14/clean_history.dart';
import 'package:youssef_tuto14/clean_profiles.dart';
import 'package:youssef_tuto14/config.dart';
import 'package:youssef_tuto14/contextual_suggestions.dart';
import 'package:youssef_tuto14/custom_labels.dart';
import 'package:youssef_tuto14/emergency_stop.dart';
import 'package:youssef_tuto14/local_repair.dart';
import 'package:youssef_tuto14/models.dart';
import 'package:youssef_tuto14/module_map.dart';
import 'package:youssef_tuto14/offline_mode.dart';
import 'package:youssef_tuto14/services.dart';
import 'package:youssef_tuto14/suggestion_history.dart';
import 'package:youssef_tuto14/ui_kit.dart';

class _NoopStreamHandler extends MockStreamHandler {
  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {}

  @override
  void onCancel(Object? arguments) {}
}

CleanCategory _category(String id, int bytes) => CleanCategory(
      id: id,
      title: 'Titre $id',
      description: 'Description $id',
      fileCount: 3,
      bytes: bytes,
      requiresStorageAccess: true,
      samples: const <String>['exemple'],
    );

ContextualSuggestion _suggestion(String id, SuggestionReason reason) =>
    ContextualSuggestion(
      categoryId: id,
      title: 'Titre $id',
      bytes: 100,
      fileCount: 3,
      reason: reason,
      explanation: 'Donnée réelle',
    );

String _releaseJson({required String version, required bool prerelease}) =>
    jsonEncode(<String, dynamic>{
      'tag_name': 'v$version',
      'draft': false,
      'prerelease': prerelease,
      'body': 'Notes',
      'html_url': 'https://github.com/release/v$version',
      'assets': <dynamic>[
        <String, dynamic>{
          'name': 'TheGoldenClean-$version.apk',
          'browser_download_url': 'https://example.com/TheGoldenClean-$version.apk',
          'digest': 'sha256:${'00' * 32}',
          'size': 10,
        },
      ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    OfflineModeSettings.enabled.value = false;
    EmergencyStop.actionsSuspended.value = false;
  });

  group('1. bouton d’urgence', () {
    test('annule séquentiellement, suspend les actions et autorise la relance',
        () async {
      final calls = <String>[];
      EmergencyStop.register('fake.scan', () async {
        await Future<void>.delayed(Duration.zero);
        calls.add('scan');
      });
      EmergencyStop.register('fake.hibernate', () async {
        calls.add('hibernate');
      });
      EmergencyStop.register('fake.error', () async {
        throw StateError('panne simulée');
      });

      final report = await EmergencyStop.trigger();
      expect(calls, <String>['scan', 'hibernate']);
      expect(report, contains('actions en attente sont désactivées'));
      expect(report, contains('irréversible'));
      expect(EmergencyStop.actionsSuspended.value, isTrue);

      EmergencyStop.beginOperation();
      expect(EmergencyStop.actionsSuspended.value, isFalse);
      EmergencyStop.unregister('fake.scan');
      EmergencyStop.unregister('fake.hibernate');
      EmergencyStop.unregister('fake.error');
    });

    test('deux urgences simultanées n’exécutent qu’une seule série d’annulations',
        () async {
      var calls = 0;
      EmergencyStop.register('fake.only', () async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        calls++;
      });
      final results = await Future.wait(<Future<String>>[
        EmergencyStop.trigger(),
        EmergencyStop.trigger(),
      ]);
      expect(calls, 1);
      expect(results.first, results.last);
      EmergencyStop.unregister('fake.only');
    });
  });

  group('2. historique des suggestions', () {
    test('journal horodaté, export TXT/JSON/CSV et purge manuelle', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await suggestionHistory.load();
      await suggestionHistory.clear();

      await suggestionHistory.record(
        _suggestion('app_cache', SuggestionReason.habit),
        SuggestionDecision.accepted,
        now: DateTime(2026, 11, 29, 10),
      );
      await suggestionHistory.record(
        ContextualSuggestion(
          categoryId: 'temp_files',
          title: '=FORMULE',
          bytes: 20,
          fileCount: 1,
          reason: SuggestionReason.lowStorage,
          explanation: 'Mesuré',
        ),
        SuggestionDecision.ignored,
        now: DateTime(2026, 11, 29, 11),
      );

      final reloaded = SuggestionHistory.parse(
        suggestionHistory.toJsonText(),
      );
      expect(reloaded.length, 2);
      expect(reloaded.first.decision, SuggestionDecision.accepted);
      expect(reloaded.last.decisionLabel, 'ignorée');
      expect(suggestionHistory.toTxt(), contains('10:00'));
      final csv = suggestionHistory.toCsv();
      expect(csv, contains('horodatage;categorie'));
      // Préfixage anti-injection de formule dans un tableur.
      expect(csv, contains('"\'=FORMULE"'));

      await suggestionHistory.clear();
      expect(suggestionHistory.entries, isEmpty);
    });

    test('rotation bornée à 100 entrées', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await suggestionHistory.clear();
      for (var i = 0; i < 105; i++) {
        await suggestionHistory.record(
          _suggestion('cat_$i', SuggestionReason.favorite),
          SuggestionDecision.ignored,
          now: DateTime(2026, 1, 1).add(Duration(hours: i)),
        );
      }
      expect(suggestionHistory.entries.length, kSuggestionHistoryMaxEntries);
      expect(suggestionHistory.entries.first.title, 'Titre cat_5');
      expect(suggestionHistory.entries.last.title, 'Titre cat_104');
    });
  });

  group('3. mode hors ligne forcé', () {
    test('mock HTTP : zéro appel automatique, un appel explicitement demandé',
        () async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        final body = _releaseJson(version: '3.19.0', prerelease: false);
        // /releases (liste) versus /releases/latest (objet).
        return Response(
          request.url.path.contains('/releases/latest') ? body : '[$body]',
          200,
        );
      });

      final normal = await UpdateService.checkLatest(
        android: true,
        client: client,
      );
      expect(normal, isNotNull);
      expect(calls, 1);

      await OfflineModeSettings.set(true);
      expect(
        await UpdateService.checkLatest(android: true, client: client),
        isNull,
      );
      expect(calls, 1);

      final explicit = await UpdateService.checkLatest(
        android: true,
        client: client,
        explicit: true,
      );
      expect(explicit, isNotNull);
      expect(calls, 2);

      expect(
        await UpdateService.fetchRecentStableReleases(client: client),
        isEmpty,
      );
      expect(calls, 2);
      final assistant = await UpdateService.fetchRecentStableReleases(
        client: client,
        explicit: true,
      );
      expect(assistant.length, 1);
      expect(calls, 3);
      client.close();
    });

    test('préférence persistée et décision réseau explicite', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await OfflineModeSettings.load();
      expect(OfflineModeSettings.enabled.value, isFalse);
      await OfflineModeSettings.set(true);
      await OfflineModeSettings.load();
      expect(OfflineModeSettings.enabled.value, isTrue);
      expect(decideNetworkAccess(offlineForced: true, explicitRequest: false).allowed,
          isFalse);
      expect(decideNetworkAccess(offlineForced: true, explicitRequest: true).allowed,
          isTrue);
    });

    test('régression updater stable uniquement : bêtas et brouillons refusés',
        () async {
      final beta = MockClient((request) async {
        return Response(_releaseJson(version: '3.19.0-beta.1', prerelease: true), 200);
      });
      expect(
        await UpdateService.checkLatest(android: true, client: beta),
        isNull,
      );
      beta.close();

      final stable = MockClient((request) async {
        return Response(_releaseJson(version: '3.19.0', prerelease: false), 200);
      });
      final release = await UpdateService.checkLatest(
        android: true,
        client: stable,
      );
      expect(release, isNotNull);
      expect(release!.version, '3.19.0');
      expect(AppVersion.parse('3.19.0').isNewerThan(AppVersion.parse('3.18.0')),
          isTrue);
      expect(AppVersion.parse('3.18.0').isNewerThan(AppVersion.parse('3.19.0-beta.1')),
          isFalse);
      stable.close();
    });
  });

  group('4. carte des modules', () {
    test('états réels seulement : favori, étiquette, autorisation, analyse',
        () {
      final at = DateTime(2026, 11, 29, 9);
      final modules = buildModuleMap(
        categories: <CleanCategory>[_category('app_cache', 512)],
        favoriteIds: const <String>{'app_cache'},
        labels: const <String, CustomLabel>{
          'app_cache': CustomLabel(id: 'app_cache', label: 'Mes caches'),
        },
        history: <FreedCleanEntry>[
          FreedCleanEntry(
            at: at,
            freedBytes: 512,
            deletedFiles: 2,
            categoryBytes: const <String, int>{'app_cache': 512},
          ),
        ],
        storageAccess: true,
        accessibilityGranted: false,
        usbConnected: false,
        offlineForced: false,
      );
      final category = modules.firstWhere((m) => m.id == 'app_cache');
      expect(category.title, 'Mes caches');
      expect(category.customLabel, 'Mes caches');
      expect(category.favorite, isTrue);
      expect(category.permissionState, 'accordée');
      expect(category.lastAnalysis, at);
      expect(category.bytes, 512);

      final hibernation = modules.firstWhere((m) => m.id == 'tool.hibernation');
      expect(hibernation.available, isFalse);
      expect(hibernation.unavailableReason, contains('accessibilité'));

      final updates = modules.firstWhere((m) => m.id == 'tool.updates');
      expect(updates.available, isTrue);
      final offlineModules = buildModuleMap(
        categories: const <CleanCategory>[],
        favoriteIds: const <String>{},
        labels: const <String, CustomLabel>{},
        history: const <FreedCleanEntry>[],
        storageAccess: false,
        accessibilityGranted: false,
        usbConnected: false,
        offlineForced: true,
      );
      expect(
        offlineModules.firstWhere((m) => m.id == 'tool.updates').available,
        isFalse,
      );
    });

    test('recherche et filtres ne fabriquent aucune donnée', () {
      final base = <Object>[
        _category('app_cache', 100),
        _category('old_apks', 200),
      ];
      List<ModuleInfo> build({String query = '', bool favoritesOnly = false}) =>
          buildModuleMap(
            categories: base.cast<CleanCategory>(),
            favoriteIds: const <String>{'old_apks'},
            labels: const <String, CustomLabel>{},
            history: const <FreedCleanEntry>[],
            storageAccess: true,
            accessibilityGranted: true,
            usbConnected: true,
            offlineForced: false,
            query: query,
            favoritesOnly: favoritesOnly,
            kindFilter: ModuleKindFilter.categories,
          );
      expect(build(query: 'apk').map((m) => m.id), <String>['old_apks']);
      expect(build(favoritesOnly: true).map((m) => m.id), <String>['old_apks']);
      expect(build(query: 'inexistant'), isEmpty);
    });
  });

  group('5. réparation locale', () {
    test('détecte du JSON corrompu, restaure depuis une copie datée et '
        'préserve les données valides', () async {
      final validHistory = jsonEncode(<dynamic>[
        FreedCleanEntry(
          at: DateTime(2026, 11, 28),
          freedBytes: 42,
          deletedFiles: 1,
        ).toJson(),
      ]);
      SharedPreferences.setMockInitialValues(<String, Object>{
        kCustomLabelsKey: '{json invalide',
        kCleanHistoryKey: validHistory,
        SettingsService.prefThemeMode: 1,
      });
      final validLabels = jsonEncode(<dynamic>[
        CustomLabel(id: 'app_cache', label: 'Caches restaurés').toJson(),
      ]);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kLocalRepairBackupKey,
        jsonEncode(<dynamic>[
          RepairBackup(
            createdAt: DateTime(2026, 11, 27),
            values: <String, Object>{kCustomLabelsKey: validLabels},
          ).toJson(),
        ]),
      );

      final issues = await LocalRepair.detect();
      expect(issues.map((i) => i.key), contains(kCustomLabelsKey));
      expect(issues.map((i) => i.key), isNot(contains(kCleanHistoryKey)));

      final issue = issues.firstWhere((i) => i.key == kCustomLabelsKey);
      expect(issue.restoreAvailable, isTrue);

      final denied = await LocalRepair.restore(issue, confirmed: false);
      expect(denied, contains('annulée'));
      expect(prefs.getString(kCustomLabelsKey), '{json invalide');

      final report = await LocalRepair.restore(issue, confirmed: true);
      expect(report, contains('restauré'));
      expect(CustomLabels.parse(prefs.getString(kCustomLabelsKey)!).length, 1);
      expect(CustomLabels.labelFor('app_cache', ''), 'Caches restaurés');
      // Données valides intactes : historique et thème non écrasés.
      expect(prefs.getString(kCleanHistoryKey), validHistory);
      expect(prefs.getInt(SettingsService.prefThemeMode), 1);

      final backups = await LocalRepair.loadBackups();
      expect(backups.length, 2); // sauvegarde existante + sauvegarde avant repair
      expect((await LocalRepair.loadJournal()).length, greaterThan(0));
      expect((await LocalRepair.detect()), isEmpty);
    });

    test('historique corrompu sans sauvegarde valide : rien n’est supprimé',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        kCleanHistoryKey: '[{"at":"pas-une-date","freedBytes":-1}]',
      });
      final issues = await LocalRepair.detect();
      final issue = issues.firstWhere((i) => i.key == kCleanHistoryKey);
      expect(issue.restoreAvailable, isFalse);
      final report = await LocalRepair.restore(issue, confirmed: true);
      expect(report, contains('Aucune sauvegarde valide'));
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString(kCleanHistoryKey),
        '[{"at":"pas-une-date","freedBytes":-1}]',
      );
    });

    test('validateurs stricts : fichiers JSON illisible et types inattendus',
        () {
      expect(isRepairableValueValid(kCleanProfilesKey, '{"name":'), isFalse);
      expect(
        isRepairableValueValid(
          kCleanProfilesKey,
          jsonEncode(<dynamic>[
            CleanProfile(name: 'Profil', ids: const <String>['app_cache']).toJson(),
          ]),
        ),
        isTrue,
      );
      expect(isRepairableValueValid(SettingsService.prefHaptic, 'oui'), isFalse);
      expect(isRepairableValueValid(SettingsService.prefThemeMode, 9), isFalse);
    });
  });

  group('6. régression anti-freeze / annulation', () {
    test('résultat natif annulé est reconnu sans lever d’exception', () {
      final result = StatsService.parseScanResult(<String, dynamic>{
        'items': <dynamic>[],
        'scanned': 12,
        'cancelled': true,
        'hasAccess': true,
      });
      expect(result.cancelled, isTrue);
      expect(result.ok, isTrue);
      expect(result.items, isEmpty);
    });

    testWidgets('scan actif + urgence + relance : bouton permanent, rapport '
        'et réactivation des actions', (tester) async {
      OfflineModeSettings.enabled.value = true; // aucun appel réseau auto
      const statsChannel = MethodChannel(AppConfig.channel);
      const lanChannel = MethodChannel('com.youssef.tuto14/lansync');
      const progressChannel = EventChannel('com.youssef.tuto14/tools-progress');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(statsChannel, (call) async {
        switch (call.method) {
          case 'getStats':
            return <String, dynamic>{};
          case 'hasStorageAccess':
            return true;
          case 'scanCleanables':
            return <dynamic>[];
          case 'getWhitelist':
          case 'getQuarantine':
            return <dynamic>[];
          default:
            return null;
        }
      });
      messenger.setMockMethodCallHandler(lanChannel, (call) async {
        switch (call.method) {
          case 'ensureToken':
            return 'token';
          case 'loadPort':
            return 8765;
          case 'getLocalIp':
            return '127.0.0.1';
          default:
            return null;
        }
      });
      messenger.setMockStreamHandler(
        progressChannel,
        _NoopStreamHandler(),
      );
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        return null;
      });

      await tester.pumpWidget(const MaterialApp(home: MainShell()));
      await tester.pump();
      final button = find.widgetWithText(AccessibleButton, 'ARRÊT D’URGENCE');
      expect(button, findsOneWidget);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));

      // Une analyse est réellement enregistrée comme active avant l'urgence.
      var cancelled = false;
      EmergencyStop.register('test.activeScan', () async {
        await Future<void>.delayed(Duration.zero);
        cancelled = true;
      });
      await tester.tap(button);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 10));
      expect(cancelled, isTrue);
      expect(find.text('Arrêt d’urgence effectué'), findsOneWidget);
      expect(
        find.textContaining('ne peut pas la défaire'),
        findsOneWidget,
      );
      expect(EmergencyStop.actionsSuspended.value, isTrue);

      await tester.tap(find.widgetWithText(AccessibleButton, 'FERMER'));
      await tester.pump();
      // Relance explicite d'une analyse : les actions sont réactivées.
      EmergencyStop.beginOperation();
      await tester.pump();
      expect(EmergencyStop.actionsSuspended.value, isFalse);
      expect(
        find.widgetWithText(AccessibleButton, 'ARRÊT D’URGENCE'),
        findsOneWidget,
      );
      EmergencyStop.unregister('test.activeScan');

      messenger.setMockMethodCallHandler(statsChannel, null);
      messenger.setMockMethodCallHandler(lanChannel, null);
      messenger.setMockStreamHandler(progressChannel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
  });
}
