/// Paroles du morceau courant via LRCLIB (Lot J).
///
/// [currentSongLyricsProvider] suit le morceau du lecteur : un changement de
/// piste relance la recherche. L'echec (reseau, 404, JSON illisible) se
/// resout en `null` → l'ecran affiche « Paroles indisponibles », jamais de
/// contenu invente.
library;

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/lrclib_client.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ligne de paroles horodatee.
class LyricLine {
  const LyricLine({required this.start, required this.text});

  final Duration start;
  final String text;
}

/// Paroles resolues : lignes + indicateur de synchronisation.
class SongLyrics {
  const SongLyrics({required this.lines, required this.synced});

  final List<LyricLine> lines;
  final bool synced;

  /// Texte complet, une ligne par entree (format attendu par le panneau).
  String get text => lines.map((line) => line.text).join('\n');
}

final lrclibClientProvider = Provider<LrclibClient>((ref) => LrclibClient());

/// Parseur LRC : `[mm:ss.xx] texte`, lignes triees par horodatage.
/// Les lignes sans horodatage ou vides sont ignorees.
List<LyricLine> parseLrc(String source) {
  final pattern = RegExp(r'^\[(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?\]\s?(.*)$');
  final lines = <LyricLine>[];
  for (final raw in source.split('\n')) {
    final match = pattern.firstMatch(raw.trim());
    if (match == null) continue;
    final text = match.group(4)!.trim();
    if (text.isEmpty) continue;
    final fraction = match.group(3) ?? '0';
    // LRCLIB ecrit les centiemes (`.13`) : on complete a 3 chiffres.
    final millis = int.parse(fraction.padRight(3, '0'));
    lines.add(
      LyricLine(
        start: Duration(
          minutes: int.parse(match.group(1)!),
          seconds: int.parse(match.group(2)!),
          milliseconds: millis,
        ),
        text: text,
      ),
    );
  }
  lines.sort((a, b) => a.start.compareTo(b.start));
  return lines;
}

/// Index de la ligne courante : derniere ligne dont l'horodatage est
/// atteint par [position] ; 0 avant la premiere, -1 si liste vide.
int currentLyricLine(List<LyricLine> lines, Duration position) {
  if (lines.isEmpty) return -1;
  var current = 0;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].start <= position) {
      current = i;
    } else {
      break;
    }
  }
  return current;
}

/// Paroles du morceau courant, `null` si absentes ou indisponibles.
final currentSongLyricsProvider = FutureProvider<SongLyrics?>((ref) async {
  final song = ref.watch(
    playerControllerProvider.select((state) => state.song),
  );
  if (song == null) return null;
  return _fetchForSong(ref.watch(lrclibClientProvider), song);
});

Future<SongLyrics?> _fetchForSong(LrclibClient client, Song song) async {
  final result = await client.fetchLyrics(
    trackName: song.title,
    artistName: song.artists.join(', '),
  );
  return result.when(ok: _toSongLyrics, err: (_) => null);
}

SongLyrics? _toSongLyrics(LrclibLyrics lyrics) {
  final synced = lyrics.syncedLyrics;
  if (synced != null && synced.trim().isNotEmpty) {
    final lines = parseLrc(synced);
    if (lines.isNotEmpty) return SongLyrics(lines: lines, synced: true);
  }
  final plain = lyrics.plainLyrics;
  if (plain != null && plain.trim().isNotEmpty) {
    final lines = plain
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) => LyricLine(start: Duration.zero, text: line))
        .toList();
    if (lines.isNotEmpty) return SongLyrics(lines: lines, synced: false);
  }
  return null;
}
