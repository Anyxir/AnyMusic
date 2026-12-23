/// Minutage des paroles pour l'affichage « karaoké » (inspiré du rendu de
/// Spicy Lyrics, réimplémenté pour AnyMusic).
///
/// LRCLIB ne donne que le début de chaque ligne. Pour faire avancer le
/// remplissage mot à mot, la durée chantée d'une ligne est ESTIMÉE (longueur
/// du texte, bornée par le début de la ligne suivante) puis répartie entre
/// les mots au prorata de leur longueur. Un long silence entre deux lignes
/// devient un intermède (trois points qui se remplissent).
library;

import 'package:anymusic/features/player/lyrics_controller.dart';

/// Un mot et sa fenêtre de chant estimée.
class TimedWord {
  const TimedWord(this.text, this.start, this.end);

  final String text;
  final Duration start;
  final Duration end;

  /// Avancement 0..1 du mot à [t].
  double progressAt(Duration t) => _progress(t, start, end);
}

/// Élément affiché : une ligne chantée ou un intermède.
sealed class LyricItem {
  const LyricItem(this.start, this.end);

  final Duration start;
  final Duration end;

  bool isActiveAt(Duration t) => t >= start && t < end;
  double progressAt(Duration t) => _progress(t, start, end);
}

class TimedLine extends LyricItem {
  const TimedLine({
    required Duration start,
    required Duration end,
    required this.text,
    required this.words,
    required this.lineIndex,
  }) : super(start, end);

  final String text;
  final List<TimedWord> words;

  /// Index dans [SongLyrics.lines].
  final int lineIndex;
}

class Interlude extends LyricItem {
  const Interlude(super.start, super.end);
}

/// Silence au-delà duquel un intermède s'affiche.
const Duration kInterludeMin = Duration(seconds: 5);

double _progress(Duration t, Duration start, Duration end) {
  final total = end.inMicroseconds - start.inMicroseconds;
  if (total <= 0) return t >= end ? 1 : 0;
  return ((t.inMicroseconds - start.inMicroseconds) / total).clamp(0.0, 1.0);
}

/// Durée chantée estimée d'une ligne de [chars] caractères.
Duration estimatedSungDuration(int chars) =>
    Duration(milliseconds: (chars * 85 + 700).clamp(1200, 9000));

/// Construit les éléments minutés de paroles synchronisées.
/// [songEnd] : durée du morceau si connue (borne de la dernière ligne).
List<LyricItem> buildTimedLyrics(SongLyrics lyrics, {Duration? songEnd}) {
  if (!lyrics.synced || lyrics.lines.isEmpty) return const [];
  final items = <LyricItem>[];
  final lines = lyrics.lines;

  if (lines.first.start >= kInterludeMin) {
    items.add(
      Interlude(
        Duration.zero,
        lines.first.start - const Duration(milliseconds: 200),
      ),
    );
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final next = i + 1 < lines.length
        ? lines[i + 1].start
        : (songEnd ?? line.start + const Duration(seconds: 30));
    final gap = next - line.start;
    final estimate = estimatedSungDuration(line.text.length);
    final sung = gap < estimate ? gap : estimate;
    // La ligne reste « courante » jusqu'à la suivante, sauf intermède.
    final hasInterlude = gap - sung >= kInterludeMin;
    final lineEnd = hasInterlude ? line.start + sung : next;
    items.add(
      TimedLine(
        start: line.start,
        end: lineEnd,
        text: line.text,
        words: _splitWords(line.text, line.start, line.start + sung),
        lineIndex: i,
      ),
    );
    if (hasInterlude && i + 1 < lines.length) {
      items.add(
        Interlude(line.start + sung, next - const Duration(milliseconds: 200)),
      );
    }
  }
  return items;
}

List<TimedWord> _splitWords(String text, Duration start, Duration end) {
  final parts = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (parts.isEmpty) return const [];
  // Poids : longueur du mot + une respiration fixe entre les mots.
  final weights = [for (final w in parts) w.length + 2];
  final total = weights.fold<int>(0, (a, b) => a + b);
  final span = end.inMicroseconds - start.inMicroseconds;
  final words = <TimedWord>[];
  var acc = 0;
  for (var i = 0; i < parts.length; i++) {
    final s = start + Duration(microseconds: span * acc ~/ total);
    acc += weights[i];
    final e = start + Duration(microseconds: span * acc ~/ total);
    words.add(TimedWord(parts[i], s, e));
  }
  return words;
}

/// Index de l'élément courant à [t] : le dernier élément commencé ; -1 avant
/// le premier.
int activeItemIndex(List<LyricItem> items, Duration t) {
  var current = -1;
  for (var i = 0; i < items.length; i++) {
    if (items[i].start <= t) {
      current = i;
    } else {
      break;
    }
  }
  return current;
}
