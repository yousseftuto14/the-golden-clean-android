import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:youssef_tuto14/config.dart';
import 'package:youssef_tuto14/download_records.dart';
import 'package:youssef_tuto14/photo_background.dart';
import 'package:youssef_tuto14/version_history.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('version courante et signature GPG', () {
    test('valeurs réelles fournies, aucune chaîne « non configurée »', () {
      expect(AppConfig.version, '3.17.0');
      expect(
        AppConfig.gpgFingerprint,
        'DE5E0B8823480D26ED4573B877432C7527C78345',
      );
      expect(
        AppConfig.gpgPublicKeyUrl,
        'https://github.com/yousseftuto14/the-golden-clean/releases/download/'
        'v5.6.0/TheGoldenClean-public-key.asc',
      );
      expect(AppConfig.gpgKeyUid, contains('The Golden Clean Release'));
      expect(AppConfig.gpgHonestNotice, contains('taille + SHA-256'));
      expect(AppConfig.gpgHonestNotice, contains('outil externe'));
    });

    test('URL de release construite depuis une version sûre', () {
      expect(
        AppConfig.releaseUrl('3.15.0'),
        'https://github.com/yousseftuto14/the-golden-clean-android/'
        'releases/tag/v3.15.0',
      );
    });
  });

  group('historique des versions', () {
    test('version extraite uniquement d’un nom de fichier', () {
      expect(
        VersionHistoryService.versionFromFileName('TheGoldenClean-3.15.0.apk'),
        '3.15.0',
      );
      expect(
        VersionHistoryService.versionFromFileName('update+20.apk'),
        isNull,
      );
      expect(
        VersionHistoryService.versionFromFileName('../../3.15.0/evil.apk'),
        '3.15.0',
      );
    });

    test('entrée sans fichier n’a pas de lien de release inventé', () {
      const entry = VersionEntry(
        version: 'inconnue',
        path: '',
        bytes: 0,
        sha256: '',
        at: null,
        state: 'Version installée',
        source: 'système local',
      );
      expect(entry.releaseUrl, isNull);
      expect(entry.hasFile, isFalse);
    });

    test(
      'trace SharedPreferences corrompue ignorée, valide conservée',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          DownloadRecordStore.prefKey:
              '[{"path":""},{"path":"/tmp/a.apk",'
              '"version":"3.14.0","bytes":12,"sha256":"abc",'
              '"downloadedAt":"2026-11-28T10:00:00.000Z"},'
              '"texte-invalide"]',
        });
        final records = await DownloadRecordStore.load();
        expect(records.length, 1);
        expect(records.single.version, '3.14.0');
        expect(records.single.bytes, 12);

        await DownloadRecordStore.record(
          DownloadRecord(
            path: '/tmp/b.apk',
            version: '3.15.0',
            bytes: 20,
            sha256: 'def',
            downloadedAt: DateTime(2026, 11, 28, 11),
          ),
        );
        final after = await DownloadRecordStore.load();
        expect(after.length, 2);
        expect(after.first.version, '3.15.0');
      },
    );
  });

  group('thème photo sans dépendance', () {
    test('seules les Uri et chemins locaux sont acceptés', () {
      expect(
        PhotoBackgroundSettings.isValid('/storage/emulated/0/DCIM/a.jpg'),
        isTrue,
      );
      expect(PhotoBackgroundSettings.isValid('file:///storage/a.jpg'), isTrue);
      expect(PhotoBackgroundSettings.isValid('content://media/123'), isTrue);
      expect(PhotoBackgroundSettings.isValid('https://exemple/a.jpg'), isFalse);
      expect(PhotoBackgroundSettings.isValid(''), isFalse);
      expect(
        PhotoBackgroundSettings.localFilePath('content://media/123'),
        isNull,
      );
      expect(
        PhotoBackgroundSettings.localFilePath('file:///storage/a.jpg'),
        '/storage/a.jpg',
      );
    });

    test('contraste déterministe calculé depuis la luminance', () {
      expect(PhotoContrastHelper.useDarkText(0.9), isTrue);
      expect(PhotoContrastHelper.useDarkText(0.1), isFalse);
      expect(PhotoContrastHelper.useDarkText(0.55), isFalse);
      expect(
        PhotoContrastHelper.textFor(0.9).computeLuminance() <
            PhotoContrastHelper.textFor(0.1).computeLuminance(),
        isTrue,
      );
      expect(
        PhotoContrastHelper.veilFor(0.9).computeLuminance() >
            PhotoContrastHelper.veilFor(0.1).computeLuminance(),
        isTrue,
      );
    });
  });
}
