// Tests du résolveur de flux : une seule requête `GET /songs/{id}`, filtrage
// des entrées `downloadUrl` dégradées (sans url, sans libellé, url invalide,
// non .mp4) et meilleur débit d'abord (review focus 3, audit §4).
//
// Tout se passe en MockClient (package:http/testing) : aucune requête réseau
// réelle dans cette tâche (la preuve vivante est portée par la tâche 7).
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/repositories/stream_resolver_impl.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Morceau de catalogue tel que rendu par la recherche : sans flux résolu.
const Song _catalogSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

ListenFreeStreamResolver _resolverWith(
  Future<http.Response> Function(http.Request request) handler,
) => ListenFreeStreamResolver(ListenFreeApiClient(client: MockClient(handler)));

/// Détail `/songs/{id}` (`data` est un tableau, audit §3.1) portant les
/// `downloadUrl` fournis.
String _detailBodyWith(List<Map<String, dynamic>> downloadUrl) => jsonEncode({
  'success': true,
  'data': [
    {
      'id': 'WQhKX4KX',
      'name': 'Skyfall',
      'duration': 286,
      'album': {'name': 'Skyfall'},
      'artists': {
        'primary': [
          {'name': 'Adele'},
        ],
      },
      'downloadUrl': downloadUrl,
    },
  ],
});

Failure _failureOf(Result<MediaStream, Failure> result) =>
    result.when(ok: (_) => fail('Ok inattendu'), err: (failure) => failure);

String _codeOf(Result<MediaStream, Failure> result) =>
    result.when(ok: (_) => fail('Ok inattendu'), err: (f) => f.code);

MediaStream _streamOf(Result<MediaStream, Failure> result) => result.when(
  ok: (stream) => stream,
  err: (f) => fail('Err inattendu: ${f.code}'),
);

void main() {
  group('ListenFreeStreamResolver', () {
    test(
      'resolves the song detail to the highest bitrate mp4 stream',
      () async {
        final calls = <Uri>[];
        final resolver = _resolverWith((request) async {
          calls.add(request.url);
          return http.Response(_auditDetailBody, 200);
        });

        final result = await resolver.resolve(_catalogSong);

        final stream = _streamOf(result);
        expect(
          stream.bitrateKbps,
          320,
          reason: 'audit §4 : 320 kbps est le max',
        );
        expect(stream.qualityLabel, '320kbps');
        expect(stream.container, 'mp4');
        expect(stream.url, endsWith('_320.mp4'));
        expect(
          calls,
          hasLength(1),
          reason: 'une seule requête réseau par résolution',
        );
        expect(calls.single.path, endsWith('/songs/WQhKX4KX'));
      },
    );

    test('resolve result exposes hasPlayableStream true', () async {
      final resolver = _resolverWith(
        (request) async => http.Response(_auditDetailBody, 200),
      );

      expect(
        _catalogSong.hasPlayableStream,
        isFalse,
        reason: 'le catalogue brut n\'offre aucune lecture active',
      );

      final playable = Song(
        id: _catalogSong.id,
        title: _catalogSong.title,
        artists: _catalogSong.artists,
        durationSeconds: _catalogSong.durationSeconds,
        resolvedStream: _streamOf(await resolver.resolve(_catalogSong)),
      );

      expect(playable.hasPlayableStream, isTrue);
    });

    test(
      'entry without url is skipped and missing all yields stream_missing',
      () async {
        final resolver = _resolverWith(
          (request) async => http.Response(_detailBodyWith([{}]), 200),
        );

        final result = await resolver.resolve(_catalogSong);

        expect(_codeOf(result), 'stream_missing');
        expect(_failureOf(result), isA<StreamFailure>());
      },
    );

    test('entry without quality label is dropped (review focus 3)', () async {
      final resolver = _resolverWith(
        (request) async => http.Response(
          _detailBodyWith([
            {'url': 'https://aac.saavncdn.com/632/2c55_a_320.mp4'},
          ]),
          200,
        ),
      );

      expect(_codeOf(await resolver.resolve(_catalogSong)), 'stream_missing');
    });

    test('non mp4 urls are rejected -> stream_missing', () async {
      final resolver = _resolverWith(
        (request) async => http.Response(
          _detailBodyWith([
            {
              'quality': '12kbps',
              'url': 'https://aac.saavncdn.com/632/2c55_a_12.m3a',
            },
            {
              'quality': '320kbps',
              'url': 'https://aac.saavncdn.com/632/2c55_a_320.m3a',
            },
          ]),
          200,
        ),
      );

      expect(_codeOf(await resolver.resolve(_catalogSong)), 'stream_missing');
    });

    test('invalid urls are rejected even when they end with .mp4', () async {
      final resolver = _resolverWith(
        (request) async => http.Response(
          _detailBodyWith([
            // Uri.tryParse échoue sur la première, la seconde est relative.
            {'quality': '320kbps', 'url': '://broken_320.mp4'},
            {'quality': '160kbps', 'url': '/audio/relative_160.mp4'},
          ]),
          200,
        ),
      );

      expect(
        _codeOf(await resolver.resolve(_catalogSong)),
        'stream_missing',
        reason: 'une URL non montable n\'est jamais une offre de lecture',
      );
    });

    test('invalid best entry falls back to the best playable one', () async {
      final resolver = _resolverWith(
        (request) async => http.Response(
          _detailBodyWith([
            {
              'quality': '160kbps',
              'url': 'https://aac.saavncdn.com/632/2c55_a_160.mp4',
            },
            {'quality': '320kbps', 'url': '://broken_320.mp4'},
          ]),
          200,
        ),
      );

      final stream = _streamOf(await resolver.resolve(_catalogSong));

      expect(stream.bitrateKbps, 160, reason: 'la 320 dégradée est écartée');
      expect(stream.container, 'mp4');
    });

    test('song detail 404 maps to not_found', () async {
      final resolver = _resolverWith(
        (request) async => http.Response('missing', 404),
      );

      final result = await resolver.resolve(_catalogSong);

      expect(_codeOf(result), 'not_found');
      expect(_failureOf(result), isA<NotFoundFailure>());
    });

    test('network failure maps to no_connection', () async {
      var calls = 0;
      final resolver = _resolverWith((request) async {
        calls++;
        throw const SocketException('network down');
      });

      final result = await resolver.resolve(_catalogSong);

      expect(_codeOf(result), 'no_connection');
      expect(calls, 1, reason: 'coupure globale : sortie immédiate');
    });

    test('corrupt body maps to invalid_json', () async {
      final resolver = _resolverWith(
        (request) async =>
            http.Response('<html><body>site web</body></html>', 200),
      );

      expect(_codeOf(await resolver.resolve(_catalogSong)), 'invalid_json');
    });

    test('detail missing id or name maps to incomplete_data', () async {
      final body = jsonEncode({
        'success': true,
        'data': [
          {
            'downloadUrl': [
              {
                'quality': '320kbps',
                'url': 'https://aac.saavncdn.com/632/2c55_a_320.mp4',
              },
            ],
          },
        ],
      });
      final resolver = _resolverWith(
        (request) async => http.Response(body, 200),
      );

      expect(_codeOf(await resolver.resolve(_catalogSong)), 'incomplete_data');
    });
  });
}

// Corps réel de GET /api/songs/WQhKX4KX (audit §3.1 et §4) : les cinq débits
// 12/48/96/160/320 kbps, tous en .mp4.
const String _auditDetailBody = r'''
{"success":true,"data":[{
  "id":"WQhKX4KX","name":"Skyfall","type":"song","year":"2012",
  "duration":286,"language":"english",
  "album":{"id":"17551313","name":"Skyfall"},
  "artists":{"primary":[{"id":"610905","name":"Adele"}]},
  "image":[{"quality":"500x500","url":"https://c.saavncdn.com/2c55/500x500.jpg"}],
  "downloadUrl":[
    {"quality":"12kbps","url":"https://aac.saavncdn.com/632/2c55_a_12.mp4"},
    {"quality":"48kbps","url":"https://aac.saavncdn.com/632/2c55_a_48.mp4"},
    {"quality":"96kbps","url":"https://aac.saavncdn.com/632/2c55_a_96.mp4"},
    {"quality":"160kbps","url":"https://aac.saavncdn.com/632/2c55_a_160.mp4"},
    {"quality":"320kbps","url":"https://aac.saavncdn.com/632/2c55_a_320.mp4"}
  ]
}]}
''';
