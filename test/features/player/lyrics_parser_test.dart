// Tests du parseur LRC et du calcul de ligne courante (Lot J) — TDD :
// ecrit AVANT lib/features/player/lyrics_controller.dart.
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseLrc', () {
    test('lignes horodatees triees, texte nettoye', () {
      final lines = parseLrc(
        '[00:07.13] Caught in a landslide\n'
        '[00:00.15] Is this the real life?\n'
        '[00:14.77] Open your eyes\n',
      );

      expect(lines.length, 3);
      expect(lines[0].text, 'Is this the real life?');
      expect(lines[0].start, const Duration(milliseconds: 150));
      expect(lines[1].text, 'Caught in a landslide');
      expect(lines[1].start, const Duration(seconds: 7, milliseconds: 130));
      expect(lines[2].start, const Duration(seconds: 14, milliseconds: 770));
    });

    test('lignes sans horodatage ni vides ignorees', () {
      final lines = parseLrc(
        'Is this the real life?\n'
        '[00:07.13] Caught in a landslide\n'
        '\n'
        '[00:14.77]   \n'
        '[00:20.00] Open your eyes\n',
      );

      expect(lines.length, 2);
      expect(lines[0].text, 'Caught in a landslide');
      expect(lines[1].text, 'Open your eyes');
    });

    test('format mm:ss.d (un seul chiffre de centieme) supporte', () {
      final lines = parseLrc('[01:02.5] Hello');

      expect(lines.single.start, const Duration(seconds: 62, milliseconds: 500));
      expect(lines.single.text, 'Hello');
    });

    test('chaine vide → aucune ligne', () {
      expect(parseLrc(''), isEmpty);
    });
  });

  group('currentLyricLine', () {
    final lines = parseLrc(
      '[00:00.00] A\n[00:10.00] B\n[00:20.00] C',
    );

    test('avant la deuxieme ligne → 0', () {
      expect(currentLyricLine(lines, Duration.zero), 0);
      expect(
        currentLyricLine(lines, const Duration(seconds: 9)),
        0,
      );
    });

    test('a l horodatage exact → cette ligne', () {
      expect(
        currentLyricLine(lines, const Duration(seconds: 10)),
        1,
      );
      expect(
        currentLyricLine(lines, const Duration(seconds: 25)),
        2,
      );
    });

    test('liste vide → -1 (aucune ligne a surligner)', () {
      expect(currentLyricLine(const [], Duration.zero), -1);
    });
  });
}
