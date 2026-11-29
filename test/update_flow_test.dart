import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:youssef_tuto14/config.dart';
import 'package:youssef_tuto14/download_records.dart';
import 'package:youssef_tuto14/models.dart';
import 'package:youssef_tuto14/services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(AppConfig.channel);
  const downloadUrl = 'https://example.com/TheGoldenClean-3.16.0.apk';
  late Directory tempRoot;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tempRoot = await Directory.systemTemp.createTemp('gc_update_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getDownloadsDirectory') return tempRoot.path;
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  String releaseJson({
    required bool prerelease,
    required String digest,
    required int size,
  }) {
    return jsonEncode(<String, dynamic>{
      'tag_name': 'v3.19.0',
      'draft': false,
      'prerelease': prerelease,
      'body': 'Release stable',
      'html_url': 'https://github.com/yousseftuto14/the-golden-clean-android/releases/tag/v3.19.0',
      'assets': <dynamic>[
        <String, dynamic>{
          'name': 'TheGoldenClean-3.19.0.apk',
          'browser_download_url': downloadUrl,
          'digest': 'sha256:$digest',
          'size': size,
        },
      ],
    });
  }

  test(
    'checkLatest refuse une pré-release et lit une release stable',
    () async {
      final stable = MockClient((request) async {
        return Response(
          releaseJson(prerelease: false, digest: '00' * 32, size: 10),
          200,
        );
      });
      final release = await UpdateService.checkLatest(
        android: true,
        client: stable,
      );
      expect(release, isNotNull);
      expect(release!.version, '3.19.0');
      expect(release.sha256, '00' * 32);
      expect(release.assetName, 'TheGoldenClean-3.19.0.apk');
      stable.close();

      final beta = MockClient((request) async {
        return Response(
          releaseJson(prerelease: true, digest: '11' * 32, size: 10),
          200,
        );
      });
      expect(
        await UpdateService.checkLatest(android: true, client: beta),
        isNull,
      );
      beta.close();
    },
  );

  test(
    'download vérifie taille + SHA-256 et enregistre une trace réelle',
    () async {
      final bytes = List<int>.filled(2048, 7);
      final digest = sha256.convert(bytes).toString();
      final progress = <double>[];
      final client = MockClient((request) async {
        return Response(String.fromCharCodes(bytes), 200);
      });

      final release = ReleaseInfo(
        version: '3.16.0',
        notes: 'stable',
        assetName: 'TheGoldenClean-3.16.0.apk',
        downloadUrl: downloadUrl,
        sha256: digest,
        size: bytes.length,
        htmlUrl: 'https://github.com/release',
      );
      final path = await UpdateService.download(
        release,
        onProgress: progress.add,
        client: client,
      );
      final file = File(path);
      expect(await file.exists(), isTrue);
      expect(await file.length(), bytes.length);
      expect(await UpdateService.sha256OfFile(file), digest);
      expect(progress.last, 1.0);

      final records = await DownloadRecordStore.load();
      expect(records.length, 1);
      expect(records.single.version, '3.16.0');
      expect(records.single.sha256, digest);
      expect(records.single.bytes, bytes.length);
      client.close();

      // Le fichier vérifié est réutilisé sans deuxième téléchargement.
      var calls = 0;
      final reused = MockClient((request) async {
        calls++;
        return Response('erreur', 500);
      });
      final again = await UpdateService.download(release, client: reused);
      expect(again, path);
      expect(calls, 0);
      reused.close();
    },
  );

  test(
    'digest invalide : téléchargement refusé, .part supprimé, aucune trace',
    () async {
      final bytes = List<int>.filled(1024, 3);
      final client = MockClient((request) async {
        return Response(String.fromCharCodes(bytes), 200);
      });
      final release = ReleaseInfo(
        version: '3.16.0',
        notes: 'stable',
        assetName: 'TheGoldenClean-3.16.0.apk',
        downloadUrl: downloadUrl,
        sha256: 'ff' * 32,
        size: bytes.length,
        htmlUrl: 'https://github.com/release',
      );
      expect(
        () => UpdateService.download(release, client: client),
        throwsA(isA<FormatException>()),
      );
      final part = File(
        '${tempRoot.path}${Platform.pathSeparator}The Golden Clean'
        '${Platform.pathSeparator}TheGoldenClean-3.16.0.apk.part',
      );
      expect(await part.exists(), isFalse);
      expect(await DownloadRecordStore.load(), isEmpty);
      client.close();
    },
  );
}
