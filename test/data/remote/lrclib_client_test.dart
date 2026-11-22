// Tests du client LRCLIB (Lot J) — TDD : ecrit AVANT
// lib/data/remote/lrclib_client.dart. Aucun reseau : MockClient partout.
import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/lrclib_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

LrclibClient _client(Future<http.Response> Function(http.Request) handler) =>
    LrclibClient(client: MockClient(handler));

void main() {
  group('LrclibClient.fetchLyrics', () {
    test('200 synchronise + brut → Ok, champs et URI encodes', () async {
      http.Request? seen;
      final client = _client((request) async {
        seen = request;
        return http.Response(
          jsonEncode({
            'id': 1,
            'syncedLyrics': '[00:00.15] Is this the real life?',
            'plainLyrics': 'Is this the real life?',
          }),
          200,
        );
      });

      final result = await client.fetchLyrics(
        trackName: 'Bohemian Rhapsody',
        artistName: 'Queen',
      );

      expect(result, isA<Ok<LrclibLyrics, Failure>>());
      final lyrics = (result as Ok<LrclibLyrics, Failure>).value;
      expect(lyrics.syncedLyrics, '[00:00.15] Is this the real life?');
      expect(lyrics.plainLyrics, 'Is this the real life?');
      expect(
        seen!.url.queryParameters['track_name'],
        'Bohemian Rhapsody',
        reason: 'parametre track_name requis par LRCLIB',
      );
      expect(seen!.url.queryParameters['artist_name'], 'Queen');
      expect(seen!.url.host, 'lrclib.net');
      expect(seen!.url.path, '/api/get');
    });

    test('200 sans paroles (champs null) → Ok avec champs null', () async {
      final client = _client(
        (_) async => http.Response(
          jsonEncode({'id': 1, 'syncedLyrics': null, 'plainLyrics': null}),
          200,
        ),
      );

      final result = await client.fetchLyrics(
        trackName: 'x',
        artistName: 'y',
      );

      final lyrics = (result as Ok<LrclibLyrics, Failure>).value;
      expect(lyrics.syncedLyrics, isNull);
      expect(lyrics.plainLyrics, isNull);
    });

    test('404 → Err NotFoundFailure (aucune parole pour ce morceau)', () async {
      final client = _client((_) async => http.Response('{}', 404));

      final result = await client.fetchLyrics(
        trackName: 'x',
        artistName: 'y',
      );

      expect(
        (result as Err<LrclibLyrics, Failure>).failure,
        const NotFoundFailure('x'),
      );
    });

    test('500 → Err HttpFailure(500)', () async {
      final client = _client((_) async => http.Response('boom', 500));

      final result = await client.fetchLyrics(
        trackName: 'x',
        artistName: 'y',
      );

      expect(
        (result as Err<LrclibLyrics, Failure>).failure,
        const HttpFailure(500),
      );
    });

    test('corps non JSON → Err InvalidJsonFailure', () async {
      final client = _client((_) async => http.Response('not json', 200));

      final result = await client.fetchLyrics(
        trackName: 'x',
        artistName: 'y',
      );

      expect(
        (result as Err<LrclibLyrics, Failure>).failure,
        const InvalidJsonFailure(),
      );
    });
  });
}
