/// Import Apple Music (playlist ou album public) via la page publique
/// `music.apple.com` : ses données serveur sérialisées
/// (`serialized-server-data`) donnent l'en-tête et la liste des titres.
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/import/import_http.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:http/http.dart';

class AppleMusicSourceLoader implements PlaylistSourceLoader {
  AppleMusicSourceLoader(this._client);

  final Client _client;

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    final uri = parseImportUrl(url);
    if (uri == null ||
        !uri.host.endsWith('music.apple.com') ||
        !(uri.path.contains('/playlist/') || uri.path.contains('/album/'))) {
      return const Err(ImportFailure(ImportFailureReason.unsupportedHost));
    }
    try {
      final response = await importGet(
        _client,
        uri.replace(host: 'music.apple.com'),
      );
      if (response.statusCode >= 400) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
      final m = RegExp(
        r'<script type="application/json" id="serialized-server-data">(.*?)</script>',
        dotAll: true,
      ).firstMatch(utf8Body(response));
      if (m == null) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
      final json = jsonDecode(m.group(1)!);
      final root = json is Map ? json['data'] : json;
      final first = root is List && root.isNotEmpty ? root.first : null;
      final firstData = first is Map ? first['data'] : null;
      final sections = firstData is Map ? firstData['sections'] : null;
      if (sections is! List) {
        return const Err(ImportFailure(ImportFailureReason.noTracks));
      }

      String? name;
      int? total;
      String? headerCover;
      final tracks = <ImportedTrack>[];
      for (final section in sections) {
        if (section is! Map) continue;
        final items = section['items'];
        if (items is! List) continue;
        switch (section['itemKind']) {
          case 'containerDetailHeaderLockup':
            if (items.isNotEmpty && items.first is Map) {
              final h = items.first as Map;
              name = h['title'] as String?;
              total = (h['trackCount'] as num?)?.toInt();
              headerCover = _artwork(h['artwork']);
            }
          case 'trackLockup':
            for (final it in items) {
              if (it is! Map) continue;
              final title = it['title'] as String?;
              final artists = <String>[
                for (final l in (it['subtitleLinks'] as List? ?? const []))
                  if (l is Map && l['title'] is String) l['title'] as String,
              ];
              if (artists.isEmpty && it['artistName'] is String) {
                artists.add(it['artistName'] as String);
              }
              if (title == null || title.isEmpty || artists.isEmpty) continue;
              tracks.add(
                ImportedTrack(
                  title: title,
                  artists: artists,
                  durationMs: (it['duration'] as num?)?.toInt(),
                  coverUrl: _artwork(it['artwork']) ?? headerCover,
                ),
              );
            }
        }
      }
      if (tracks.isEmpty) {
        return const Err(ImportFailure(ImportFailureReason.noTracks));
      }
      return Ok(
        ImportedPlaylist(
          title: (name == null || name.isEmpty) ? 'Playlist Apple Music' : name,
          tracks: tracks,
          sourceTotal: total ?? tracks.length,
          isPartial: total != null && tracks.length < total,
        ),
      );
    } on FormatException {
      return const Err(InvalidJsonFailure());
    } on Object {
      return const Err(ImportFailure(ImportFailureReason.fetchFailed));
    }
  }

  static String? _artwork(Object? artwork) {
    final dict = artwork is Map ? artwork['dictionary'] : null;
    final url = dict is Map ? dict['url'] as String? : null;
    return url
        ?.replaceAll('{w}', '600')
        .replaceAll('{h}', '600')
        .replaceAll('{c}', 'bb')
        .replaceAll('{f}', 'jpg');
  }
}
