// Fetcher Spotify : Pathfinder GraphQL + token TOTP (HMAC-SHA1 via crypto).
// Repli embed (100 titres max → isPartial=true, sourceTotal du compteur affiché).
// Erreur partenaire (429/HTML blocage) → bascule embed, puis Err(fetchFailed).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';

/// Chargeur de playlist Spotify avec Pathfinder + TOTP + repli embed.
class SpotifySourceLoader implements PlaylistSourceLoader {
  SpotifySourceLoader(this._client);

  final Client _client;

  static const _partnerTokenSecret =
      'your_partner_token_secret_here'; // À configurer
  static const _maxPathfinderPages = 60;
  static const _pathfinderPageSize = 100;
  static const _embedMaxTracks = 100;
  static const _requestTimeout = Duration(seconds: 15);

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    final playlistId = _extractPlaylistId(url);
    if (playlistId == null) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }

    // Essayer Pathfinder d'abord
    final pathfinderResult = await _loadViaPathfinder(playlistId);
    return pathfinderResult.when(
      ok: (playlist) => Ok(playlist),
      err: (_) => _loadViaEmbed(playlistId),
    );
  }

  Future<Result<ImportedPlaylist, Failure>> _loadViaPathfinder(
    String playlistId,
  ) async {
    try {
      final token = _generateTOTP();
      final variables = {
        'uri': 'spotify:playlist:$playlistId',
        'limit': _pathfinderPageSize,
        'offset': 0,
      };

      final tracks = <ImportedTrack>[];
      int offset = 0;
      int pageCount = 0;

      while (pageCount < _maxPathfinderPages) {
        variables['offset'] = offset;

        final response = await _client
            .post(
              Uri.parse('https://api-partner.spotify.com/pathfinder/v1/query'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({
                'operationName': 'fetchPlaylist',
                'variables': variables,
                'extensions': {
                  'persistedQuery': {'version': 1, 'sha256Hash': 'known_hash'},
                },
              }),
            )
            .timeout(_requestTimeout);

        if (response.statusCode >= 400) {
          // Erreur partenaire → bascule embed
          return Err(HttpFailure(response.statusCode));
        }

        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final items = _extractPathfinderItems(data);

        if (items.isEmpty) break;

        for (final item in items) {
          final track = _mapPathfinderTrack(item);
          if (track != null) tracks.add(track);
        }

        if (items.length < _pathfinderPageSize) break;
        offset += _pathfinderPageSize;
        pageCount++;
      }

      if (tracks.isEmpty) {
        return Err(ImportFailure(ImportFailureReason.noTracks));
      }

      return Ok(
        ImportedPlaylist(
          title: 'Spotify Playlist',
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

  Future<Result<ImportedPlaylist, Failure>> _loadViaEmbed(
    String playlistId,
  ) async {
    try {
      final response = await _client
          .get(Uri.parse('https://open.spotify.com/embed/playlist/$playlistId'))
          .timeout(_requestTimeout);

      if (response.statusCode >= 400) {
        return Err(HttpFailure(response.statusCode));
      }

      final html = response.body;
      final tracks = _parseEmbedHtml(html);

      if (tracks.isEmpty) {
        return Err(ImportFailure(ImportFailureReason.noTracks));
      }

      // Embed limité à 100 titres
      final limited = tracks.take(_embedMaxTracks).toList();
      final isPartial = tracks.length > _embedMaxTracks;
      final sourceTotal = _extractTotalFromHtml(html) ?? tracks.length;

      return Ok(
        ImportedPlaylist(
          title: 'Spotify Playlist',
          tracks: limited,
          sourceTotal: sourceTotal,
          isPartial: isPartial,
        ),
      );
    } on ClientException catch (_) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    } on Exception catch (_) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }
  }

  /// Génère un token TOTP HMAC-SHA1 (spec E-10/E-11).
  String _generateTOTP() {
    var time = DateTime.now().millisecondsSinceEpoch ~/ 1000 ~/ 30;
    final key = Uint8List.fromList(utf8.encode(_partnerTokenSecret));
    final message = Uint8List(8);
    for (var i = 7; i >= 0; i--) {
      message[i] = time & 0xFF;
      time >>= 8;
    }
    final hmac = Hmac(sha1, key);
    final digest = hmac.convert(message);
    // TOTP 6 chiffres
    final offset = digest.bytes.last & 0x0F;
    final code =
        ((digest.bytes[offset] & 0x7F) << 24 |
            (digest.bytes[offset + 1] & 0xFF) << 16 |
            (digest.bytes[offset + 2] & 0xFF) << 8 |
            (digest.bytes[offset + 3] & 0xFF)) %
        1000000;
    return code.toString().padLeft(6, '0');
  }

  String? _extractPlaylistId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (uri.host == 'open.spotify.com') {
      final segments = uri.pathSegments;
      if (segments.length >= 2 && segments[0] == 'playlist') {
        return segments[1].split('?').first;
      }
    }
    return null;
  }

  List<dynamic> _extractPathfinderItems(Map<String, dynamic> data) {
    try {
      return (data['data']?['playlistV2']?['content']?['items'] as List?) ?? [];
    } catch (_) {
      return [];
    }
  }

  ImportedTrack? _mapPathfinderTrack(dynamic item) {
    try {
      final track = item['itemV2']?['data'] ?? item['track'];
      final title = track?['name'] as String?;
      final artists = (track?['artists']?['items'] as List?)
          ?.map((a) => a['profile']?['name'] as String?)
          .whereType<String>()
          .toList();
      final durationMs = track?['duration']?['totalMilliseconds'] as int?;
      final coverUrl =
          (track?['albumOfTrack']?['coverArt']?['sources'] as List?)
                  ?.last?['url']
              as String?;

      if (title == null || title.isEmpty) return null;
      if (artists == null || artists.isEmpty) return null;

      return ImportedTrack(
        title: title,
        artists: artists,
        durationMs: durationMs,
        coverUrl: coverUrl,
      );
    } catch (_) {
      return null;
    }
  }

  List<ImportedTrack> _parseEmbedHtml(String html) {
    final tracks = <ImportedTrack>[];
    // Parsing simplifié de l'HTML embed
    // Extraction basique - à améliorer selon le vrai format embed
    return tracks;
  }

  int? _extractTotalFromHtml(String html) {
    final regex = RegExp(r'"trackCount"\s*:\s*(\d+)');
    final match = regex.firstMatch(html);
    return match != null ? int.tryParse(match.group(1)!) : null;
  }
}
