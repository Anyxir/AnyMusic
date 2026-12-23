/// Import Spotify (playlist ou album public) via la page d'intégration
/// publique `open.spotify.com/embed/...` : ses données JSON embarquées
/// (`__NEXT_DATA__`) donnent le nom et la liste des titres (100 au plus).
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/import/import_http.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:http/http.dart';

class SpotifySourceLoader implements PlaylistSourceLoader {
  SpotifySourceLoader(this._client);

  final Client _client;

  /// Plafond de la page d'intégration.
  static const embedMaxTracks = 100;

  static final _idPattern = RegExp(r'(playlist|album)[/:]([A-Za-z0-9]{22})');

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    var uri = parseImportUrl(url);
    if (uri == null) {
      return const Err(ImportFailure(ImportFailureReason.unsupportedHost));
    }
    if (uri.host.contains('spotify.link') || uri.host.contains('app.link')) {
      uri = await resolveShortLink(_client, uri);
    }
    final m = _idPattern.firstMatch(uri.toString());
    if (m == null) {
      return const Err(ImportFailure(ImportFailureReason.unsupportedHost));
    }
    final kind = m.group(1)!;
    final id = m.group(2)!;

    try {
      final response = await importGet(
        _client,
        Uri.parse('https://open.spotify.com/embed/$kind/$id'),
      );
      if (response.statusCode >= 400) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
      final data = RegExp(
        r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
        dotAll: true,
      ).firstMatch(utf8Body(response));
      if (data == null) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
      final json = jsonDecode(data.group(1)!) as Map<String, dynamic>;
      final entity =
          json['props']?['pageProps']?['state']?['data']?['entity']
              as Map<String, dynamic>?;
      if (entity == null) {
        return const Err(ImportFailure(ImportFailureReason.noTracks));
      }
      final cover = _bestImage(entity['coverArt']);
      final tracks = <ImportedTrack>[];
      for (final item in (entity['trackList'] as List? ?? const [])) {
        if (item is! Map) continue;
        final title = item['title'] as String?;
        final subtitle = item['subtitle'] as String?;
        if (title == null || title.isEmpty) continue;
        final artists = (subtitle ?? '')
            .split(',')
            .map((a) => a.replaceAll('\u00a0', ' ').trim())
            .where((a) => a.isNotEmpty)
            .toList();
        if (artists.isEmpty) continue;
        tracks.add(
          ImportedTrack(
            title: title,
            artists: artists,
            durationMs: (item['duration'] as num?)?.toInt(),
            coverUrl: cover,
          ),
        );
      }
      if (tracks.isEmpty) {
        return const Err(ImportFailure(ImportFailureReason.noTracks));
      }
      final name = (entity['name'] ?? entity['title']) as String?;
      return Ok(
        ImportedPlaylist(
          title: (name == null || name.isEmpty) ? 'Playlist Spotify' : name,
          tracks: tracks,
          sourceTotal: tracks.length,
          // La page d'intégration s'arrête à 100 titres.
          isPartial: tracks.length >= embedMaxTracks,
        ),
      );
    } on FormatException {
      return const Err(InvalidJsonFailure());
    } on Object {
      return const Err(ImportFailure(ImportFailureReason.fetchFailed));
    }
  }

  static String? _bestImage(Object? coverArt) {
    final sources = (coverArt is Map ? coverArt['sources'] : null) as List?;
    if (sources == null || sources.isEmpty) return null;
    Map? best;
    for (final s in sources) {
      if (s is! Map) continue;
      if (best == null ||
          ((s['width'] as num?) ?? 0) > ((best['width'] as num?) ?? 0)) {
        best = s;
      }
    }
    return best?['url'] as String?;
  }
}
