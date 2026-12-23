// Minutage estimé des paroles (remplissage mot à mot, intermèdes).
import 'package:anymusic/features/lyrics/lyrics_timing.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:flutter_test/flutter_test.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

void main() {
  final lyrics = SongLyrics(
    synced: true,
    lines: [
      LyricLine(start: s(1), text: 'Un deux trois'),
      LyricLine(start: s(3), text: 'Quatre'),
      LyricLine(start: s(20), text: 'Cinq six'),
    ],
  );

  test('mots répartis dans la fenêtre chantée de la ligne', () {
    final items = buildTimedLyrics(lyrics);
    final first = items.first as TimedLine;
    expect(first.words.map((w) => w.text), ['Un', 'deux', 'trois']);
    expect(first.words.first.start, s(1));
    expect(
      first.words.last.end,
      s(1) + estimatedSungDuration('Un deux trois'.length),
    );
    expect(first.words.last.end, lessThanOrEqualTo(s(3)));
    expect(first.words[1].progressAt(first.words[1].start), 0);
    expect(first.words[1].progressAt(first.words[1].end), 1);
  });

  test('long silence : intermède entre deux lignes', () {
    final items = buildTimedLyrics(lyrics);
    expect(items.map((i) => i.runtimeType), [
      TimedLine,
      TimedLine,
      Interlude,
      TimedLine,
    ]);
    final gap = items[2];
    expect(gap.start, greaterThan(s(3)));
    expect(gap.end, lessThan(s(20)));
  });

  test('intro longue : intermède avant la première ligne', () {
    final items = buildTimedLyrics(
      SongLyrics(
        synced: true,
        lines: [LyricLine(start: s(12), text: 'Enfin')],
      ),
    );
    expect(items.first, isA<Interlude>());
  });

  test('élément courant', () {
    final items = buildTimedLyrics(lyrics);
    expect(activeItemIndex(items, s(0.5)), -1);
    expect(activeItemIndex(items, s(2)), 0);
    expect(activeItemIndex(items, s(10)), 2);
    expect(activeItemIndex(items, s(21)), 3);
  });

  test('paroles non synchronisées : aucun minutage', () {
    expect(
      buildTimedLyrics(
        const SongLyrics(
          synced: false,
          lines: [LyricLine(start: Duration.zero, text: 'x')],
        ),
      ),
      isEmpty,
    );
  });
}
