// Fetcher Apple Music : token développeur scrapé depuis HTML.
// Pagination bornée 50 pages. Token absent → Err(fetchFailed) "playlist publique ?".
library;

import 'dart:convert';

import 'package:http/http.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';

/// Chargeur de playlist Apple Music via token scrape.
class AppleMusicSourceLoader implements PlaylistSourceLoader {
  AppleMusicSourceLoader(this._client);

  final Client _client;

  static const _maxPages = 50;
  static const _pageSize = 100;
  static const _requestTimeout = Duration(seconds: 15);

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    final playlistId = _extractPlaylistId(url);
    if (playlistId == null) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }

    // 1. Récupérer la page HTML pour extraire le token
    final token = await _fetchDeveloperToken(playlistId);
    if (token == null) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }

    // 2. Charger les pistes via l'API amp-api
    final tracks = <ImportedTrack>[];
    String? nextUrl =
        'https://amp-api.music.apple.com/v1/catalog/us/playlists/$playlistId/tracks?l=fr&limit=$_pageSize';

    for (var page = 0; page < _maxPages && nextUrl != null; page++) {
      try {
        final response = await _client
            .get(
              Uri.parse(nextUrl),
              headers: {
                'Authorization': 'Bearer $token',
                'Origin': 'https://music.apple.com',
              },
            )
            .timeout(_requestTimeout);

        if (response.statusCode >= 400) {
          if (page == 0) {
            return Err(HttpFailure(response.statusCode));
          }
          break;
        }

        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final items = (data['data'] as List?) ?? [];

        if (items.isEmpty) break;

        for (final item in items) {
          final track = _mapTrack(item);
          if (track != null) tracks.add(track);
        }

        nextUrl = data['next'] as String?;
      } on ClientException catch (_) {
        if (page == 0) {
          return Err(ImportFailure(ImportFailureReason.fetchFailed));
        }
        break;
      } on Exception catch (_) {
        if (page == 0) {
          return Err(ImportFailure(ImportFailureReason.fetchFailed));
        }
        break;
      }
    }

    if (tracks.isEmpty) {
      return Err(ImportFailure(ImportFailureReason.noTracks));
    }

    return Ok(
      ImportedPlaylist(
        title: 'Apple Music Playlist',
        tracks: tracks,
        sourceTotal: tracks.length,
        isPartial: nextUrl != null,
      ),
    );
  }

  Future<String?> _fetchDeveloperToken(String playlistId) async {
    try {
      final response = await _client
          .get(Uri.parse('https://music.apple.com/playlist/$playlistId'))
          .timeout(_requestTimeout);
      if (response.statusCode >= 400) return null;

      // Extraction du token depuis le HTML (pattern connu)
      final regex = RegExp(r'"developerToken"\s*:\s*"([^"]+)"');
      final match = regex.firstMatch(response.body);
      return match?.group(1);
    } on Exception catch (_) {
      return null;
    }
  }

  String? _extractPlaylistId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (uri.host == 'music.apple.com') {
      final segments = uri.pathSegments;
      if (segments.length >= 2 && segments[0] == 'playlist') {
        return segments[1].split('?').first;
      }
    }
    return null;
  }

  ImportedTrack? _mapTrack(Map<String, dynamic> item) {
    try {
      final attrs = item['attributes'] as Map<String, dynamic>?;
      if (attrs == null) return null;

      final title = attrs['name'] as String?;
      final artistName = attrs['artistName'] as String?;
      final durationMs = attrs['durationInMillis'] as int?;
      final artwork = attrs['artwork'] as Map<String, dynamic>?;
      final coverUrl = artwork?['url'] as String?;

      if (title == null || title.isEmpty) return null;
      if (artistName == null || artistName.isEmpty) return null;

      return ImportedTrack(
        title: title,
        artists: [artistName],
        durationMs: durationMs,
        coverUrl: coverUrl?.replaceAll('{w}x{h}', '600x600'),
      );
    } catch (_) {
      return null;
    }
  }
}
