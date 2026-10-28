import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:anymusic/sync/transport/sync_server.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_test_support.dart';

const _deviceB = DeviceInfo(
  deviceId: 'dev-b',
  deviceName: 'Téléphone',
  platform: 'android',
  appVersion: '1.0.0',
  protocolVersion: kSyncProtocolVersion,
);

const _pairUuid = '11111111-1111-4111-8111-111111111111';

SyncStateMessage _message({
  List<SyncPlaylistState> states = const [],
  List<SyncTombstone> tombstones = const [],
}) => SyncStateMessage(
  protocolVersion: kSyncProtocolVersion,
  deviceId: 'dev-a',
  timestamp: 5,
  states: states,
  tombstones: tombstones,
);

void main() {
  late DeviceHarness harnessB;
  late SyncServer server;
  late SyncClient client;
  late int port;

  setUp(() async {
    harnessB = DeviceHarness.create(['d1']);
    await harnessB.addPlaylist('Chill', [song('s3')]);
    await harnessB.like(song('s4'));

    server = SyncServer(
      engine: harnessB.engine,
      deviceInfo: _deviceB,
      port: 0,
      address: InternetAddress.loopbackIPv4,
    );
    final started = await server.start();
    port = (started as Ok<int, Failure>).value;

    client = SyncClient(baseUrl: 'http://127.0.0.1:$port', deviceId: 'dev-a');
  });

  tearDown(() async {
    client.close();
    await server.stop();
    await harnessB.close();
  });

  /// Requête HTTP brute (aucun client de l'app) : permet de simuler un pair
  /// v1 ou d'omettre les en-têtes de négociation.
  Future<({int status, Map<String, Object?> body})> raw(
    String method,
    String path, {
    Map<String, Object?>? body,
    bool sendVersionHeader = true,
    String? baseUrl,
  }) async {
    final http = HttpClient();
    try {
      final request = await http.openUrl(
        method,
        Uri.parse('${baseUrl ?? 'http://127.0.0.1:$port'}$path'),
      );
      if (sendVersionHeader) {
        request.headers.set('x-protocol-version', '$kSyncProtocolVersion');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close();
      final text = await utf8.decodeStream(response);
      final decoded = text.isEmpty
          ? <String, Object?>{}
          : (jsonDecode(text) as Map).cast<String, Object?>();
      return (status: response.statusCode, body: decoded);
    } finally {
      http.close(force: true);
    }
  }

  test('health répond sans authentification', () async {
    final result = await client.health();
    final value = (result as Ok<Map<String, Object?>, Failure>).value;
    expect(value['status'], 'ok');
  });

  test('device-info expose l identité du pair (handshake)', () async {
    final result = await client.getDeviceInfo();
    final info = (result as Ok<DeviceInfo, Failure>).value;
    expect(info.deviceId, 'dev-b');
    expect(info.deviceName, 'Téléphone');
    expect(info.platform, 'android');
    expect(info.protocolVersion, kSyncProtocolVersion);
  });

  test('snapshot_renvoie_la_forme_v2', () async {
    final result = await client.snapshot();
    final snapshot = (result as Ok<SyncStateSnapshot, Failure>).value;

    expect(snapshot.protocolVersion, kSyncProtocolVersion);
    expect(snapshot.deviceId, 'dev-b');
    expect(
      snapshot.states.map((s) => s.name),
      containsAll(['Chill', kLikedSongsName]),
    );
    final chill = snapshot.states.firstWhere((s) => s.name == 'Chill');
    expect(chill.songs.single.id, 's3');
    // Stamps `''` du pair substitués à sa véritable identité (plan §3.1).
    expect(chill.updatedBy, 'dev-b');
    final liked = snapshot.states.firstWhere((s) => s.name == kLikedSongsName);
    expect(liked.songs.single.id, 's4');
    expect(snapshot.tombstones, isEmpty);
  });

  test('routes_domaine_supprimees_404', () async {
    for (final domain in ['library', 'playlists', 'favorites']) {
      final response = await raw(
        'POST',
        '$kSyncApiPrefix/$domain',
        body: const {'operations': <Object>[], 'deviceId': 'dev-a'},
      );
      expect(response.status, HttpStatus.notFound, reason: domain);
      expect(response.body['code'], 'route_not_found');
      // Même la 404 est une réponse v2 : elle porte sa version.
      expect(response.body['protocolVersion'], kSyncProtocolVersion);
    }
  });

  test('full_sync_sans_version_refuse_400_protocol_version', () async {
    // Corps v1 (ancienne forme « trois domaines ») : aucune notion de version.
    final response = await raw(
      'POST',
      SyncRoutes.fullSync,
      body: const {
        'library': {
          'operations': <Object>[],
          'deviceId': 'dev-a',
          'timestamp': 5,
        },
        'playlists': {
          'operations': <Object>[],
          'deviceId': 'dev-a',
          'timestamp': 5,
        },
        'favorites': {
          'operations': <Object>[],
          'deviceId': 'dev-a',
          'timestamp': 5,
        },
        'deviceId': 'dev-a',
        'timestamp': 5,
      },
    );

    expect(response.status, HttpStatus.badRequest);
    expect(response.body['code'], kSyncProtocolVersionError);
    expect(response.body['protocolVersion'], kSyncProtocolVersion);
    expect(await harnessB.playlistsByName(), isNot(contains('Mix')));
  });

  test('snapshot_sans_header_refuse_400_protocol_version', () async {
    final response = await raw(
      'GET',
      SyncRoutes.snapshot,
      sendVersionHeader: false,
    );

    expect(response.status, HttpStatus.badRequest);
    expect(response.body['code'], kSyncProtocolVersionError);
    expect(response.body['protocolVersion'], kSyncProtocolVersion);
  });

  test('pair_sans_version_refuse_400_protocol_version', () async {
    final response = await raw(
      'POST',
      SyncRoutes.pair,
      body: {'deviceId': _pairUuid, 'deviceName': 'X'},
    );

    expect(response.status, HttpStatus.badRequest);
    expect(response.body['code'], kSyncProtocolVersionError);
    expect(response.body['protocolVersion'], kSyncProtocolVersion);
  });

  test('pair_repond_avec_sa_version_negociee', () async {
    final response = await raw(
      'POST',
      SyncRoutes.pair,
      body: {
        'deviceId': _pairUuid,
        'deviceName': 'X',
        'protocolVersion': kSyncProtocolVersion,
      },
    );

    expect(response.status, HttpStatus.ok);
    expect(response.body['paired'], isFalse);
    expect(response.body['reason'], 'pairing_not_supported');
    expect(response.body['protocolVersion'], kSyncProtocolVersion);
  });

  test('client_mappe_400_sans_version_en_protocol_version', () async {
    // Simule un pair v1 : 400 sans aucune notion de version dans le corps.
    final v1 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    v1.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = HttpStatus.badRequest;
      request.response.headers.contentType = ContentType.json;
      if (request.method == 'GET') {
        request.response.write(jsonEncode({'error': 'invalid_payload: ops'}));
      } else {
        // Pair v2 qui refuse pour une autre raison : 400 porteur de sa version
        // → ce n'est PAS une incompatibilité de protocole.
        request.response.write(
          jsonEncode({
            'error': 'invalid_payload: x',
            'code': 'invalid_payload',
            'protocolVersion': kSyncProtocolVersion,
          }),
        );
      }
      await request.response.close();
    });
    final legacy = SyncClient(
      baseUrl: 'http://127.0.0.1:${v1.port}',
      deviceId: 'dev-a',
    );

    try {
      final snapshot = await legacy.snapshot();
      expect(snapshot, isA<Err<SyncStateSnapshot, Failure>>());
      expect(
        (snapshot as Err<SyncStateSnapshot, Failure>).failure.code,
        'sync_transport_protocol_version',
      );

      final pushed = await legacy.pushState(_message());
      expect(pushed, isA<Err<SyncStateResponse, Failure>>());
      expect(
        (pushed as Err<SyncStateResponse, Failure>).failure.code,
        'sync_transport_http_400',
      );
    } finally {
      legacy.close();
      await v1.close(force: true);
    }
  });

  test('client_push_state_renvoie_la_reponse_v2', () async {
    final result = await client.pushState(
      _message(
        states: [
          remoteState('Mix', ['s2'], updatedAt: 5, updatedBy: 'dev-a'),
        ],
      ),
    );

    final response = (result as Ok<SyncStateResponse, Failure>).value;
    expect(response.protocolVersion, kSyncProtocolVersion);
    expect(response.deviceId, 'dev-b');
    expect(response.failures, isEmpty);

    // Le pull suivant voit l'état poussé (boucle complète).
    final pulled =
        (await client.snapshot() as Ok<SyncStateSnapshot, Failure>).value;
    final mix = pulled.states.firstWhere((s) => s.name == 'Mix');
    expect(mix.songs.single.id, 's2');
    expect(await harnessB.playlistsByName(), contains('Mix'));
  });

  test('push_state_remonte_les_failures_types', () async {
    final result = await client.pushState(
      _message(
        states: [
          const SyncPlaylistState(name: '   ', songs: []),
          remoteState('Valide', ['a'], updatedAt: 5, updatedBy: 'dev-a'),
        ],
      ),
    );

    final response = (result as Ok<SyncStateResponse, Failure>).value;
    expect(response.failures, hasLength(1));
    expect(response.failures.single.code, 'invalid_name');
    // Cycle comptable : l'état valide s'applique malgré l'échec typé.
    expect(await harnessB.playlistsByName(), contains('Valide'));
  });

  test('un appareil non approuvé reçoit 403 (TOFU)', () async {
    await server.stop();
    final restricted = SyncServer(
      engine: harnessB.engine,
      deviceInfo: _deviceB,
      port: 0,
      address: InternetAddress.loopbackIPv4,
      allowedDevices: const {'dev-other'},
    );
    final started = await restricted.start();
    final restrictedPort = (started as Ok<int, Failure>).value;
    final stranger = SyncClient(
      baseUrl: 'http://127.0.0.1:$restrictedPort',
      deviceId: 'dev-a',
    );

    try {
      final result = await stranger.snapshot();
      expect(result, isA<Err<SyncStateSnapshot, Failure>>());
      expect(
        (result as Err<SyncStateSnapshot, Failure>).failure.code,
        'sync_transport_device_not_trusted',
      );
    } finally {
      stranger.close();
      await restricted.stop();
    }
  });

  test(
    'pair ajoute l appelant à la liste de confiance, sans redémarrage',
    () async {
      await server.stop();
      final trusted = <String>{'dev-other'};
      final restricted = SyncServer(
        engine: harnessB.engine,
        deviceInfo: _deviceB,
        port: 0,
        address: InternetAddress.loopbackIPv4,
        allowedDevices: trusted,
        onPairRequest: (deviceId) async {
          trusted.add(deviceId);
          return true;
        },
      );
      final started = await restricted.start();
      final restrictedPort = (started as Ok<int, Failure>).value;
      final stranger = SyncClient(
        baseUrl: 'http://127.0.0.1:$restrictedPort',
        deviceId: _pairUuid,
      );

      try {
        expect(
          await stranger.snapshot(),
          isA<Err<SyncStateSnapshot, Failure>>(),
        );

        final paired = await stranger.requestPairing(
          deviceId: _pairUuid,
          deviceName: 'PC',
        );
        if (paired is Err<bool, Failure>) {
          fail('pairing failed: ${paired.failure.code}');
        }
        expect((paired as Ok<bool, Failure>).value, isTrue);
        expect(trusted, contains(_pairUuid));

        final snapshot = await stranger.snapshot();
        expect(snapshot, isA<Ok<SyncStateSnapshot, Failure>>());
        final liked = (snapshot as Ok<SyncStateSnapshot, Failure>).value.states
            .firstWhere((s) => s.name == kLikedSongsName);
        expect(liked.songs.single.id, 's4');
      } finally {
        stranger.close();
        await restricted.stop();
      }
    },
  );

  test(
    'un payload de plus de 256 Ko est rejeté, rien n est appliqué',
    () async {
      final hugeTitle = 'x' * (kMaxPayloadBytes + 1024);
      final result = await client.pushState(
        _message(
          states: [
            SyncPlaylistState(
              name: 'Énorme',
              songs: [
                Song(id: 'huge', title: hugeTitle, artists: const ['Artiste']),
              ],
              updatedAt: 5,
              updatedBy: 'dev-a',
            ),
          ],
        ),
      );

      expect(result, isA<Err<SyncStateResponse, Failure>>());
      expect(
        await harnessB.playlistsByName(),
        isNot(contains('Énorme')),
        reason: 'le serveur ne doit rien appliquer au-delà de la borne',
      );
    },
  );
}
