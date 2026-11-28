import 'dart:io';

import 'package:flutter/foundation.dart';

import 'services.dart';

enum BenchmarkStage { write, read, cpu }

/// Mesures brutes : aucune note, aucun score comparatif, aucune estimation.
@immutable
class BenchmarkResult {
  final int sizeMb;
  final int writtenBytes;
  final int readBytes;
  final double writeSeconds;
  final double readSeconds;
  final double writeMegabytesPerSecond;
  final double readMegabytesPerSecond;
  final double cpuSeconds;
  final int cpuIterations;
  final int cpuChecksum;

  const BenchmarkResult({
    required this.sizeMb,
    required this.writtenBytes,
    required this.readBytes,
    required this.writeSeconds,
    required this.readSeconds,
    required this.writeMegabytesPerSecond,
    required this.readMegabytesPerSecond,
    required this.cpuSeconds,
    required this.cpuIterations,
    required this.cpuChecksum,
  });

  bool get sizeMatches => writtenBytes == readBytes && readBytes == sizeMb * 1048576;

  String get summary =>
      'Écriture : ${writeSeconds.toStringAsFixed(2)} s · '
      '${writeMegabytesPerSecond.toStringAsFixed(1)} Mo/s\n'
      'Lecture : ${readSeconds.toStringAsFixed(2)} s · '
      '${readMegabytesPerSecond.toStringAsFixed(1)} Mo/s\n'
      'CPU ($cpuIterations itérations, compute) : '
      '${cpuSeconds.toStringAsFixed(2)} s · contrôle $cpuChecksum\n'
      'Octets écrits : $writtenBytes · relus : $readBytes '
      '(${sizeMatches ? 'taille conforme' : 'taille différente'})\n'
      '1 Mo = 1 048 576 octets. Aucun score comparatif.';
}

class BenchmarkCancelled implements Exception {
  const BenchmarkCancelled();

  @override
  String toString() => 'Benchmark annulé : fichier temporaire supprimé.';
}

/// Boucle CPU réelle, exécutée dans un isolate via `compute()`.
int _cpuChunk(int seed) {
  var value = seed ^ 0x9E3779B9;
  for (var i = 0; i < 500000; i++) {
    value = (value * 1664525 + 1013904223) & 0xFFFFFFFF;
  }
  return value;
}

/// Micro-benchmark local. Le fichier temporaire est toujours supprimé, y
/// compris en cas d'annulation ou d'erreur. Aucun autre dossier n'est lu.
class BenchmarkService {
  BenchmarkService._();

  static const List<int> sizeOptions = <int>[8, 32];
  static const int _chunkBytes = 1024 * 1024;
  static const int _cpuChunks = 8;

  static Future<BenchmarkResult> run({
    required int sizeMb,
    required bool Function() isCancelled,
    void Function(BenchmarkStage stage, int done)? onProgress,
  }) async {
    if (!sizeOptions.contains(sizeMb)) {
      throw ArgumentError.value(sizeMb, 'sizeMb', 'Taille non autorisée');
    }
    final base = await StatsService.getDownloadsDirectory();
    final dir = Directory(
      '$base${Platform.pathSeparator}The Golden Clean'
      '${Platform.pathSeparator}benchmark',
    );
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File(
      '${dir.path}${Platform.pathSeparator}bench_'
      '${DateTime.now().millisecondsSinceEpoch}.bin',
    );
    final total = sizeMb * 1048576;
    var written = 0;
    var read = 0;

    try {
      if (isCancelled()) throw const BenchmarkCancelled();

      // Écriture par blocs d'1 Mo, sans charger tout le fichier en mémoire.
      final chunk = List<int>.filled(_chunkBytes, 0x5A, growable: false);
      final writeWatch = Stopwatch()..start();
      final sink = file.openWrite();
      try {
        while (written < total) {
          if (isCancelled()) throw const BenchmarkCancelled();
          final count = written + _chunkBytes <= total ? _chunkBytes : total - written;
          sink.add(count == _chunkBytes ? chunk : chunk.sublist(0, count));
          written += count;
          onProgress?.call(BenchmarkStage.write, written);
        }
      } finally {
        await sink.close();
      }
      writeWatch.stop();

      // Lecture par flux, avec comptage réel des octets.
      final readWatch = Stopwatch()..start();
      await for (final bytes in file.openRead()) {
        if (isCancelled()) throw const BenchmarkCancelled();
        read += bytes.length;
        onProgress?.call(
          BenchmarkStage.read,
          read > total ? total : read,
        );
      }
      readWatch.stop();

      // Boucle CPU découpée : annulable entre chaque tranche.
      if (isCancelled()) throw const BenchmarkCancelled();
      var checksum = 0;
      final cpuWatch = Stopwatch()..start();
      for (var i = 0; i < _cpuChunks; i++) {
        if (isCancelled()) throw const BenchmarkCancelled();
        checksum = await compute(_cpuChunk, checksum);
        onProgress?.call(BenchmarkStage.cpu, i + 1);
      }
      cpuWatch.stop();

      final writeSeconds = writeWatch.elapsedMicroseconds / 1000000.0;
      final readSeconds = readWatch.elapsedMicroseconds / 1000000.0;
      return BenchmarkResult(
        sizeMb: sizeMb,
        writtenBytes: written,
        readBytes: read,
        writeSeconds: writeSeconds,
        readSeconds: readSeconds,
        writeMegabytesPerSecond:
            writeSeconds > 0 ? sizeMb / writeSeconds : 0.0,
        readMegabytesPerSecond:
            readSeconds > 0 ? sizeMb / readSeconds : 0.0,
        cpuSeconds: cpuWatch.elapsedMicroseconds / 1000000.0,
        cpuIterations: 500000 * _cpuChunks,
        cpuChecksum: checksum,
      );
    } finally {
      try {
        if (await file.exists()) await file.delete();
      } catch (e) {
        debugPrint('BenchmarkService: suppression du fichier impossible: $e');
      }
      try {
        final remaining = await dir.list().toList();
        if (remaining.isEmpty) await dir.delete();
      } catch (_) {
        // Un dossier vide reste sans conséquence ; aucun fichier n'est laissé.
      }
    }
  }
}
