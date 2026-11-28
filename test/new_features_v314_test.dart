import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:youssef_tuto14/clean_history.dart';
import 'package:youssef_tuto14/heatmap.dart';
import 'package:youssef_tuto14/models.dart';
import 'package:youssef_tuto14/settings_history.dart';
import 'package:youssef_tuto14/trash.dart';
import 'package:youssef_tuto14/tree_browser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('statistiques horaires réelles', () {
    test('24 buckets, heures exactes, zéro ailleurs', () {
      final hours = buildHourlyDistribution(<FreedCleanEntry>[
        FreedCleanEntry(
          at: DateTime(2026, 11, 28, 3, 12),
          freedBytes: 100,
          deletedFiles: 2,
        ),
        FreedCleanEntry(
          at: DateTime(2026, 11, 28, 3, 59),
          freedBytes: 50,
          deletedFiles: 1,
        ),
        FreedCleanEntry(
          at: DateTime(2026, 11, 28, 23, 1),
          freedBytes: 7,
          deletedFiles: 0,
        ),
      ]);
      expect(hours.length, 24);
      expect(hours[3].freedBytes, 150);
      expect(hours[3].cleanCount, 2);
      expect(hours[3].deletedFiles, 3);
      expect(hours[23].freedBytes, 7);
      expect(hours.where((h) => h.isEmpty).length, 22);
      expect(
        hours.fold<int>(0, (sum, h) => sum + h.freedBytes),
        157,
      );
    });

    test('historique vide : 24 heures à zéro et aucun gain inventé', () {
      final hours = buildHourlyDistribution(const <FreedCleanEntry>[]);
      expect(hours.length, 24);
      expect(hours.every((h) => h.isEmpty), isTrue);
      expect(hours.fold<int>(0, (sum, h) => sum + h.freedBytes), 0);
    });
  });

  group('historique des réglages', () {
    test('normalisation stricte des valeurs', () {
      expect(normalizeSettingValue(true), 'true');
      expect(normalizeSettingValue(0), '0');
      expect(normalizeSettingValue('fr'), 'fr');
      expect(normalizeSettingValue(<String>['a', 'b']), 'a|b');
      expect(normalizeSettingValue(<String>['a', 'b|c']), 'a');
      expect(normalizeSettingValue(null), isNull);
      expect(normalizeSettingValue(Object()), isNull);
      expect(
        normalizeSettingValue('x' * (kSettingValueMaxLength + 1)),
        isNull,
      );
    });

    test('rotation et validation des entrées corrompues', () {
      final now = DateTime(2026, 11, 28, 10);
      final entries = List<SettingChange>.generate(105, (i) {
        return SettingChange(
          at: now.add(Duration(minutes: i)),
          key: 'cle_$i',
          oldValue: 'a',
          newValue: 'b',
          source: 'test',
        );
      });
      final rotated = rotateSettingsHistory(entries);
      expect(rotated.length, kSettingsHistoryMaxEntries);
      expect(rotated.first.key, 'cle_5');
      expect(rotated.last.key, 'cle_104');

      expect(
        SettingChange.tryFromJson(<String, dynamic>{
          'at': 'pas-une-date',
          'key': 'x',
        }),
        isNull,
      );
      final valid = SettingChange.tryFromJson(<String, dynamic>{
        'at': now.toIso8601String(),
        'key': 'theme_mode',
        'oldValue': '0',
        'newValue': '1',
        'source': 'apparence',
      });
      expect(valid, isNotNull);
      expect(valid!.newValue, '1');
      expect(valid.at.toIso8601String(), now.toIso8601String());
    });

    test('exports TXT, JSON et CSV avec échappement de formule', () {
      final entry = SettingChange(
        at: DateTime(2026, 11, 28, 10, 30),
        key: 'cle',
        oldValue: '=CMD()',
        newValue: 'a"b',
        source: 'test',
      );
      expect(csvSettingCell('=1+1'), '"\'=1+1"');
      expect(csvSettingCell('a"b'), '"a""b"');
      expect(csvSettingCell(null), '""');

      final txt = formatSettingsHistoryTxt(<SettingChange>[entry]);
      expect(txt, contains('horodatage ISO | clé'));
      expect(txt, contains('cle | =CMD() -> a"b | test'));
      final json = formatSettingsHistoryJson(<SettingChange>[entry]);
      expect(json, contains('"source":"test"'));
      final csv = formatSettingsHistoryCsv(<SettingChange>[entry]);
      expect(
        csv,
        contains('"\'=CMD()"'),
      );
      expect(formatSettingsHistory('txt', <SettingChange>[entry]), txt);
    });

    test('enregistrement persistant avec clé, valeurs et source', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final history = SettingsHistory();
      await history.load();
      await history.record(
        key: 'theme_mode',
        oldValue: 0,
        newValue: 1,
        source: 'apparence',
      );
      await history.record(
        key: 'theme_mode',
        oldValue: 1,
        newValue: 1,
        source: 'apparence',
      );
      expect(history.entries.length, 1);
      expect(history.entries.single.oldValue, '0');
      expect(history.entries.single.newValue, '1');
      expect(history.entries.single.source, 'apparence');
      expect(DateTime.tryParse(history.entries.single.at.toIso8601String()),
          isNotNull);

      final reloaded = SettingsHistory();
      await reloaded.load();
      expect(reloaded.entries.length, 1);
      expect(reloaded.entries.single.key, 'theme_mode');
    });
  });

  group('corbeille applicative', () {
    test('résumé exact et message honnête', () {
      final summary = summarizeTrash(<TrashItem>[
        const TrashItem(name: 'a', size: 10, origin: '/x/a'),
        const TrashItem(name: 'b', size: 5, origin: '/x/b'),
      ]);
      expect(summary.count, 2);
      expect(summary.bytes, 15);
      expect(summarizeTrash(const <TrashItem>[]).isEmpty, isTrue);
      expect(kTrashHonestNotice, contains("Android n'a pas de corbeille globale"));
      expect(kTrashHonestNotice, contains('dépendent du fournisseur'));
    });

    test('analyse défensive des données natives', () {
      final item = TrashItem.fromMap(<String, dynamic>{
        'name': 'x',
        'size': 12,
        'origin': '/storage/x',
        'storedAtMs': 1700000000000,
      });
      expect(item.size, 12);
      expect(item.storedAt, isNotNull);
      expect(
        TrashEmptyResult.fromMap(<String, dynamic>{
          'ok': true,
          'count': 1,
          'freedBytes': 12,
          'failed': <dynamic>[],
        }).freedBytes,
        12,
      );
    });
  });

  group('carte thermique', () {
    test('tuiles proportionnelles aux octets réels', () {
      final folders = <TreeFolderSize>[
        const TreeFolderSize(id: 'a', name: 'A', bytes: 300, files: 3),
        const TreeFolderSize(id: 'b', name: 'B', bytes: 100, files: 1),
        const TreeFolderSize(id: 'c', name: 'C', bytes: 0, files: 0),
      ];
      final tiles = buildHeatmapTiles(
        folders,
        width: 400,
        height: 200,
      );
      expect(tiles.length, 2);
      expect(tiles.first.name, 'A');
      expect(heatmapTotalBytes(tiles), 400);
      expect(
        tiles.fold<double>(0, (sum, tile) => sum + tile.width * tile.height),
        closeTo(400 * 200, 0.01),
      );
    });

    test('limites strictes et dimensions invalides', () {
      expect(
        buildHeatmapTiles(
          const <TreeFolderSize>[],
          width: 400,
          height: 200,
        ),
        isEmpty,
      );
      expect(
        buildHeatmapTiles(
          const <TreeFolderSize>[],
          width: 0,
          height: 200,
        ),
        isEmpty,
      );
      final many = List<TreeFolderSize>.generate(
        30,
        (i) => TreeFolderSize(
          id: '$i',
          name: 'D$i',
          bytes: 100 - i,
          files: 1,
        ),
      );
      final tiles = buildHeatmapTiles(
        many,
        width: 300,
        height: 300,
        maxTiles: 99,
      );
      expect(tiles.length, kHeatmapMaxTiles);
    });
  });

  group('arborescence SAF', () {
    test('whitelist stricte sur nom, URI et chemin absolu', () {
      const whitelist = <String>[
        '/storage/emulated/0/DCIM/Photo.jpg',
        'Important.pdf',
      ];
      expect(
        isTreeItemProtected(
          name: 'Photo.jpg',
          uri: 'content://tree/DCIM/Photo.jpg',
          whitelist: whitelist,
        ),
        isTrue,
      );
      expect(
        isTreeItemProtected(
          name: 'Important.pdf',
          uri: 'content://tree/Docs/Important.pdf',
          whitelist: whitelist,
        ),
        isTrue,
      );
      expect(
        isTreeItemProtected(
          name: 'Autre.pdf',
          uri: 'content://tree/Docs/Autre.pdf',
          whitelist: whitelist,
        ),
        isFalse,
      );
    });

    test('résumé de sélection et analyse des réponses natives', () {
      final summary = summarizeTreeSelection(<TreeNode>[
        const TreeNode(
          uri: 'u1',
          name: 'a',
          isDir: false,
          size: 10,
          modified: 0,
        ),
        const TreeNode(
          uri: 'u2',
          name: 'b',
          isDir: false,
          size: 20,
          modified: 0,
        ),
      ]);
      expect(summary.count, 2);
      expect(summary.bytes, 30);

      final result = TreeActionResult.fromMap(<String, dynamic>{
        'moved': <dynamic>[
          <String, dynamic>{
            'uri': 'u1',
            'parentUri': 'p',
            'name': 'a',
            'size': 10,
          },
        ],
        'skipped': 1,
        'failed': <dynamic>[
          <String, dynamic>{'uri': '', 'reason': 'refusé'},
        ],
        'quarantineUri': 'q',
        'rootUri': 'r',
      });
      expect(result.ok, isTrue);
      expect(result.movedBytes, 10);
      expect(result.failed, <String>['refusé']);
      expect(
        TreeQuarantined.tryFromJson(<String, dynamic>{'uri': ''}),
        isNull,
      );
      final list = TreeListResult.fromMap(<String, dynamic>{
        'items': <dynamic>[
          <String, dynamic>{'uri': '', 'name': 'invalide'},
          <String, dynamic>{
            'uri': 'u3',
            'name': 'valide',
            'isDir': false,
            'size': 4,
            'modified': 1,
          },
        ],
        'truncated': false,
      });
      expect(list.items.length, 1);
      expect(list.items.single.name, 'valide');
    });
  });
}
