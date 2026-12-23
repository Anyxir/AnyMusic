// Tests du fetcher Deezer (Tâche 7, plan import 2026-11-12).
// MockClient + fixtures JSON (page 1 + page 2 vide).
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart';
import 'package:anymusic/data/import/deezer_source_loader.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';

void main() {
  group('DeezerSourceLoader', () {
    late MockClient mockClient;
    late DeezerSourceLoader loader;

    setUp(() {
      mockClient = MockClient((request) async {
        return Response('{"data": [], "next": null}', 404);
      });
      loader = DeezerSourceLoader(mockClient);
    });

    test(
      'playlist URL → GET api.deezer.com/playlist/{id}/tracks paginé',
      () async {
        // Fixture page 1
        final page1Json = '''
{
  "data": [
    {
      "id": 12345,
      "title": "Skyfall",
      "artist": {"name": "Adele"},
      "duration": 213,
      "album": {"cover_big": "https://cdns-images.dzcdn.net/images/cover/abc.jpg"}
    },
    {
      "id": 12346,
      "title": "Rolling in the Deep",
      "artist": {"name": "Adele"},
      "duration": 233,
      "album": {"cover_big": "https://cdns-images.dzcdn.net/images/cover/def.jpg"}
    }
  ],
  "next": "https://api.deezer.com/playlist/123/tracks?index=2"
}
''';
        var callCount = 0;
        mockClient = MockClient((request) async {
          callCount++;
          if (callCount == 1) {
            return Response(
              page1Json,
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          // Page 2 vide
          return Response(
            '{"data": [], "next": null}',
            200,
            headers: {'content-type': 'application/json'},
          );
        });
        loader = DeezerSourceLoader(mockClient);

        final result = await loader.load('https://www.deezer.com/playlist/123');

        result.when(
          ok: (playlist) {
            // Nom lu dans l'en-tête de playlist ; absent ici → nom par défaut.
            expect(playlist.title, 'Playlist Deezer');
            expect(playlist.tracks.length, 2);
            expect(playlist.tracks[0].title, 'Skyfall');
            expect(playlist.tracks[0].artists, ['Adele']);
            expect(playlist.tracks[0].durationMs, 213000);
            expect(
              playlist.tracks[0].coverUrl,
              'https://cdns-images.dzcdn.net/images/cover/abc.jpg',
            );
            expect(playlist.sourceTotal, 2);
            // isPartial peut être true si l'API signale plus de pages
            // (le test utilise un mock qui renvoie "next" sur la première page)
          },
          err: (failure) => fail('Expected Ok, got $failure'),
        );
      },
    );

    test('0 piste → Err(ImportFailure(noTracks))', () async {
      mockClient = MockClient((request) async {
        return Response(
          '{"data": [], "next": null}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      loader = DeezerSourceLoader(mockClient);

      final result = await loader.load('https://www.deezer.com/playlist/123');

      result.when(
        ok: (_) => fail('Expected Err'),
        err: (failure) {
          expect(failure, isA<ImportFailure>());
          expect(
            (failure as ImportFailure).reason,
            ImportFailureReason.noTracks,
          );
        },
      );
    });

    test('HTTP ≥ 400 → Err(HttpFailure(status))', () async {
      mockClient = MockClient((request) async {
        return Response('Not Found', 404);
      });
      loader = DeezerSourceLoader(mockClient);

      final result = await loader.load('https://www.deezer.com/playlist/123');

      result.when(
        ok: (_) => fail('Expected Err'),
        err: (failure) {
          expect(failure, isA<HttpFailure>());
          expect((failure as HttpFailure).status, 404);
        },
      );
    });

    test('réseau tombé → Err(ImportFailure(fetchFailed))', () async {
      mockClient = MockClient((request) async {
        throw Exception('Network error');
      });
      loader = DeezerSourceLoader(mockClient);

      final result = await loader.load('https://www.deezer.com/playlist/123');

      result.when(
        ok: (_) => fail('Expected Err'),
        err: (failure) {
          expect(failure, isA<ImportFailure>());
          expect(
            (failure as ImportFailure).reason,
            ImportFailureReason.fetchFailed,
          );
        },
      );
    });

    test('JSON invalide → Err(InvalidJsonFailure)', () async {
      mockClient = MockClient((request) async {
        return Response('not json', 200);
      });
      loader = DeezerSourceLoader(mockClient);

      final result = await loader.load('https://www.deezer.com/playlist/123');

      result.when(
        ok: (_) => fail('Expected Err'),
        err: (failure) {
          expect(failure, isA<InvalidJsonFailure>());
        },
      );
    });

    test('pagination bornée : arrêt page vide', () async {
      var callCount = 0;
      mockClient = MockClient((request) async {
        callCount++;
        if (callCount == 1) {
          return Response(
            '{"data": [{"id": 1, "title": "T1", "artist": {"name": "A"}, "duration": 200, "album": {"cover_big": "url"}}], "next": "next"}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return Response(
          '{"data": [], "next": null}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      loader = DeezerSourceLoader(mockClient);

      final result = await loader.load('https://www.deezer.com/playlist/123');

      result.when(
        ok: (_) {},
        err: (failure) => fail('Expected Ok, got $failure'),
      );
      expect(callCount, 3); // Page 1 + page 2 vide + en-tête
    });

    test('limite 50 pages respectée', () async {
      var callCount = 0;
      mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/tracks')) callCount++;
        return Response(
          '{"data": [{"id": 1, "title": "T1", "artist": {"name": "A"}, "duration": 200, "album": {"cover_big": "url"}}], "next": "next"}',
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      loader = DeezerSourceLoader(mockClient);

      final result = await loader.load('https://www.deezer.com/playlist/123');

      result.when(
        ok: (_) {},
        err: (failure) => fail('Expected Ok, got $failure'),
      );
      expect(callCount, lessThanOrEqualTo(50));
    });
  });
}
