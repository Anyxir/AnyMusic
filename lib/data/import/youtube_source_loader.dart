// Fetcher YouTube via youtube_explode_dart (métadonnées uniquement).
// Spike validé : vidéo OK, playlist API retourne vide (pas d'erreur JS challenge).
// Fallback documenté spec 1f : approche Deezer + autre voie.
library;

import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';

/// Chargeur de playlist YouTube via youtube_explode_dart.
/// L'URL doit être une playlist publique (list=...).
/// 0 piste → Err(ImportFailure(noTracks)).
/// Erreur YoutubeExplodeException → Err(ImportFailure(fetchFailed)).
class YoutubeSourceLoader implements PlaylistSourceLoader {
  YoutubeSourceLoader(this._yt);

  final YoutubeExplode _yt;

  static const _requestTimeout = Duration(seconds: 30);

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    try {
      final playlistId = _extractPlaylistId(url);
      if (playlistId == null) {
        return Err(ImportFailure(ImportFailureReason.fetchFailed));
      }

      await _yt.playlists
          .get(playlistId)
          .timeout(_requestTimeout); // Validate playlist exists
      final videos = <ImportedTrack>[];

      await for (final video
          in _yt.playlists.getVideos(playlistId).timeout(_requestTimeout)) {
        videos.add(
          ImportedTrack(
            title: video.title,
            artists: [video.author],
            durationMs: video.duration?.inMilliseconds,
            coverUrl: video.thumbnails.highResUrl,
          ),
        );
      }

      if (videos.isEmpty) {
        return Err(ImportFailure(ImportFailureReason.noTracks));
      }

      // Note: L'API playlist de youtube_explode_dart ne retourne pas le titre de la playlist
      // ni le total source. On utilise le premier titre comme nom par défaut.
      return Ok(
        ImportedPlaylist(
          title: videos.first.title,
          tracks: videos,
          sourceTotal: videos.length,
          isPartial: false,
        ),
      );
    } on YoutubeExplodeException catch (_) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    } on Exception catch (_) {
      return Err(ImportFailure(ImportFailureReason.fetchFailed));
    }
  }

  String? _extractPlaylistId(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;

    // youtube.com/playlist?list=...
    if (uri.host.contains('youtube.com') ||
        uri.host == 'm.youtube.com' ||
        uri.host == 'music.youtube.com') {
      return uri.queryParameters['list'];
    }
    // youtu.be/playlist/...
    if (uri.host == 'youtu.be') {
      final segments = uri.pathSegments;
      if (segments.length >= 2 && segments[0] == 'playlist') {
        return segments[1];
      }
    }
    return null;
  }
}
