import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:youssef_tuto14/clean_history.dart';
import 'package:youssef_tuto14/compact_mode.dart';
import 'package:youssef_tuto14/config.dart';
import 'package:youssef_tuto14/contextual_suggestions.dart';
import 'package:youssef_tuto14/custom_labels.dart';
import 'package:youssef_tuto14/models.dart';
import 'package:youssef_tuto14/services.dart';
import 'package:youssef_tuto14/ui_kit.dart';
import 'package:youssef_tuto14/voice_commands.dart';

CleanCategory _category(String id, int bytes, int fileCount) => CleanCategory(
  id: id,
  title: 'Titre $id',
  description: '',
  fileCount: fileCount,
  bytes: bytes,
  requiresStorageAccess: false,
  samples: const <String>[],
);

String _releaseJson({
  required String version,
  required String digest,
  required int size,
  required String notes,
  bool prerelease = false,
  bool draft = false,
}) => jsonEncode(<String, dynamic>{
  'tag_name': 'v$version',
  'draft': draft,
  'prerelease': prerelease,
  'body': notes,
  'html_url':
      'https://github.com/yousseftuto14/the-golden-clean-android/releases/tag/v$version',
  'assets': <dynamic>[
    <String, dynamic>{
      'name': 'TheGoldenClean-$version.apk',
      'browser_download_url': 'https://example.com/TheGoldenClean-$version.apk',
      'digest': 'sha256:$digest',
      'size': size,
    },
  ],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. nettoyage contextuel', () {
    test('suggestions calculées uniquement sur des données réelles', () {
      final now = DateTime(2026, 11, 28, 10);
      final categories = <CleanCategory>[
        _category('caches', 200, 3),
        _category('tmp', 100, 1),
        _category('empty', 0, 0),
      ];
      final history = <FreedCleanEntry>[
        FreedCleanEntry(
          at: DateTime(2026, 11, 28, 10, 5),
          freedBytes: 200,
          deletedFiles: 3,
          categoryBytes: const <String, int>{'caches': 200},
        ),
      ];
      final suggestions = buildContextualSuggestions(
        categories: categories,
        now: now,
        freeStorageBytes: 1024,
        history: history,
        favoriteIds: const <String>['tmp'],
      );
      expect(suggestions.length, 2);
      expect(suggestions.first.categoryId, 'caches');
      expect(suggestions.first.reason, SuggestionReason.habit);
      expect(suggestions.first.bytes, 200);
      expect(suggestions.first.explanation, contains('10 h'));
      expect(suggestions.last.categoryId, 'tmp');
      expect(suggestions.last.reason, SuggestionReason.favorite);
    });

    test('espace libre faible : une suggestion avec la valeur mesurée', () {
      final suggestions = buildContextualSuggestions(
        categories: <CleanCategory>[_category('caches', 200, 3)],
        now: DateTime(2026, 11, 28, 10),
        freeStorageBytes: 512,
        history: const <FreedCleanEntry>[],
        favoriteIds: const <String>[],
      );
      expect(suggestions.length, 1);
      expect(suggestions.single.reason, SuggestionReason.lowStorage);
      expect(suggestions.single.explanation, contains('mesuré'));
    });

    test('aucune donnée réelle = aucune suggestion', () {
      final suggestions = buildContextualSuggestions(
        categories: <CleanCategory>[_category('caches', 0, 0)],
        now: DateTime(2026, 11, 28, 10),
        freeStorageBytes: 0,
        history: const <FreedCleanEntry>[],
        favoriteIds: const <String>[],
      );
      expect(suggestions, isEmpty);
    });
  });

  group('2. mode compact', () {
    test('préférence persistée et métriques réduites', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await CompactModeSettings.load();
      expect(CompactModeSettings.enabled.value, isFalse);
      await CompactModeSettings.setEnabled(true);
      await CompactModeSettings.load();
      expect(CompactModeSettings.enabled.value, isTrue);
      expect(
        compactMetrics(true).cardPadding,
        lessThan(compactMetrics(false).cardPadding),
      );
      expect(
        compactMetrics(true).iconSize,
        lessThan(compactMetrics(false).iconSize),
      );
      expect(kMinTouchTarget, 48.0);
    });

    testWidgets('cible 48 dp, tooltip et Semantics conservés en compact', (
      tester,
    ) async {
      await tester.pumpWidget(
        CompactModeScope(
          compact: true,
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: AccessibleButton(
                  label: 'NETTOYER',
                  icon: Icons.delete,
                  tooltip: 'Supprimer après confirmation',
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      );
      final button = find.byType(ElevatedButton);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      expect(find.byTooltip('Supprimer après confirmation'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Supprimer après confirmation'),
        findsOneWidget,
      );
    });
  });

  group('3. étiquettes personnalisées', () {
    test('validation stricte #RRGGBB et longueur', () {
      expect(normalizeCustomColor('#a1b2c3'), '#A1B2C3');
      expect(normalizeCustomColor('#abc'), isNull);
      expect(normalizeCustomColor('a1b2c3'), isNull);
      expect(normalizeCustomColor('#GGHHII'), isNull);
      expect(validateCustomLabel('Caches'), isNull);
      expect(validateCustomLabel('a' * 41), isNotNull);
    });

    test('JSON corrompu toléré et identifiants de catégorie intacts', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        kCustomLabelsKey:
            '[{"id":"caches","label":"Mes caches",'
            '"colorHex":"#AABBCC"},{"id":"bad","label":""},"oops"]',
      });
      await CustomLabels.load();
      expect(CustomLabels.entries.value.length, 1);
      expect(CustomLabels.labelFor('caches', 'Caches d’origine'), 'Mes caches');
      expect(CustomLabels.colorFor('caches'), const Color(0xFFAABBCC));
      expect(
        await CustomLabels.save('caches', 'Autre nom', '#ZZZZZZ'),
        isFalse,
      );
      expect(await CustomLabels.save('caches', 'Autre nom', '#112233'), isTrue);
      expect(CustomLabels.entries.value.keys.single, 'caches');
      expect(CustomLabels.labelFor('caches', ''), 'Autre nom');
    });

    test('export/import sans casser les anciennes clés', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await CustomLabels.load();
      await CustomLabels.save('old_apks', 'APK anciens', '#123456');

      final legacy = SettingsService.parseSettingsJson(
        jsonEncode(<String, dynamic>{'theme_mode': 0, 'haptic_enabled': false}),
      );
      expect(legacy.ok, isTrue);
      expect(legacy.ignored, isEmpty);
      expect(SettingsService.exportableKeys, contains(kCustomLabelsKey));

      final plan = SettingsService.parseSettingsJson(
        jsonEncode(<String, dynamic>{kCustomLabelsKey: CustomLabels.encode()}),
      );
      expect(plan.ok, isTrue);
      expect(
        SettingsService.labelFor(kCustomLabelsKey),
        contains('Étiquettes'),
      );
      await SettingsService.applySettings(plan);
      expect(CustomLabels.labelFor('old_apks', 'fallback'), 'APK anciens');
    });
  });

  group('4. commandes vocales', () {
    test('parseur FR : accents, ponctuation et commandes connues', () {
      expect(parseVoiceCommand('  ANALYSER ! '), VoiceCommand.analyze);
      expect(parseVoiceCommand('Nettoie le cache.'), VoiceCommand.cleanCache);
      expect(parseVoiceCommand('ouvre les outils'), VoiceCommand.openTools);
      expect(parseVoiceCommand('arrête !'), VoiceCommand.stop);
      expect(parseVoiceCommand(''), VoiceCommand.unknown);
      expect(parseVoiceCommand('fais le café'), VoiceCommand.unknown);
    });

    test('confirmation explicite et messages honnêtes', () {
      final cache = interpretVoiceText('nettoyer le cache');
      expect(cache.needsConfirmation, isTrue);
      expect(cache.message, contains('confirmation'));
      final stop = interpretVoiceText('arrêter');
      expect(stop.needsConfirmation, isFalse);
      expect(stop.message, contains('Aucune action'));
      expect(
        voiceCommandMessage(VoiceCommand.unknown, 'blabla'),
        contains('non reconnue'),
      );
    });

    testWidgets('service vocal absent : message clair, aucune action', (
      tester,
    ) async {
      const channel = MethodChannel(kVoiceChannel);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            return <String, dynamic>{
              'error': 'Aucun service vocal Android disponible.',
            };
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });
      await tester.pumpWidget(const MaterialApp(home: VoiceCommandScreen()));
      expect(find.text('ÉCOUTER'), findsOneWidget);
      await tester.tap(find.text('ÉCOUTER'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Aucun service vocal'), findsOneWidget);
    });
  });

  group('5. assistant de mise à jour', () {
    test(
      'deux dernières releases stables : données réelles uniquement',
      () async {
        final releasesJson = jsonEncode(<dynamic>[
          jsonDecode(
            _releaseJson(
              version: '3.18.0',
              digest: 'ab' * 32,
              size: 2048,
              notes: 'Notes réelles de la release',
            ),
          ),
          jsonDecode(
            _releaseJson(
              version: '3.19.0-beta.1',
              digest: 'cd' * 32,
              size: 4096,
              notes: 'Bêta exclue',
              prerelease: true,
            ),
          ),
          jsonDecode(
            _releaseJson(
              version: '3.16.0',
              digest: 'ef' * 32,
              size: 1024,
              notes: 'Release stable précédente',
            ),
          ),
        ]);
        final client = MockClient(
          (request) async => Response(releasesJson, 200),
        );
        final releases = await UpdateService.fetchRecentStableReleases(
          limit: 2,
          client: client,
        );
        expect(releases.map((release) => release.version), <String>[
          '3.18.0',
          '3.16.0',
        ]);
        expect(releases.first.sha256, 'ab' * 32);
        expect(releases.first.size, 2048);
        expect(releases.first.notes, contains('Notes réelles'));
        expect(releases.first.htmlUrl, startsWith('https://'));
        client.close();
      },
    );

    test('état vide hors réseau et réponse invalide', () async {
      final offline = MockClient((request) async => Response('', 500));
      expect(
        await UpdateService.fetchRecentStableReleases(client: offline),
        isEmpty,
      );
      offline.close();
      final invalid = MockClient(
        (request) async => Response('{"pas":"une liste"}', 200),
      );
      expect(
        await UpdateService.fetchRecentStableReleases(client: invalid),
        isEmpty,
      );
      invalid.close();
    });

    test(
      'régression updater stable : bêta et version déjà installée refusées',
      () async {
        final beta = MockClient((request) async {
          return Response(
            _releaseJson(
              version: '3.18.0',
              digest: '00' * 32,
              size: 10,
              notes: 'stable',
              prerelease: true,
            ),
            200,
          );
        });
        expect(
          await UpdateService.checkLatest(android: true, client: beta),
          isNull,
        );
        beta.close();

        final older = MockClient((request) async {
          return Response(
            _releaseJson(
              version: '3.16.0',
              digest: '11' * 32,
              size: 10,
              notes: 'stable',
            ),
            200,
          );
        });
        expect(
          await UpdateService.checkLatest(android: true, client: older),
          isNull,
        );
        older.close();

        final newer = MockClient((request) async {
          return Response(
            _releaseJson(
              version: '3.20.0',
              digest: '22' * 32,
              size: 10,
              notes: 'stable',
            ),
            200,
          );
        });
        final release = await UpdateService.checkLatest(
          android: true,
          client: newer,
        );
        expect(release, isNotNull);
        expect(release!.version, '3.20.0');
        expect(release.sha256, '22' * 32);
        newer.close();
      },
    );

    test('version courante et empreinte GPG inchangées', () {
      expect(AppConfig.version, '3.18.0');
      expect(
        AppConfig.gpgFingerprint,
        'DE5E0B8823480D26ED4573B877432C7527C78345',
      );
    });
  });
}
