import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:youssef_tuto14/config.dart';
import 'package:youssef_tuto14/services.dart';
import 'package:youssef_tuto14/tools_screen.dart';
import 'package:youssef_tuto14/ui_kit.dart';

/// Handler minimal : Flutter fournit le sink réel du canal simulé.
/// Les événements sont émis directement dessus, sans contrôleur intermédiaire.
class _ProgressStreamHandler extends MockStreamHandler {
  MockStreamHandlerEventSink? _events;

  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    _events = events;
  }

  @override
  void onCancel(Object? arguments) {
    _events = null;
  }

  void emit(Object? event) => _events?.success(event);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const statsChannel = MethodChannel(AppConfig.channel);
  const lanChannel = MethodChannel('com.youssef.tuto14/lansync');
  const progressChannel = EventChannel('com.youssef.tuto14/tools-progress');
  late _ProgressStreamHandler progressHandler;
  late Future<dynamic> Function(MethodCall call) statsHandler;
  final scanCalls = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    HapticSettings.enabled.value = false;
    scanCalls.clear();
    progressHandler = _ProgressStreamHandler();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockStreamHandler(progressChannel, progressHandler)
      ..setMockMethodCallHandler(lanChannel, (call) async {
        switch (call.method) {
          case 'ensureToken':
            return 'token-local-test';
          case 'loadPort':
            return 8765;
          case 'getLocalIp':
            return '192.168.1.10';
          default:
            return null;
        }
      });
    statsHandler = (call) async {
      scanCalls.add(call.method);
      switch (call.method) {
        case 'hasStorageAccess':
          return true;
        case 'getWhitelist':
        case 'getQuarantine':
          return <String>[];
        default:
          return null;
      }
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(statsChannel, (call) => statsHandler(call));
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(statsChannel, null)
      ..setMockMethodCallHandler(lanChannel, null)
      ..setMockStreamHandler(progressChannel, null);
  });

  group('parse defensive des analyses natives', () {
    test('réponse absente : erreur lisible, pas une liste vide silencieuse', () {
      final result = StatsService.parseScanResult(null);
      expect(result.ok, isFalse);
      expect(result.error, contains('Réponse native invalide'));
    });

    test('types inattendus : aucun cast fatal, compteurs ramenés à zéro', () {
      final result = StatsService.parseScanResult(<String, dynamic>{
        'items': <dynamic>['texte inattendu', <String, dynamic>{
          'paths': <dynamic>['/storage/a', '/storage/b'],
          'count': 2,
        }],
        'scanned': '12',
        'skipped': null,
        'truncated': 'oui',
        'hasAccess': 1,
      });
      expect(result.items.length, 1);
      expect(result.items.first['paths'], isA<List>());
      expect(result.scanned, 0);
      expect(result.skipped, 0);
      expect(result.truncated, isFalse);
      expect(result.hasAccess, isFalse);
      expect(result.ok, isTrue);
    });

    test('erreur native trimée et propagée', () {
      final result = StatsService.parseScanResult(<String, dynamic>{
        'error': '  Accès refusé par Android  ',
      });
      expect(result.ok, isFalse);
      expect(result.error, 'Accès refusé par Android');
    });
  });

  test('le flux de progression reçoit les événements réels', () async {
    final received = <ToolProgress>[];
    final subscription = StatsService.toolProgress.listen(received.add);
    await Future<void>.delayed(Duration.zero);
    progressHandler.emit(<String, dynamic>{'phase': 'doublons', 'done': 7});
    await Future<void>.delayed(Duration.zero);
    expect(received.map((p) => p.done), contains(7));
    await subscription.cancel();
  });

  group('régression freeze puis crash sur Analyse des doublons', () {
    testWidgets('scan long : UI responsive, progression réelle, annulation '
        'et erreur native lisible', (WidgetTester tester) async {
      final completer = Completer<Map<String, dynamic>>();
      statsHandler = (call) async {
        scanCalls.add(call.method);
        switch (call.method) {
          case 'hasStorageAccess':
            return true;
          case 'getWhitelist':
          case 'getQuarantine':
            return <String>[];
          case 'scanDuplicates':
            return completer.future;
          case 'cancelFuzzyScan':
            return true;
          default:
            return null;
        }
      };

      // Surface haute : toute la ListView est construite, y compris le
      // bouton « ANALYSER LES DOUBLONS » situé plus bas dans l'onglet.
      tester.view.physicalSize = const Size(1200, 5000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ToolsScreen())),
      );
      await tester.pump();

      final scanButton = find.widgetWithText(
        AccessibleButton,
        'ANALYSER LES DOUBLONS',
      );
      expect(scanButton, findsOneWidget);
      await tester.tap(scanButton);
      await tester.pump();

      // Le clic est immédiatement verrouillé : aucun second scan concurrent.
      expect(find.text('Analyse en cours…'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await tester.tap(scanButton);
      await tester.pump();
      expect(scanCalls.where((m) => m == 'scanDuplicates').length, 1);

      // La progression reçue pendant l'attente met à jour l'UI sans blocage.
      expect(progressHandler._events, isNotNull);
      await tester.runAsync(() async {
        progressHandler.emit(<String, dynamic>{'phase': 'doublons', 'done': 42});
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));
      expect(
        find.textContaining('42 fichier(s) examiné(s)'),
        findsWidgets,
      );

      // Une autre action reste cliquable pendant l'analyse en cours.
      await tester.tap(
        find.widgetWithText(AccessibleButton, 'RÉINITIALISER'),
      );
      await tester.pump();
      expect(find.textContaining('Filtres réinitialisés'), findsOneWidget);

      // L'annulation est envoyée au natif pendant le scan.
      await tester.tap(
        find.widgetWithText(AccessibleButton, 'ANNULER L’ANALYSE').first,
      );
      await tester.pump();
      expect(scanCalls, contains('cancelFuzzyScan'));
      expect(find.textContaining('Demande d’annulation envoyée'), findsOneWidget);

      // Erreur native : message lisible, écran reconstruit, bouton réactivé.
      completer.completeError(
        PlatformException(
          code: 'OPERATION_FAILED',
          message: 'Accès refusé par Android pendant scanDuplicates.',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Analyse en cours…'), findsNothing);
      expect(
        find.textContaining('Accès refusé par Android pendant scanDuplicates.'),
        findsOneWidget,
      );
      expect(
        tester.widget<AccessibleButton>(scanButton).onPressed,
        isNotNull,
      );
    });

    testWidgets('état vide honnête après une analyse sans doublon',
        (WidgetTester tester) async {
      statsHandler = (call) async {
        scanCalls.add(call.method);
        switch (call.method) {
          case 'hasStorageAccess':
            return true;
          case 'getWhitelist':
          case 'getQuarantine':
            return <String>[];
          case 'scanDuplicates':
            return <String, dynamic>{
              'items': <dynamic>[],
              'scanned': 12,
              'skipped': 1,
              'truncated': false,
              'hasAccess': true,
              'cancelled': false,
              'error': null,
            };
          default:
            return null;
        }
      };

      tester.view.physicalSize = const Size(1200, 5000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ToolsScreen())),
      );
      await tester.pump();
      await tester.tap(
        find.widgetWithText(AccessibleButton, 'ANALYSER LES DOUBLONS'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.textContaining(
          'Aucun groupe trouvé parmi 12 fichier(s) examiné(s).',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('1 fichier(s) illisible(s) ignoré(s).'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Aucun doublon à afficher. Lance une analyse pour voir les '
          'groupes de fichiers identiques.',
        ),
        findsOneWidget,
      );
    });
  });
}
