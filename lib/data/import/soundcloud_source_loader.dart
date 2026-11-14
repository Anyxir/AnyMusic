// Fetcher SoundCloud : client_id scrapé depuis JS.
// Résolution URL (redirect inclus) → API v2 playlist → mapping.
// client_id introuvable → Err(fetchFailed). 0 piste → noTracks.
library;

import 'dart:convert';

import 'package:http/http.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';

/// Chargeur de playlist SoundCloud via client_id scrape.
class SoundCloudSourceLoader implements PlaylistSourceLoader {
  SoundCloudSourceLoader(this._client);

  final Client _client;

  String? _cachedClientId;

  static const _requestTimeout = Duration(seconds: 15);

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    // Résoudre l'URL (suivre les redirections)
    final resolvedUrl = await _resolveUrl(url);
    final playlistId = _extractPlaylistId(resolvedUrl);
    if (playlistId == null) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }

    // Obtenir client_id
    final clientId = await _getClientId();
    if (clientId == null) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }

    // Charger la playlist via API v2
    try {
      final response = await _client
          .get(
            Uri.parse(
              'https://api-v2.soundcloud.com/playlists/$playlistId?client_id=$clientId',
            ),
          )
          .timeout(_requestTimeout);

      if (response.statusCode >= 400) {
        return Err(HttpFailure(response.statusCode));
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final tracksData = (data['tracks'] as List?) ?? [];

      if (tracksData.isEmpty) {
        return Err(ImportFailure(ImportFailureReason.noTracks));
      }

      final tracks = <ImportedTrack>[];
      for (final trackData in tracksData) {
        final track = _mapTrack(trackData);
        if (track != null) tracks.add(track);
      }

      if (tracks.isEmpty) {
        return Err(ImportFailure(ImportFailureReason.noTracks));
      }

      return Ok(
        ImportedPlaylist(
          title: data['title'] as String? ?? 'SoundCloud Playlist',
          tracks: tracks,
          sourceTotal: tracks.length,
          isPartial: false,
        ),
      );
    } on ClientException catch (_) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    } on Exception catch (_) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }
  }

  Future<String> _resolveUrl(String url) async {
    try {
      final response = await _client
          .get(Uri.parse(url), headers: {'User-Agent': 'Mozilla/5.0'})
          .timeout(_requestTimeout);
      return response.request?.url.toString() ?? url;
    } on Exception catch (_) {
      return url;
    }
  }

  Future<String?> _getClientId() async {
    if (_cachedClientId != null) return _cachedClientId;

    try {
      // Récupérer la page d'accueil pour trouver le script JS
      final response = await _client
          .get(Uri.parse('https://soundcloud.com'))
          .timeout(_requestTimeout);
      if (response.statusCode >= 400) return null;

      // Extraire client_id depuis le JS
      final match = RegExp("client_id[\"']?\\s*:\\s*[\"']([^\"']+)[\"']")
          .firstMatch(response.body);
      _cachedClientId = match?.group(1);
      return _cachedClientId;
    } on Exception catch (_) {
      return null;
    }
  }

  String? _extractPlaylistId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;

    if (uri.host == 'soundcloud.com' || uri.host == 'on.soundcloud.com') {
      final segments = uri.pathSegments;
      if (segments.length >= 2 && segments[0] == 'sets') {
        return segments[1].split('?').first;
      }
      if (segments.length >= 3 &&
          segments[0] == 'user' &&
          segments[1] == 'sets') {
        return segments[2].split('?').first;
      }
    }
    return null;
  }

  ImportedTrack? _mapTrack(Map<String, dynamic> item) {
    try {
      final title = item['title'] as String?;
      final user = item['user'] as Map<String, dynamic>?;
      final artistName = user?['username'] as String?;
      final durationMs = item['duration'] as int?;
      final artworkUrl = item['artwork_url'] as String?;

      if (title == null || title.isEmpty) return null;
      if (artistName == null || artistName.isEmpty) return null;

      return ImportedTrack(
        title: title,
        artists: [artistName],
        durationMs: durationMs,
        coverUrl: artworkUrl?.replaceAll('-large', '-t500x500'),
      );
    } catch (_) {
      return null;
    }
  }
}
