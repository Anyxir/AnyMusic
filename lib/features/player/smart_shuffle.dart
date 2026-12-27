/// Lecture aléatoire intelligente : un ordre qui espace les artistes, et des
/// suggestions du catalogue glissées dans la file.
library;

import 'dart:math';

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Une suggestion tous les [kSuggestionEvery] morceaux de la file.
const int kSuggestionEvery = 3;
const int _minSuggestions = 4;
const int _maxSuggestions = 20;

/// Trouve au plus [limit] morceaux proches de [seeds]. Ne lève pas : une
/// panne rend une liste vide, la file reste celle de l'utilisateur.
typedef SuggestionSource = Future<List<Song>> Function(
  List<Song> seeds, {
  required int limit,
});

/// Source des suggestions, branchée sur le catalogue par `main()`. Sans elle
/// (tests, montage isolé) : aucune suggestion.
final suggestionSourceProvider = Provider<SuggestionSource>(
  (ref) =>
      (seeds, {required limit}) async => const [],
);

/// Nombre de suggestions à mêler à [remaining] morceaux restants.
int suggestionCount(int remaining) => (remaining / kSuggestionEvery)
    .ceil()
    .clamp(_minSuggestions, _maxSuggestions);

/// Ce que fait le prochain appui sur le bouton aléatoire.
String shuffleActionLabel(PlayerState state) => !state.shuffle
    ? 'Activer le mode aléatoire'
    : state.smartShuffle
    ? 'Désactiver le mode aléatoire'
    : "Activer l'aléatoire intelligent";

/// Permutation des index de [queue] où les morceaux d'un même artiste sont
/// répartis sur toute la longueur au lieu de se suivre. [first] (le morceau
/// en cours) ouvre l'ordre.
///
/// Chaque artiste reçoit des places à intervalles réguliers, décalées au
/// hasard : l'ordre change à chaque tirage, l'espacement reste.
List<int> spreadOrder(List<Song> queue, {int? first, required Random random}) {
  final byArtist = <String, List<int>>{};
  for (var i = 0; i < queue.length; i++) {
    if (i != first) (byArtist[_artistKey(queue[i])] ??= []).add(i);
  }
  final places = <(double, int)>[];
  for (final songs in byArtist.values) {
    songs.shuffle(random);
    final step = 1 / songs.length;
    final offset = random.nextDouble() * step;
    for (var k = 0; k < songs.length; k++) {
      final jitter = (random.nextDouble() - 0.5) * step * 0.2;
      places.add((offset + k * step + jitter, songs[k]));
    }
  }
  places.sort((a, b) => a.$1.compareTo(b.$1));
  final order = [for (final p in places) p.$2];
  _separate(order, queue, first);
  return [?first, ...order];
}

/// Écarte les voisins de même artiste qui restent après le tirage, tant
/// qu'un autre artiste est disponible plus loin.
void _separate(List<int> order, List<Song> queue, int? first) {
  var previous = first == null ? null : _artistKey(queue[first]);
  for (var i = 0; i < order.length; i++) {
    if (_artistKey(queue[order[i]]) == previous) {
      final swap = order.indexWhere(
        (s) => _artistKey(queue[s]) != previous,
        i + 1,
      );
      if (swap > 0) order.insert(i, order.removeAt(swap));
    }
    previous = _artistKey(queue[order[i]]);
  }
}

/// Glisse [extra] dans [upcoming], une entrée tous les [kSuggestionEvery].
List<int> weave(List<int> upcoming, List<int> extra) {
  final out = <int>[];
  var next = 0;
  for (var i = 0; i < upcoming.length; i++) {
    out.add(upcoming[i]);
    if ((i + 1) % kSuggestionEvery == 0 && next < extra.length) {
      out.add(extra[next++]);
    }
  }
  return out..addAll(extra.skip(next));
}

/// Même titre et même artiste : deux éditions du même morceau.
String songFingerprint(Song song) {
  final title = song.title
      .toLowerCase()
      .replaceAll(RegExp(r'[(\[].*'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return '$title|${_artistKey(song)}';
}

String _artistKey(Song song) =>
    song.artists.isEmpty ? song.id : song.artists.first.toLowerCase().trim();

/// Suggestions tirées du catalogue : les artistes de la file, puis ceux avec
/// qui ils ont enregistré.
///
/// L'opération `suggestions` du catalogue n'est pas utilisée : mesurée le
/// 2026-12-25, elle rend des succès indiens et anglais sans rapport avec un
/// morceau français.
class CatalogSuggestions {
  CatalogSuggestions(this._catalog, {Random? random})
    : _random = random ?? Random();

  final MusicCatalogRepository _catalog;
  final Random _random;

  static const int _seedArtists = 4;
  static const int _relatedArtists = 4;

  Future<List<Song>> call(List<Song> seeds, {required int limit}) async {
    final artists = <String>{for (final song in seeds) ?song.artistIdAt(0)}
        .take(_seedArtists)
        .toList();
    if (artists.isEmpty) return const [];

    final own = await _songsOf(artists);
    final related = <String>{
      for (final song in own) ...song.artistIds.where((id) => id.isNotEmpty),
    }.difference(artists.toSet()).toList()..shuffle(_random);
    final others = await _songsOf(related.take(_relatedArtists));

    // Moitié artistes connus, moitié découvertes, quand il y a les deux.
    own.shuffle(_random);
    others.shuffle(_random);
    final seen = {for (final song in seeds) songFingerprint(song)};
    final found = <Song>[];
    for (var i = 0; i < max(own.length, others.length); i++) {
      for (final song in [
        if (i < others.length) others[i],
        if (i < own.length) own[i],
      ]) {
        if (seen.add(songFingerprint(song))) found.add(song);
        if (found.length == limit) return found;
      }
    }
    return found;
  }

  Future<List<Song>> _songsOf(Iterable<String> artistIds) async {
    final pages = await Future.wait([
      for (final id in artistIds) _catalog.artistSongs(id),
    ]);
    return [
      for (final page in pages)
        if (page case Ok(:final value)) ...value,
    ];
  }
}
