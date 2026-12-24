// Tests du repository catalogue : les 6 opérations du contrat branchées sur
// le client ListenFree et les formes réelles de l'audit §3.1.
//
// MockClient uniquement (package:http/testing) : aucune requête réseau
// réelle dans cette tâche. Le client réel reste dans la boucle — ses
// politiques de repli bornées sont donc exercées telles quelles.
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/repositories/music_catalog_repository_impl.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Entrée morceau réelle (audit §3.1, exemple de `/search/songs?query=adele`).
const String _songEntry =
    '{"id":"WQhKX4KX","name":"Skyfall","type":"song","year":"2012",'
    '"duration":286,"language":"english",'
    '"url":"https://www.jiosaavn.com/song/skyfall/abc",'
    '"album":{"id":"17551313","name":"Skyfall"},'
    '"artists":{"primary":[{"id":"610905","name":"Adele"}]},'
    '"image":[{"quality":"500x500",'
    '"url":"https://c.saavncdn.com/images/skyfall.jpg"}],'
    '"downloadUrl":[{"quality":"12kbps",'
    '"url":"https://aac.saavncdn.com/skyfall_12.mp4"},'
    '{"quality":"320kbps","url":"https://aac.saavncdn.com/skyfall_320.mp4"}]}';

/// `GET /search/songs` : `{success,data:{total,start,results}}` (audit §3.1).
String _searchBody({int start = 0, String results = '[$_songEntry]'}) =>
    '{"success":true,"data":{"total":87,"start":$start,"results":$results}}';

/// `GET /songs/{id}` : `data` est un **tableau** (audit §3.1, ligne 5).
const String _songDetailBody = '{"success":true,"data":[$_songEntry]}';

/// `GET /songs/{id}/suggestions` : `data` est un tableau (ligne 6).
const String _suggestionsBody =
    '{"success":true,"data":[$_songEntry,$_songEntry]}';

/// `GET /artists/{id}` : `{data:{id,name,bio,image,topSongs,…}}` (ligne 8).
final String _artistBody =
    '{"success":true,"data":{"id":"610905","name":"Adele",'
    '"bio":"British singer.",'
    '"image":[{"quality":"500x500","url":"https://c.saavncdn.com/adele.jpg"}],'
    '"topSongs":[$_songEntry]}}';

/// `GET /artists/{id}/songs` : `{success,data:{total,songs}}` (ligne 9).
const String _artistSongsBody =
    '{"success":true,"data":{"total":87,"songs":[$_songEntry]}}';

/// `GET /albums?id=…` : `{success,data:{id,name,year,songs,…}}` (ligne 7).
const String _albumBody =
    '{"success":true,"data":{"id":"17551313","name":"Skyfall",'
    '"year":"2012","artists":{"primary":[{"id":"610905","name":"Adele"}]},'
    '"image":[{"quality":"500x500","url":"https://c.saavncdn.com/cover.jpg"}],'
    '"songs":[$_songEntry]}}';

http.Response _ok(String body) => http.Response(body, 200);

/// Client réel + MockClient enregistreur : chaque appel est tracé, la
/// réponse vient de [responder] (index d'appel 1-based, URL appelée).
({ListenFreeApiClient api, List<Uri> calls}) _recording({
  required http.Response Function(int call, Uri url) responder,
}) {
  final calls = <Uri>[];
  final api = ListenFreeApiClient(
    client: MockClient((request) async {
      calls.add(request.url);
      return responder(calls.length, request.url);
    }),
  );
  return (api: api, calls: calls);
}

T _valueOf<T>(Result<T, Failure> result) => result.when(
  ok: (value) => value,
  err: (failure) => fail('Err inattendu: ${failure.code}'),
);

String _codeOf<T>(Result<T, Failure> result) => result.when(
  ok: (_) => fail('Ok inattendu'),
  err: (failure) => failure.code,
);

Failure _failureOf<T>(Result<T, Failure> result) =>
    result.when(ok: (_) => fail('Ok inattendu'), err: (failure) => failure);

void main() {
  group('ListenFreeMusicCatalogRepository', () {
    test('search uses /search/songs with query and page', () async {
      final recorder = _recording(responder: (_, _) => _ok(_searchBody()));
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final page = _valueOf(await repo.search('adele'));

      expect(
        recorder.calls,
        hasLength(1),
        reason: 'une seule requête par opération',
      );
      expect(
        recorder.calls.single.toString(),
        '${kListenFreeBases[0]}/search/songs?query=adele&page=0&limit=10',
      );
      expect(page.total, 87);
      expect(page.page, 0);
      expect(page.songs, hasLength(1));
      final song = page.songs.single;
      expect(song.id, 'WQhKX4KX');
      expect(song.title, 'Skyfall');
      expect(song.artists, ['Adele']);
      expect(song.albumName, 'Skyfall');
      expect(song.durationSeconds, 286);
      expect(song.coverUrl, 'https://c.saavncdn.com/images/skyfall.jpg');
    });

    test('search paginates with the page param', () async {
      final recorder = _recording(
        responder: (_, _) => _ok(_searchBody(start: 20)),
      );
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final page = _valueOf(await repo.search('adele', page: 2));

      expect(recorder.calls.single.toString(), contains('page=2'));
      expect(page.page, 2, reason: 'start=20 avec limit=10 → page 2');
    });

    test('song maps the real detail shape', () async {
      final recorder = _recording(responder: (_, _) => _ok(_songDetailBody));
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final song = _valueOf(await repo.song('WQhKX4KX'));

      expect(recorder.calls, hasLength(1));
      expect(
        recorder.calls.single.toString(),
        '${kListenFreeBases[0]}/songs/WQhKX4KX',
      );
      expect(song.id, 'WQhKX4KX');
      expect(song.title, 'Skyfall');
      expect(song.artists, ['Adele']);
      expect(song.durationSeconds, 286);
      // Résolution différée : une entrée de catalogue n'attient aucun flux
      // (StreamResolver.resolve est l'opération séparée de lecture).
      expect(song.resolvedStream, isNull);
      expect(song.hasPlayableStream, isFalse);
    });

    test('suggestions maps the data array and passes the limit', () async {
      final recorder = _recording(responder: (_, _) => _ok(_suggestionsBody));
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final songs = _valueOf(await repo.suggestions('WQhKX4KX'));

      expect(recorder.calls, hasLength(1));
      expect(
        recorder.calls.single.toString(),
        '${kListenFreeBases[0]}/songs/WQhKX4KX/suggestions?limit=10',
      );
      expect(songs, hasLength(2));
      expect(songs.every((song) => song.id == 'WQhKX4KX'), isTrue);

      await repo.suggestions('WQhKX4KX', limit: 3);
      expect(recorder.calls.last.toString(), contains('limit=3'));
    });

    test('artist maps bio and top songs', () async {
      final recorder = _recording(responder: (_, _) => _ok(_artistBody));
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final artist = _valueOf(await repo.artist('610905'));

      expect(recorder.calls, hasLength(1));
      expect(
        recorder.calls.single.toString(),
        '${kListenFreeBases[0]}/artists/610905',
      );
      expect(artist.id, '610905');
      expect(artist.name, 'Adele');
      expect(artist.bio, 'British singer.');
      expect(artist.imageUrl, 'https://c.saavncdn.com/adele.jpg');
      expect(artist.topSongs, hasLength(1));
      expect(artist.topSongs.single.id, 'WQhKX4KX');
    });

    test('artist songs paginates with page param', () async {
      final recorder = _recording(responder: (_, _) => _ok(_artistSongsBody));
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final songs = _valueOf(await repo.artistSongs('610905', page: 2));

      expect(recorder.calls, hasLength(1));
      expect(
        recorder.calls.single.toString(),
        '${kListenFreeBases[0]}/artists/610905/songs?page=2',
      );
      expect(songs, hasLength(1));
      expect(songs.single.id, 'WQhKX4KX');
    });

    test('album maps the real album shape', () async {
      final recorder = _recording(responder: (_, _) => _ok(_albumBody));
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final album = _valueOf(await repo.album('17551313'));

      expect(recorder.calls, hasLength(1));
      expect(
        recorder.calls.single.toString(),
        '${kListenFreeBases[0]}/albums?id=17551313',
      );
      expect(album.id, '17551313');
      expect(album.title, 'Skyfall');
      expect(album.artistName, 'Adele');
      expect(album.coverUrl, 'https://c.saavncdn.com/cover.jpg');
      expect(album.songs, hasLength(1));
      expect(album.songs.single.id, 'WQhKX4KX');
    });

    test('404 maps to not_found with the requested id', () async {
      final recorder = _recording(
        responder: (_, _) => http.Response('not found', 404),
      );
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final result = await repo.song('missing-id');
      final failure = _failureOf(result);

      expect(failure.code, 'not_found');
      expect(failure, isA<NotFoundFailure>());
      expect((failure as NotFoundFailure).id, 'missing-id');
      expect(
        recorder.calls,
        hasLength(4),
        reason: 'repli borné interne, une seule séquence',
      );
    });

    test('rate limited maps to rate_limited', () async {
      final recorder = _recording(
        responder: (_, _) =>
            http.Response('slow down', 429, headers: {'retry-after': '0'}),
      );
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final result = await repo.search('adele');
      final failure = _failureOf(result);

      expect(failure.code, 'rate_limited');
      expect(failure, isA<RateLimitedFailure>());
      expect(
        recorder.calls,
        hasLength(4),
        reason: '429 borné : une seule séquence de repli',
      );
    });

    test('socket error maps to no_connection', () async {
      var calls = 0;
      final api = ListenFreeApiClient(
        client: MockClient((request) async {
          calls++;
          throw const SocketException('network down');
        }),
      );
      final repo = ListenFreeMusicCatalogRepository(api);

      final result = await repo.search('adele');

      expect(_codeOf(result), 'no_connection');
      expect(
        calls,
        1,
        reason: 'coupure globale : sortie immédiate, jamais de contenu inventé',
      );
    });

    test('corrupt json maps to invalid_json', () async {
      final recorder = _recording(responder: (_, _) => _ok('{not json'));
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final result = await repo.search('adele');

      expect(_codeOf(result), 'invalid_json');
      expect(
        recorder.calls,
        hasLength(4),
        reason: 'un seul repli borné, pas de retry',
      );
    });

    test('missing required field maps to incomplete_data', () async {
      final recorder = _recording(
        responder: (_, _) =>
            _ok('{"success":true,"data":{"total":1,"start":0,"results":[{}]}}'),
      );
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final result = await repo.search('adele');

      expect(_codeOf(result), 'incomplete_data');
      expect(
        recorder.calls,
        hasLength(1),
        reason: 'enveloppe acceptée : échec au mapping seul',
      );
    });

    test('exhausted bases propagate the client failure', () async {
      final recorder = _recording(
        responder: (_, _) => http.Response('server error', 500),
      );
      final repo = ListenFreeMusicCatalogRepository(recorder.api);

      final result = await repo.album('17551313');

      expect(_codeOf(result), 'http_500');
      expect(recorder.calls, hasLength(4));
    });

    test('contract exposes no write operations', () {
      for (final path in [
        'lib/domain/repositories/music_catalog_repository.dart',
        'lib/data/repositories/music_catalog_repository_impl.dart',
      ]) {
        final source = File(path).readAsStringSync();
        expect(
          RegExp(r'\.(post|put|patch|delete)\s*\(').hasMatch(source),
          isFalse,
          reason: 'C1 : lecture seule dans $path',
        );
      }
    });
  });

  test('artistes et playlists : recherche, noms décodés, image absente', () async {
    final paths = <String>[];
    final repo = ListenFreeMusicCatalogRepository(
      ListenFreeApiClient(
        client: MockClient((request) async {
          paths.add(request.url.path);
          if (request.url.path.endsWith('/playlists') &&
              !request.url.path.contains('search')) {
            return _ok(
              '{"success":true,"data":{"id":"7","name":"Rock &amp; Roll",'
              '"image":[],"songs":[$_songEntry]}}',
            );
          }
          return _ok(
            '{"success":true,"data":{"total":1,"start":-2,"results":['
            '{"id":"7","name":"Rock &amp; Roll","image":[{"quality":"500x500",'
            '"url":"https://x.test/asset/placeholder.svg"}]}]}}',
          );
        }),
      ),
    );
    final artists = await repo.searchArtists('rock');
    expect((artists as Ok).value, [
      const ArtistSummary(id: '7', name: 'Rock & Roll'),
    ]);
    final playlists = await repo.searchPlaylists('rock');
    expect((playlists as Ok).value, [
      const PlaylistSummary(id: '7', name: 'Rock & Roll'),
    ]);
    final playlist = await repo.playlist('7');
    final value = (playlist as Ok<Playlist, Failure>).value;
    expect(value.name, 'Rock & Roll');
    expect(value.songs.single.title, 'Skyfall');
    expect(paths, [
      '/api/search/artists',
      '/api/search/playlists',
      '/api/playlists',
    ]);
  });
}
