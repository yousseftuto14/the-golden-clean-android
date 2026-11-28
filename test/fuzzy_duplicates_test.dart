import 'package:flutter_test/flutter_test.dart';

import 'package:youssef_tuto14/fuzzy_duplicates.dart';

void main() {
  test('normalisation des marqueurs de copie', () {
    expect(normalizeFileName('Photo (1).JPG'), 'photo.jpg');
    expect(normalizeFileName('Rapport - copie.pdf'), 'rapport.pdf');
    expect(normalizeFileName('Rapport (2) - Copie.pdf'), 'rapport.pdf');
  });

  test('Levenshtein et similarité réels', () {
    expect(levenshtein('kitten', 'sitting'), 3);
    expect(levenshtein('photo.jpg', 'photo.jpg'), 0);
    expect(nameSimilarity('photo.jpg', 'photo (1).jpg'), greaterThan(0.85));
    expect(nameSimilarity('photo.jpg', 'random.bin'), lessThan(0.5));
  });

  test('score de groupe conservateur', () {
    final score = groupSimilarity(<String>[
      'Rapport.pdf',
      'Rapport (1).pdf',
      'Rapport - copie.pdf',
    ]);
    expect(score, greaterThan(0.7));
    expect(scoreLabel(score).endsWith('%'), isTrue);
  });
}
