/// Import YouTube / YouTube Music (playlist publique ou album « OLAK5uy… »)
/// via la page publique `youtube.com/playlist` (`ytInitialData`) puis les
/// pages suivantes de l'API InnerTube (`youtubei/v1/browse`).
///
/// La librairie youtube_explode ne lit plus les playlists depuis le passage
/// de YouTube au format `lockupViewModel` (fin 2026) : ce lecteur parcourt
/// lui-même ce format.
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/import/import_http.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:http/http.dart';

class YoutubeSourceLoader implements PlaylistSourceLoader {
  YoutubeSourceLoader(this._client);

  final Client _client;

  static const _maxPages = 30;

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    final uri = parseImportUrl(url);
    final listId = uri?.queryParameters['list'];
    if (listId == null || listId.isEmpty) {
      return const Err(ImportFailure(ImportFailureReason.unsupportedHost));
    }

    try {
      final page = await importGet(
        _client,
        Uri.https('www.youtube.com', '/playlist', {'list': listId}),
        headers: const {'Cookie': 'SOCS=CAI; CONSENT=YES+1'},
      );
      if (page.statusCode >= 400) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
      final html = utf8Body(page);
      final initial = RegExp(
        r'var ytInitialData = (\{.*?\});</script>',
        dotAll: true,
      ).firstMatch(html);
      if (initial == null) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
      final data = jsonDecode(initial.group(1)!);
      final apiKey = RegExp(r'"INNERTUBE_API_KEY":"([^"]+)"')
          .firstMatch(html)
          ?.group(1);
      final clientVersion =
          RegExp(r'"INNERTUBE_CLIENT_VERSION":"([^"]+)"')
              .firstMatch(html)
              ?.group(1) ??
          '2.20261222.00.00';

      final title =
          _find(data, 'microformatDataRenderer')
              .map((m) => m is Map ? m['title'] : null)
              .whereType<String>()
              .firstOrNull ??
          'Playlist YouTube';

      final seen = <String>{};
      final tracks = <ImportedTrack>[];
      _collect(data, seen, tracks);

      var token = _continuation(data);
      for (var i = 0; token != null && i < _maxPages; i++) {
        final next = await importPostJson(
          _client,
          Uri.https('www.youtube.com', '/youtubei/v1/browse', {
            'prettyPrint': 'false',
            'key': ?apiKey,
          }),
          {
            'context': {
              'client': {
                'clientName': 'WEB',
                'clientVersion': clientVersion,
                'hl': 'fr',
              },
            },
            'continuation': token,
          },
        );
        if (next.statusCode >= 400) break;
        final json = jsonDecode(utf8Body(next));
        final before = tracks.length;
        _collect(json, seen, tracks);
        token = tracks.length == before ? null : _continuation(json);
      }

      if (tracks.isEmpty) {
        return const Err(ImportFailure(ImportFailureReason.noTracks));
      }
      return Ok(
        ImportedPlaylist(
          title: title.replaceFirst(RegExp(r'^Album\s*[-–—]\s*'), ''),
          tracks: tracks,
          sourceTotal: tracks.length,
          isPartial: token != null,
        ),
      );
    } on FormatException {
      return const Err(InvalidJsonFailure());
    } on Object {
      return const Err(ImportFailure(ImportFailureReason.fetchFailed));
    }
  }

  /// Ajoute les vidéos (`lockupViewModel` de type vidéo) pas encore vues.
  static void _collect(
    Object? json,
    Set<String> seen,
    List<ImportedTrack> out,
  ) {
    for (final l in _find(json, 'lockupViewModel')) {
      if (l is! Map) continue;
      if (l['contentType'] != 'LOCKUP_CONTENT_TYPE_VIDEO') continue;
      final id = l['contentId'] as String?;
      if (id == null || !seen.add(id)) continue;
      final md = l['metadata']?['lockupMetadataViewModel'];
      final rawTitle = md?['title']?['content'] as String?;
      if (rawTitle == null || rawTitle.isEmpty) continue;
      // Première ligne de métadonnées = nom de la chaîne.
      String? channel;
      final rows =
          md?['metadata']?['contentMetadataViewModel']?['metadataRows'];
      if (rows is List && rows.isNotEmpty) {
        final parts = rows.first['metadataParts'];
        if (parts is List && parts.isNotEmpty) {
          channel = parts.first['text']?['content'] as String?;
        }
      }
      // Durée : badge « 3:52 » sur la vignette.
      int? durationMs;
      for (final b in _find(l, 'thumbnailBadgeViewModel')) {
        final text = b is Map ? b['text'] as String? : null;
        final ms = _parseDuration(text);
        if (ms != null) {
          durationMs = ms;
          break;
        }
      }
      var title = cleanTrackTitle(rawTitle);
      var artist = (channel ?? '')
          .replaceFirst(RegExp(r'\s*-\s*Topic$'), '')
          .replaceFirst(RegExp(r'VEVO$'), '')
          .trim();
      final split = splitArtistTitle(title);
      if (split != null) {
        artist = split.$1;
        title = split.$2;
      }
      if (artist.isEmpty) continue;
      out.add(
        ImportedTrack(
          title: title,
          artists: [artist],
          durationMs: durationMs,
          coverUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
        ),
      );
    }
  }

  static String? _continuation(Object? json) {
    for (final c in _find(json, 'continuationCommand')) {
      if (c is Map && c['token'] is String) return c['token'] as String;
    }
    return null;
  }

  static int? _parseDuration(String? text) {
    if (text == null) return null;
    final m = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{2})$').firstMatch(text.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1) ?? '0');
    final min = int.parse(m.group(2)!);
    final s = int.parse(m.group(3)!);
    return ((h * 60 + min) * 60 + s) * 1000;
  }

  /// Parcours en profondeur : toutes les valeurs associées à [key].
  static Iterable<Object?> _find(Object? node, String key) sync* {
    if (node is Map) {
      if (node.containsKey(key)) yield node[key];
      for (final v in node.values) {
        yield* _find(v, key);
      }
    } else if (node is List) {
      for (final v in node) {
        yield* _find(v, key);
      }
    }
  }
}
