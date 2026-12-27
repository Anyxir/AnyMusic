/// Minutage des paroles pour l'affichage « karaoké » (inspiré du rendu de
/// Spicy Lyrics, réimplémenté pour AnyMusic).
///
/// La source des paroles ne donne que le début de chaque ligne. Pour faire avancer le
/// remplissage mot à mot, la durée chantée d'une ligne est ESTIMÉE (longueur
/// du texte, bornée par le début de la ligne suivante) puis répartie entre
/// les mots au prorata de leur longueur. Un long silence entre deux lignes
/// devient un intermède (trois points qui se remplissent).
library;

import 'dart:math' as math;

import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

/// Un mot et sa fenêtre de chant estimée.
class TimedWord {
  const TimedWord(this.text, this.start, this.end);

  final String text;
  final Duration start;
  final Duration end;

  /// Avancement 0..1 du mot à [t].
  double progressAt(Duration t) => _progress(t, start, end);

  /// Mot tenu : il ondule tant qu'il dure.
  bool get held => end - start >= kHeldWord && text.length > 1;

  /// Force du chant à [t], de 0 (au repos) à 1 (mot à son plus grand) :
  /// montée vive pendant le mot, retour en douceur après lui.
  double strengthAt(Duration t) {
    if (t <= start) return 0;
    if (t < end) {
      final rise = (progressAt(t) / 0.55).clamp(0.0, 1.0);
      return 1 - (1 - rise) * (1 - rise) * (1 - rise);
    }
    final fall = _progress(t, end, end + kWordRelease);
    // Cosinus : aucun ressaut au départ ni à l'arrivée.
    return 0.5 + 0.5 * math.cos(math.pi * fall);
  }
}

/// Durée à partir de laquelle un mot est « tenu ».
const Duration kHeldWord = Duration(milliseconds: 900);

/// Temps que met un mot chanté à reprendre sa taille.
const Duration kWordRelease = Duration(milliseconds: 420);

/// Agrandissement d'un mot au plus fort du chant. Un mot long grandit moins :
/// il ne doit pas recouvrir ses voisins.
double wordGrowth(String text) =>
    math.min(0.12, 0.45 / math.max(text.length, 1));

/// Morceaux d'un mot animés séparément : ses lettres, ou le mot entier dans
/// les écritures dont les lettres sont liées (arabe, devanagari…).
List<String> splitForInk(String word) =>
    word.runes.every((r) => r < 0x0590 || (r >= 0x1100 && r < 0xD800))
    ? word.characters.toList()
    : [word];

/// Texte qui se lit de droite à gauche (première lettre hébraïque ou arabe).
bool isRtl(String text) => _rtlFirst.hasMatch(text);

final RegExp _rtlFirst = RegExp(
  r'^[^A-Za-z\u00C0-\u058F\u0900-\uFB1C]*[\u0590-\u08FF\uFB1D-\uFDFF\uFE70-\uFEFC]',
);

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
