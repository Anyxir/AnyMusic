// Tests du client ListenFree : repli de bases borné, timeout, annulation.
//
// Tout se passe en MockClient (package:http/testing) : aucune requête réseau
// réelle dans cette tâche.
import 'dart:async';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Corps JSON valide minimal, accepté par l'enveloppe du client.
const String _validBody = '{"a":1}';

/// Corps HTML du genre renvoyé par un base détournée (cas Voxgig).
const String _htmlBody = '<html><body>site web</body></html>';

String _bodyOf(Result<String, Failure> result) => result.when(
  ok: (body) => body,
  err: (f) => fail('Err inattendu: ${f.code}'),
);

String _codeOf(Result<String, Failure> result) =>
    result.when(ok: (_) => fail('Ok inattendu'), err: (f) => f.code);

void main() {
  group('ListenFreeApiClient', () {
    test('kListenFreeBases lists the four spec bases in spec order', () {
      expect(kListenFreeBases, [
        'https://backend2.listenfree.in/api',
        'https://music-api2.albatross0071.workers.dev/api',
        'https://backend.listenfree.in/api',
        'https://music-api.albatross0071.workers.dev/api',
      ]);
    });

    test('first 2xx base wins and returns the body', () async {
      final calls = <Uri>[];
      final api = ListenFreeApiClient(
        client: MockClient((request) async {
          calls.add(request.url);
          return http.Response(_validBody, 200);
        }),
      );

      final result = await api.getJson('/songs?query=adele');

      expect(_bodyOf(result), _validBody);
      expect(
        calls,
        hasLength(1),
        reason: 'un seul appel : la 1re base 2xx gagne',
      );
      expect(
        calls.single.toString(),
        '${kListenFreeBases[0]}/songs?query=adele',
      );
    });

    test('non-2xx moves to the next base in spec order', () async {
      final calls = <Uri>[];
      final api = ListenFreeApiClient(
        client: MockClient((request) async {
          calls.add(request.url);
          final isBase1 = request.url.toString().startsWith(
            kListenFreeBases[0],
          );
          if (isBase1) return http.Response('boom', 500);
          return http.Response(_validBody, 200);
        }),
      );

      final result = await api.getJson('/search/songs?query=adele');

      expect(_bodyOf(result), _validBody);
      expect(calls.map((u) => u.toString()).toList(), [
        '${kListenFreeBases[0]}/search/songs?query=adele',
        '${kListenFreeBases[1]}/search/songs?query=adele',
      ]);
    });

    test(
      '200 with html body yields invalid_json and moves to the next base',
      () async {
        final calls = <Uri>[];
        final api = ListenFreeApiClient(
          client: MockClient((request) async {
            calls.add(request.url);
            if (calls.length == 1) return http.Response(_htmlBody, 200);
            return http.Response(_validBody, 200);
          }),
        );

        final result = await api.getJson('/albums');

        expect(_bodyOf(result), _validBody, reason: 'provenance : 2e base');
        expect(calls, hasLength(2));
        expect(calls[0].toString(), startsWith(kListenFreeBases[0]));
        expect(calls[1].toString(), startsWith(kListenFreeBases[1]));
      },
    );

    test(
      'client parses html 200 as invalid_json and moves to the next base',
      () async {
        var calls = 0;
        final api = ListenFreeApiClient(
          client: MockClient((request) async {
            calls++;
            return http.Response(_htmlBody, 200);
          }),
        );

        final result = await api.getJson('/playlists');

        expect(_codeOf(result), 'invalid_json');
        expect(calls, 4, reason: 'une seule séquence bornée à 4 bases');
      },
    );

    test('all bases exhausted stops after one fallback sequence', () async {
      var calls = 0;
      final api = ListenFreeApiClient(
        client: MockClient((request) async {
          calls++;
          return http.Response('server error', 500);
        }),
      );

      final result = await api.getJson('/songs/some-id');

      expect(_codeOf(result), 'http_500');
      expect(calls, 4, reason: 'pas de 5e appel : pas de boucle de retry');
    });

    test('429 waits 1s x (n+1) then tries the next base', () async {
      final watch = Stopwatch()..start();
      final stamps = <Duration>[];
      var calls = 0;
      final api = ListenFreeApiClient(
        client: MockClient((request) async {
          calls++;
          stamps.add(watch.elapsed);
          if (calls == 1) return http.Response('slow down', 429);
          return http.Response(_validBody, 200);
        }),
      );

      final result = await api.getJson('/search?query=adele');

      expect(_bodyOf(result), _validBody);
      expect(calls, 2);
      expect(stamps, hasLength(2));
      final backoff = stamps[1] - stamps[0];
      expect(
        backoff,
        greaterThanOrEqualTo(const Duration(seconds: 1)),
        reason: 'backoff 1 s x (n+1) avant la base suivante',
      );
      expect(
        backoff,
        lessThan(const Duration(seconds: 2)),
        reason: 'une seule attente de 1 s, pas de double backoff',
      );
    });

    test('429 with a large Retry-After header still waits exactly the bounded backoff', () async {
      // C2 : le backoff est toujours `1 s x (n+1)`, quel que soit le
      // `Retry-After` annoncé par le serveur (jamais de stall borné).
      final watch = Stopwatch()..start();
      final stamps = <Duration>[];
      var calls = 0;
      final api = ListenFreeApiClient(
        client: MockClient((request) async {
          calls++;
          stamps.add(watch.elapsed);
          if (calls == 1) {
            return http.Response(
              'slow down',
              429,
              headers: {'retry-after': '3600'},
            );
          }
          return http.Response(_validBody, 200);
        }),
      );

      final result = await api.getJson('/search?query=adele');

      expect(_bodyOf(result), _validBody);
      expect(calls, 2, reason: 'une seule attente, puis la base suivante');
      final backoff = stamps[1] - stamps[0];
      expect(
        backoff,
        greaterThanOrEqualTo(const Duration(seconds: 1)),
        reason: 'backoff 1 s x (n+1), pas de délai nul',
      );
      expect(
        backoff,
        lessThan(const Duration(seconds: 2)),
        reason: 'Retry-After: 3600 ignoré : le repli reste borné à 1 s',
      );
    });

    test(
      'failure reports the bounded backoff, not the server Retry-After',
      () async {
        var calls = 0;
        final api = ListenFreeApiClient(
          client: MockClient((request) async {
            calls++;
            if (calls == 1) {
              return http.Response(
                'slow down',
                429,
                headers: {'retry-after': '3600'},
              );
            }
            return http.Response('server error', 500);
          }),
        );

        final result = await api.getJson('/search?query=adele');

        expect(_codeOf(result), 'rate_limited');
        final failure = result.when(
          ok: (_) => fail('Ok inattendu'),
          err: (f) => f,
        );
        expect(
          (failure as RateLimitedFailure).retryAfter,
          const Duration(seconds: 1),
          reason:
              'l\'échec porte le backoff borné, jamais le Retry-After serveur',
        );
        expect(calls, 4);
      },
    );

    test('timeout maps to timeout failure', () async {
      var calls = 0;
      final api = ListenFreeApiClient(
        client: MockClient((request) {
          calls++;
          return Completer<http.Response>().future;
        }),
        timeout: const Duration(milliseconds: 50),
      );

      final result = await api.getJson('/songs');

      expect(_codeOf(result), 'timeout');
      expect(calls, 4, reason: 'chaque base est tentée une seule fois');
    });

    test('socket error maps to no_connection', () async {
      var calls = 0;
      final api = ListenFreeApiClient(
        client: MockClient((request) async {
          calls++;
          throw const SocketException('network down');
        }),
      );

      final result = await api.getJson('/songs');

      expect(_codeOf(result), 'no_connection');
      expect(
        calls,
        1,
        reason: 'coupure globale : on sort sans appeler les autres bases',
      );
    });

    test('client exception maps to no_connection', () async {
      final api = ListenFreeApiClient(
        client: MockClient(
          (request) async => throw http.ClientException('connection closed'),
        ),
      );

      final result = await api.getJson('/songs');

      expect(_codeOf(result), 'no_connection');
    });

    test('client source only issues GET requests', () {
      final source = File('lib/data/remote/listenfree_api_client.dart')
          .readAsStringSync();
      expect(
        RegExp(r'\.(post|put|patch|delete)\s*\(').hasMatch(source),
        isFalse,
        reason: 'C1 : aucun verbe d\'écriture dans data/remote',
      );
      expect(source, contains('client.get('));
    });
  });
}
