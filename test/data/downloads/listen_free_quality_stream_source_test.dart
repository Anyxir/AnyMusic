// Tests de l'adaptateur de production `QualityStreamSource` (Phase D,
// tâche 4 — fix round, correction 1) : le repli de qualité (320 kbps → plus
// bas) a besoin de la **gamme complète** des flux offertes, que
// `StreamResolver.resolve` ne rend jamais (il ne rend que le meilleur).
//
// L'adaptateur réutilise le `GET /songs/{id}` EXISTANT (client ListenFree,
// mêmes mappers que le résolveur réseau) : aucun nouvel endpoint (C1), une
// seule requête par consultation (C2), aucun en-tête secret. Tout se passe
// en MockClient — aucune requête réseau réelle.
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/downloads/listen_free_quality_stream_source.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Morceau de catalogue sans flux résolu (la source va le chercher).
const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

/// En-têtes de transport tolérés : tout autre nom serait un en-tête ajouté
/// par l'application — donc potentiellement un secret en dur (C1 / brief).
const Set<String> kTransportHeaders = {
  'accept',
  'accept-encoding',
  'accept-language',
  'cache-control',
  'connection',
  'content-length',
  'content-type',
  'host',
  'if-modified-since',
  'if-none-match',
  'pragma',
  'range',
  'referer',
  'user-agent',
};

/// Détail `/songs/{id}` (`data` est un tableau, audit §3.1) portant les
/// `downloadUrl` fournis.
String detailBodyWith(List<Map<String, dynamic>> downloadUrl) => jsonEncode({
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

/// Gamme réelle de l'audit §4, volontairement **croissante** dans la
/// réponse : la source doit la rendre décroissante.
const List<Map<String, dynamic>> kAscendingRange = [
  {'quality': '12kbps', 'url': 'https://aac.saavncdn.com/632/2c55_a_12.mp4'},
  {'quality': '48kbps', 'url': 'https://aac.saavncdn.com/632/2c55_a_48.mp4'},
  {'quality': '96kbps', 'url': 'https://aac.saavncdn.com/632/2c55_a_96.mp4'},
  {'quality': '160kbps', 'url': 'https://aac.saavncdn.com/632/2c55_a_160.mp4'},
  {'quality': '320kbps', 'url': 'https://aac.saavncdn.com/632/2c55_a_320.mp4'},
];

ListenFreeQualityStreamSource sourceWith(
  Future<http.Response> Function(http.Request request) handler,
) => ListenFreeQualityStreamSource(
  ListenFreeApiClient(client: MockClient(handler)),
);

String codeOf(Result<List<MediaStream>, Failure> result) => result.when(
  ok: (_) => fail('Ok inattendu'),
  err: (failure) => failure.code,
);

List<MediaStream> streamsOf(Result<List<MediaStream>, Failure> result) => result
    .when(ok: (value) => value, err: (f) => fail('Err inattendu: ${f.code}'));

void main() {
  group('ListenFreeQualityStreamSource', () {
    test(
      'gamme complète rendue du meilleur au plus bas, une seule requête GET',
      () async {
        final calls = <http.Request>[];
        final source = sourceWith((request) async {
          calls.add(request);
          return http.Response(detailBodyWith(kAscendingRange), 200);
        });

        final result = await source.streams(kSong);

        final streams = streamsOf(result);
        expect(streams, isNotEmpty, reason: 'liste des qualités non vide');
        expect(streams.map((s) => s.bitrateKbps), [
          320,
          160,
          96,
          48,
          12,
        ], reason: 'tri décroissant, même si la réponse est croissante');
        expect(
          streams.first.url,
          endsWith('_320.mp4'),
          reason: 'le 320 d’abord : cible du téléchargement par défaut',
        );
        expect(calls.map((r) => r.method), ['GET'], reason: 'GET seul (C1)');
        expect(
          calls.single.url.path,
          endsWith('/songs/WQhKX4KX'),
          reason: 'le détail existant, aucun nouvel endpoint',
        );
      },
    );

    test('aucun en-tête secret sur la requête (C1)', () async {
      final calls = <http.Request>[];
      final source = sourceWith((request) async {
        calls.add(request);
        return http.Response(detailBodyWith(kAscendingRange), 200);
      });

      await source.streams(kSong);

      final headers = calls.single.headers;
      expect(
        headers.keys
            .map((k) => k.toLowerCase())
            .where((k) => !kTransportHeaders.contains(k)),
        isEmpty,
        reason: 'aucun en-tête ajouté par l’application (donc aucun secret)',
      );
      expect(
        headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
        reason: 'aucune authentification en en-tête',
      );
    });

    test(
      'aucune entrée jouable → stream_missing, jamais une liste vide',
      () async {
        final source = sourceWith(
          (request) async => http.Response(detailBodyWith(const [{}]), 200),
        );

        final result = await source.streams(kSong);

        expect(codeOf(result), 'stream_missing');
      },
    );

    test('entrée relative (non absolue) écartée → stream_missing', () async {
      final source = sourceWith(
        (request) async => http.Response(
          detailBodyWith(const [
            {'quality': '320kbps', 'url': '/api/relative_320.mp4'},
          ]),
          200,
        ),
      );

      final result = await source.streams(kSong);

      expect(
        codeOf(result),
        'stream_missing',
        reason: 'une URL relative n’est pas un flux jouable',
      );
    });

    test(
      'détail sans id/nom → incomplete_data (structure corrompue)',
      () async {
        final source = sourceWith(
          (request) async => http.Response(
            jsonEncode({
              'success': true,
              'data': [
                {'downloadUrl': kAscendingRange},
              ],
            }),
            200,
          ),
        );

        final result = await source.streams(kSong);

        expect(codeOf(result), 'incomplete_data');
      },
    );

    test(
      '404 → not_found, les autres bases ne changent pas le verdict',
      () async {
        final source = sourceWith(
          (request) async => http.Response('absent', 404),
        );

        final result = await source.streams(kSong);

        expect(codeOf(result), 'not_found');
      },
    );

    test('coupure réseau → no_connection, jamais une exception', () async {
      final source = sourceWith(
        (request) async => throw const SocketException('offline'),
      );

      final result = await source.streams(kSong);

      expect(codeOf(result), 'no_connection');
    });

    test('corps non JSON → invalid_json', () async {
      final source = sourceWith(
        (request) async => http.Response('<html>piège</html>', 200),
      );

      final result = await source.streams(kSong);

      expect(codeOf(result), 'invalid_json');
    });
  });
}
