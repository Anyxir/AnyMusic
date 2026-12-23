/// Import SoundCloud (playlist / « set » public) via l'API web publique
/// `api-v2.soundcloud.com` : la clé client publique est lue dans les
/// scripts du site, puis `resolve` donne le set et `tracks?ids=` complète
/// les titres que la réponse ne détaille pas (au-delà des 5 premiers).
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/import/import_http.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:http/http.dart';

class SoundCloudSourceLoader implements PlaylistSourceLoader {
  SoundCloudSourceLoader(this._client);

  final Client _client;

  /// Clé client mise en cache pour la session.
  String? _clientId;

  static const _batch = 50;

  @override
  Future<Result<ImportedPlaylist, Failure>> load(String url) async {
    var uri = parseImportUrl(url);
    if (uri == null || !uri.host.contains('soundcloud')) {
      return const Err(ImportFailure(ImportFailureReason.unsupportedHost));
    }
    try {
      if (uri.host.startsWith('on.')) {
        uri = await resolveShortLink(_client, uri);
      }
      // Lien propre : sans paramètres de partage, hôte principal.
      final clean = Uri.https('soundcloud.com', uri.path);
      final clientId = _clientId ??= await _fetchClientId();
      if (clientId == null) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
      final res = await importGet(
        _client,
        Uri.https('api-v2.soundcloud.com', '/resolve', {
          'url': clean.toString(),
          'client_id': clientId,
        }),
      );
      if (res.statusCode == 401 || res.statusCode == 403) {
        _clientId = null;
      }
      if (res.statusCode >= 400) {
        return const Err(ImportFailure(ImportFailureReason.fetchFailed));
      }
      final set = jsonDecode(utf8Body(res));
      if (set is! Map || set['kind'] != 'playlist') {
        return const Err(ImportFailure(ImportFailureReason.unsupportedHost));
      }
      final raw = (set['tracks'] as List? ?? const []).whereType<Map>();
      final full = <int, Map>{};
      final missing = <int>[];
      for (final t in raw) {
        final id = (t['id'] as num?)?.toInt();
        if (id == null) continue;
        if (t['title'] is String) {
          full[id] = t;
        } else {
          missing.add(id);
        }
      }
      for (var i = 0; i < missing.length; i += _batch) {
        final ids = missing.skip(i).take(_batch).join(',');
        final r = await importGet(
          _client,
          Uri.https('api-v2.soundcloud.com', '/tracks', {
            'ids': ids,
            'client_id': clientId,
          }),
        );
        if (r.statusCode >= 400) break;
        final list = jsonDecode(utf8Body(r));
        if (list is! List) break;
        for (final t in list.whereType<Map>()) {
          final id = (t['id'] as num?)?.toInt();
          if (id != null) full[id] = t;
        }
      }
      final tracks = <ImportedTrack>[];
      for (final t in raw) {
        final full0 = full[(t['id'] as num?)?.toInt()];
        if (full0 == null) continue;
        final track = _mapTrack(full0);
        if (track != null) tracks.add(track);
      }
      if (tracks.isEmpty) {
        return const Err(ImportFailure(ImportFailureReason.noTracks));
      }
      final total = (set['track_count'] as num?)?.toInt();
      final name = set['title'] as String?;
      return Ok(
        ImportedPlaylist(
          title: (name == null || name.isEmpty) ? 'Playlist SoundCloud' : name,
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

  ImportedTrack? _mapTrack(Map t) {
    final rawTitle = t['title'] as String?;
    if (rawTitle == null || rawTitle.isEmpty) return null;
    final meta = t['publisher_metadata'];
    var artist =
        (meta is Map ? meta['artist'] as String? : null) ??
        (t['user'] is Map ? t['user']['username'] as String? : null) ??
        '';
    var title = cleanTrackTitle(rawTitle);
    final split = splitArtistTitle(title);
    if (split != null) {
      artist = split.$1;
      title = split.$2;
    }
    if (artist.trim().isEmpty) return null;
    final art =
        (t['artwork_url'] as String?) ??
        (t['user'] is Map ? t['user']['avatar_url'] as String? : null);
    return ImportedTrack(
      title: title,
      artists: [artist.trim()],
      durationMs: (t['duration'] as num?)?.toInt(),
      coverUrl: art?.replaceFirst('-large.', '-t500x500.'),
    );
  }

  /// Lit la clé client publique dans les scripts du site.
  Future<String?> _fetchClientId() async {
    final home = await importGet(_client, Uri.https('soundcloud.com', '/'));
    if (home.statusCode >= 400) return null;
    final scripts = RegExp(
      r'<script crossorigin src="(https://a-v2\.sndcdn\.com/assets/[^"]+\.js)"',
    ).allMatches(utf8Body(home)).map((m) => m.group(1)!).toList().reversed;
    for (final src in scripts) {
      final js = await importGet(_client, Uri.parse(src));
      final m = RegExp(r'client_id\s*[:=]\s*"([A-Za-z0-9]{32})"')
          .firstMatch(utf8Body(js));
      if (m != null) return m.group(1);
    }
    return null;
  }
}
