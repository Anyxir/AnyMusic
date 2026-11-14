// Fetcher Deezer (API publique api.deezer.com, zéro auth).
// Pagination bornée (limit 100, arrêt page vide ou 50 pages).
// Mapping DTO → ImportedTrack. JSON invalide → Err(InvalidJsonFailure).
// HTTP ≥ 400 → Err(HttpFailure(status)). Réseau tombé → Err(ImportFailure(fetchFailed)).
// 0 piste → Err(ImportFailure(noTracks)). sourceTotal = total API. isPartial = troncature pagination.
library;

import 'dart:convert';

import 'package:http/http.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';

/// Chargeur de playlist depuis l'API publique Deezer.
class DeezerSourceLoader implements PlaylistSourceLoader {
  DeezerSourceLoader(this._client);

  final Client _client;

  static const _baseUrl = 'https://api.deezer.com';
  static const _maxPages = 50;
  static const _requestTimeout = Duration(seconds: 15);

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    // Extraire l'ID de playlist depuis l'URL
    final playlistId = _extractPlaylistId(url);
    if (playlistId == null) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }

    final tracks = <ImportedTrack>[];
    String? nextUrl = '$_baseUrl/playlist/$playlistId/tracks?limit=100';
    int pageCount = 0;

    try {
      while (nextUrl != null && pageCount < _maxPages) {
        pageCount++;
        final response = await _client
            .get(Uri.parse(nextUrl))
            .timeout(_requestTimeout);

        if (response.statusCode >= 400) {
          return Err(HttpFailure(response.statusCode));
        }

        final Map<String, dynamic> data;
        try {
          data = jsonDecode(response.body) as Map<String, dynamic>;
        } on FormatException {
          return Err(InvalidJsonFailure());
        }

        final List<dynamic> items = (data['data'] as List?) ?? [];

        if (items.isEmpty) {
          break; // Page vide = fin
        }

        for (final item in items) {
          final track = _mapTrack(item);
          if (track != null) {
            tracks.add(track);
          }
        }

        nextUrl = data['next'] as String?;
        // Vérifier si nextUrl est une URL complète ou relative
        if (nextUrl != null && !nextUrl!.startsWith('http')) {
          nextUrl = '$_baseUrl$nextUrl';
        }
      }
    } on ClientException catch (_) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    } on Exception catch (_) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }

    if (tracks.isEmpty) {
      return Err(ImportFailure(ImportFailureReason.noTracks));
    }

    // Utiliser le titre du premier morceau comme titre de playlist par défaut
    // (L'API Deezer ne donne pas le titre de playlist dans /tracks)
    final title = tracks.first.title;
    final isPartial =
        pageCount >= _maxPages ||
        (nextUrl != null && tracks.length < pageCount * 100);

    return Ok(
      ImportedPlaylist(
        title: title,
        tracks: tracks,
        sourceTotal: tracks.length,
        isPartial: isPartial,
      ),
    );
  }

  /// Extrait l'ID de playlist depuis une URL Deezer.
  String? _extractPlaylistId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;

    // Formats: deezer.com/playlist/123, www.deezer.com/playlist/123
    final pathSegments = uri.pathSegments;
    if (pathSegments.length >= 2 && pathSegments[0] == 'playlist') {
      return pathSegments[1];
    }
    return null;
  }

  /// Mappe un objet JSON Deezer vers ImportedTrack.
  ImportedTrack? _mapTrack(Map<String, dynamic> item) {
    try {
      final title = item['title'] as String?;
      final artistName = (item['artist'] as Map?)?['name'] as String?;
      final duration = item['duration'] as int?;
      final album = item['album'] as Map?;
      final coverUrl = album?['cover_big'] as String?;

      if (title == null || title.isEmpty) return null;
      if (artistName == null || artistName.isEmpty) return null;

      return ImportedTrack(
        title: title,
        artists: [artistName],
        durationMs: duration != null ? duration * 1000 : null,
        coverUrl: coverUrl,
      );
    } catch (_) {
      return null;
    }
  }
}
