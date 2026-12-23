/// Import Deezer (playlist ou album public) via l'API publique
/// `api.deezer.com` : en-tête (nom, nombre de titres) puis pages de titres.
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/import/import_http.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:http/http.dart';

class DeezerSourceLoader implements PlaylistSourceLoader {
  DeezerSourceLoader(this._client);

  final Client _client;

  static const _baseUrl = 'https://api.deezer.com';
  static const _maxPages = 50;

  static final _idPattern = RegExp(r'(playlist|album)/(\d+)');

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    var uri = parseImportUrl(url);
    if (uri == null) {
      return const Err(ImportFailure(ImportFailureReason.unsupportedHost));
    }
    // Liens de partage courts (link.deezer.com, deezer.page.link…).
    if (!uri.host.endsWith('deezer.com') || uri.host.startsWith('link.')) {
      uri = await resolveShortLink(_client, uri);
    }
    final m = _idPattern.firstMatch(uri.path);
    if (m == null) {
      return const Err(ImportFailure(ImportFailureReason.unsupportedHost));
    }
    final kind = m.group(1)!;
    final id = m.group(2)!;

    String? name;
    int? total;
    final tracks = <ImportedTrack>[];
    String? nextUrl = '$_baseUrl/$kind/$id/tracks?limit=100';
    var pageCount = 0;

    try {
      while (nextUrl != null && pageCount < _maxPages) {
        pageCount++;
        final response = await importGet(_client, Uri.parse(nextUrl));
        if (response.statusCode >= 400) {
          if (tracks.isEmpty) return Err(HttpFailure(response.statusCode));
          break;
        }
        final Map<String, dynamic> data;
        try {
          data = jsonDecode(utf8Body(response)) as Map<String, dynamic>;
        } on FormatException {
          return const Err(InvalidJsonFailure());
        }
        final items = (data['data'] as List?) ?? const [];
        if (items.isEmpty) break;
        for (final item in items) {
          if (item is! Map<String, dynamic>) continue;
          final track = _mapTrack(item);
          if (track != null) tracks.add(track);
        }
        nextUrl = data['next'] as String?;
        if (nextUrl != null && !nextUrl.startsWith('http')) {
          nextUrl = '$_baseUrl$nextUrl';
        }
      }
      // En-tête (nom, total) après les titres : facultatif, un échec ou
      // une réponse inattendue n'empêche jamais l'import.
      try {
        final head = await importGet(_client, Uri.parse('$_baseUrl/$kind/$id'));
        if (head.statusCode < 400) {
          final h = jsonDecode(utf8Body(head));
          if (h is Map) {
            name = h['title'] as String?;
            total = (h['nb_tracks'] as num?)?.toInt();
          }
        }
      } on Object {
        // En-tête ignoré.
      }
    } on Object {
      if (tracks.isEmpty) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
    }

    if (tracks.isEmpty) {
      return const Err(ImportFailure(ImportFailureReason.noTracks));
    }
    return Ok(
      ImportedPlaylist(
        title: (name == null || name.isEmpty) ? 'Playlist Deezer' : name,
        tracks: tracks,
        sourceTotal: total ?? tracks.length,
        isPartial: nextUrl != null || (total != null && tracks.length < total),
      ),
    );
  }

  ImportedTrack? _mapTrack(Map<String, dynamic> item) {
    final title = item['title'] as String?;
    final artistName = (item['artist'] as Map?)?['name'] as String?;
    if (title == null || title.isEmpty) return null;
    if (artistName == null || artistName.isEmpty) return null;
    final duration = (item['duration'] as num?)?.toInt();
    return ImportedTrack(
      title: title,
      artists: [artistName],
      durationMs: duration != null ? duration * 1000 : null,
      coverUrl: (item['album'] as Map?)?['cover_big'] as String?,
    );
  }
}
