/// Petite vidéo muette en boucle d'un morceau (l'équivalent du Canvas de
/// Spotify), lue sur les pages publiques d'Apple Music.
///
/// Deux pages au plus par recherche : les résultats, puis l'album du morceau,
/// qui porte sa « pochette animée » verticale quand l'artiste en a fourni
/// une. Beaucoup de morceaux n'en ont pas : `null`, jamais une approximation.
library;

import 'dart:convert';

import 'package:anymusic/domain/models/song.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class MotionArtworkClient {
  MotionArtworkClient({http.Client? client, this.maxWidth = 700})
    : _client = client ?? http.Client();

  final http.Client _client;

  /// Largeur maximale de la vidéo (px) : elle pèse le poids d'une chanson.
  final int maxWidth;

  /// Résultats de la session, absences comprises.
  final Map<String, String?> _found = {};

  static const Duration _timeout = Duration(seconds: 8);
  static const int _maxAlbums = 2;

  /// Comme [find], mais `null` aussi quand la recherche échoue.
  Future<String?> call(Song song) async {
    try {
      return await find(song);
    } catch (error) {
      debugPrint('[anymusic][canvas] recherche échouée : $error');
      return null;
    }
  }

  /// Adresse du flux vidéo de [song], `null` s'il n'en a pas. Lève en cas de
  /// panne, qui n'est pas mémorisée : elle ne condamne pas le morceau.
  Future<String?> find(Song song) async {
    if (_found.containsKey(song.id)) return _found[song.id];
    if (song.artists.isEmpty) return null;
    final results = pageData(
      await _get(
        Uri.https('music.apple.com', '/fr/search', {
          'term': '${song.artists.first} ${song.title}',
        }),
      ),
    );
    for (final album in albumsOf(song, results).take(_maxAlbums)) {
      final master = motionPlaylist(pageData(await _get(album)));
      if (master == null) continue;
      final stream = pickVariant(await _get(master), master, maxWidth);
      if (stream != null) return _found[song.id] = stream;
    }
    return _found[song.id] = null;
  }

  Future<String> _get(Uri uri) async {
    final response = await _client.get(uri).timeout(_timeout);
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  }

  void close() => _client.close();
}

/// Données embarquées dans une page, `null` si elle n'en porte pas.
@visibleForTesting
Object? pageData(String html) {
  final script = RegExp(
    r'<script[^>]*id="serialized-server-data"[^>]*>(.*?)</script>',
    dotAll: true,
  ).firstMatch(html);
  return script == null ? null : jsonDecode(script.group(1)!);
}

/// Pages des albums qui portent [song] dans des résultats de recherche :
/// même titre et au moins un artiste commun.
@visibleForTesting
Set<Uri> albumsOf(Song song, Object? results) {
  final title = _words(song.title);
  final artists = {for (final a in song.artists) _words(a)}..remove('');
  if (title.isEmpty || artists.isEmpty) return {};
  final albums = <Uri>{};
  for (final item in _items(results)) {
    if (item
        case {
          'title': final String found,
          'subtitleLinks': final List<Object?> links,
          'contentDescriptor': {'kind': 'song', 'url': final String url},
        }
        when _words(found) == title) {
      final names = {
        for (final link in links)
          if (link case {'title': final String name}) _words(name),
      };
      final uri = Uri.tryParse(url);
      if (uri != null &&
          uri.host == 'music.apple.com' &&
          uri.path.contains('/album/') &&
          names.any(artists.contains)) {
        albums.add(Uri.https(uri.host, uri.path));
      }
    }
  }
  return albums;
}

/// Liste de lecture de la pochette animée verticale d'une page d'album.
@visibleForTesting
Uri? motionPlaylist(Object? album) {
  for (final item in _items(album)) {
    if (item case {
      'tallVideoArtwork': {
        'dictionary': {'motionDetailTall': {'video': final String url}},
      },
    }) {
      final uri = Uri.tryParse(url);
      if (uri != null &&
          uri.isScheme('https') &&
          uri.host.endsWith('.apple.com')) {
        return uri;
      }
    }
  }
  return null;
}

/// Meilleure déclinaison H.264 (décodée partout) d'au plus [maxWidth] px.
@visibleForTesting
String? pickVariant(String playlist, Uri base, int maxWidth) {
  final lines = const LineSplitter().convert(playlist);
  String? best;
  var bestScore = (0, 0);
  for (var i = 0; i + 1 < lines.length; i++) {
    final line = lines[i];
    if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
    if (!line.contains('CODECS="avc1')) continue;
    final width = int.tryParse(
      RegExp(r'RESOLUTION=(\d+)x').firstMatch(line)?.group(1) ?? '',
    );
    final rate = int.tryParse(
      RegExp(r'[:,]BANDWIDTH=(\d+)').firstMatch(line)?.group(1) ?? '',
    );
    if (width == null || rate == null || width > maxWidth) continue;
    if (width > bestScore.$1 ||
        (width == bestScore.$1 && rate > bestScore.$2)) {
      best = base.resolve(lines[i + 1].trim()).toString();
      bestScore = (width, rate);
    }
  }
  return best;
}

/// Éléments de toutes les sections d'une page.
Iterable<Object?> _items(Object? page) sync* {
  if (page case {
    'data': [{'data': {'sections': final List<Object?> sections}}, ...],
  }) {
    for (final section in sections) {
      if (section case {'items': final List<Object?> items}) yield* items;
    }
  }
}

/// Minuscules sans accents, ponctuation ni parenthèses (« feat. »…).
String _words(String text) {
  const accents = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', //
    'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', //
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', //
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'œ': 'oe', //
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ÿ': 'y',
  };
  final bare = text.replaceAll(RegExp(r'(?<=\S)\s*[(\[].*'), '');
  return bare
      .toLowerCase()
      .split('')
      .map((c) => accents[c] ?? c)
      .join()
      .replaceAll(RegExp(r"['’]"), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}
