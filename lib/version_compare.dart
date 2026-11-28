import 'package:flutter/foundation.dart';

import 'models.dart';

/// Données réellement présentes : soit la release GitHub lue par
/// [UpdateService.checkLatest], soit un APK téléchargé et enregistré localement.
/// Aucune valeur n'est devinée : une information absente est affichée comme telle.
@immutable
class ReleaseSnapshot {
  final String version;
  final String notes;
  final int sizeBytes;
  final String sha256;
  final String source;

  const ReleaseSnapshot({
    required this.version,
    required this.notes,
    required this.sizeBytes,
    required this.sha256,
    required this.source,
  });

  factory ReleaseSnapshot.fromRelease(ReleaseInfo release) => ReleaseSnapshot(
        version: release.version,
        notes: release.notes,
        sizeBytes: release.size,
        sha256: release.sha256,
        source: 'Release GitHub',
      );

  String get sizeLabel => sizeBytes > 0 ? '$sizeBytes octets' : 'Non publié';
  String get shaLabel => sha256.trim().isEmpty ? 'Non publié' : sha256;
  String get notesLabel => notes.trim().isEmpty ? 'Aucune note publiée' : notes;
}

@immutable
class VersionComparisonRow {
  final String label;
  final String left;
  final String right;
  final bool identical;

  const VersionComparisonRow({
    required this.label,
    required this.left,
    required this.right,
    required this.identical,
  });
}

/// Comparaison côte à côte, pure et déterministe. Les champs manquants ne sont
/// jamais remplacés par une valeur inventée.
List<VersionComparisonRow> compareReleases(
  ReleaseSnapshot left,
  ReleaseSnapshot right,
) {
  List<VersionComparisonRow> row(String label, String a, String b) =>
      <VersionComparisonRow>[
        VersionComparisonRow(label: label, left: a, right: b, identical: a == b),
      ];
  return <VersionComparisonRow>[
    ...row('Version', left.version, right.version),
    ...row('Notes', left.notesLabel, right.notesLabel),
    ...row('Taille', left.sizeLabel, right.sizeLabel),
    ...row('SHA-256', left.shaLabel, right.shaLabel),
    ...row('Source', left.source, right.source),
  ];
}
