import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';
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

const _version = RecordVersion(deviceId: 'dev-a', counter: 0, timestamp: 5);

SyncDomainPayload _ops(List<SyncOperation> operations) =>
    SyncDomainPayload(operations: operations, deviceId: 'dev-a', timestamp: 5);

FullSyncPayload _payload({
  List<SyncOperation> library = const [],
  List<SyncOperation> playlists = const [],
  List<SyncOperation> favorites = const [],
}) => FullSyncPayload(
  library: _ops(library),
  playlists: _ops(playlists),
  favorites: _ops(favorites),
  deviceId: 'dev-a',
  timestamp: 5,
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

  test('snapshot renvoie favoris et playlists du pair', () async {
    final result = await client.snapshot();
    final snapshot = (result as Ok<SyncSnapshot, Failure>).value;

    expect(snapshot.deviceId, 'dev-b');
    expect(snapshot.likedSongs.map((s) => s.id), ['s4']);
    expect(snapshot.playlists.map((p) => p.name), ['Chill']);
    expect(snapshot.playlists.single.songs.map((s) => s.id), ['s3']);
  });

  test(
    'full-sync pousse favoris et playlists, puis elles existent chez le pair',
    () async {
      final payload = _payload(
        playlists: [
          CreateOperation(
            entityType: 'playlist',
            entityId: 'Mix',
            timestamp: 5,
            version: _version,
            payload: {
              'name': 'Mix',
              'songs': [songToJson(song('s2'))],
            },
          ),
        ],
        favorites: [
          CreateOperation(
            entityType: 'favorite',
            entityId: 's1',
            timestamp: 5,
            version: _version,
            payload: songToJson(song('s1')),
          ),
        ],
      );

      final result = await client.fullSync(payload);
      final response = (result as Ok<FullSyncResponse, Failure>).value;
      expect(response.acceptedCount, 2);
      expect(response.errors, isEmpty);

      expect(await harnessB.likedIds(), contains('s1'));
      expect((await harnessB.playlistsByName())['Mix'], ['s2']);
    },
  );

  test(
    'un payload de plus de 256 Ko est rejeté, rien n est appliqué',
    () async {
      final hugeTitle = 'x' * (kMaxPayloadBytes + 1024);
      final result = await client.fullSync(
        _payload(
          playlists: [
            CreateOperation(
              entityType: 'playlist',
              entityId: 'Énorme',
              timestamp: 5,
              version: _version,
              payload: {
                'name': 'Énorme',
                'songs': [
                  {...songToJson(song('huge')), 'title': hugeTitle},
                ],
              },
            ),
          ],
        ),
      );

      expect(result, isA<Err<FullSyncResponse, Failure>>());
      expect(
        await harnessB.playlistsByName(),
        isNot(contains('Énorme')),
        reason: 'le serveur ne doit rien appliquer au-delà de la borne',
      );
    },
  );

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
      expect(result, isA<Err<SyncSnapshot, Failure>>());
      expect(
        (result as Err<SyncSnapshot, Failure>).failure.code,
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
        deviceId: '11111111-1111-4111-8111-111111111111',
      );

      try {
        expect(await stranger.snapshot(), isA<Err<SyncSnapshot, Failure>>());

        final paired = await stranger.requestPairing(
          deviceId: '11111111-1111-4111-8111-111111111111',
          deviceName: 'PC',
        );
        if (paired is Err<bool, Failure>) {
          fail('pairing failed: ${paired.failure.code}');
        }
        expect((paired as Ok<bool, Failure>).value, isTrue);
        expect(trusted, contains('11111111-1111-4111-8111-111111111111'));

        final snapshot = await stranger.snapshot();
        expect(snapshot, isA<Ok<SyncSnapshot, Failure>>());
        expect(
          (snapshot as Ok<SyncSnapshot, Failure>).value.likedSongs.single.id,
          's4',
        );
      } finally {
        stranger.close();
        await restricted.stop();
      }
    },
  );
}
