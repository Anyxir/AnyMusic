import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_feature.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:anymusic/sync/transport/sync_server.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_test_support.dart';

void main() {
  late ProviderContainer container;
  late SyncConfig config;
  late DeviceHarness remote;
  SyncServer? server;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    config = await SyncConfig.load();
    remote = DeviceHarness.create();
    container = ProviderContainer(
      overrides: [
        syncConfigProvider.overrideWith((ref) async => config),
        // Aucun socket local dans ce test : le serveur n'est pas le sujet.
        syncServerProvider.overrideWith((ref) async => null),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await server?.stop();
    await remote.close();
  });

  SyncServer buildServer(String deviceId, {int port = kDefaultSyncPort}) =>
      SyncServer(
        engine: remote.engine,
        deviceInfo: DeviceInfo(
          deviceId: deviceId,
          deviceName: 'Pair de test',
          platform: 'windows',
          appVersion: '1.0.0',
          protocolVersion: kSyncProtocolVersion,
        ),
        port: port,
        address: InternetAddress.loopbackIPv4,
      );

  test('une adresse invalide est refusée sans réseau', () async {
    final controller = container.read(syncStatusProvider.notifier);

    expect(
      await controller.pair('http://192.168.1.42'),
      'sync_invalid_address',
    );
    expect(config.hasPairedDevice, isFalse);
  });

  test('un appareil réel est appairé puis reconnu comme le même', () async {
    // Port éphémère (`0` = port libre attribué par le système, réel lu
    // via `boundPort` après `start()`) : jamais un skip « port 28899
    // occupé » — un échec réel de socket reste un échec, pas un saut.
    server = buildServer('22222222-2222-4222-8222-222222222222', port: 0);
    final started = await server!.start();
    expect(started, isA<Ok<int, Failure>>());
    final boundPort = server!.boundPort;
    expect(boundPort, isNot(kDefaultSyncPort));

    final controller = container.read(syncStatusProvider.notifier);
    expect(await controller.pair('127.0.0.1', port: boundPort), isNull);
    expect(config.pairedDeviceIp, '127.0.0.1');
    expect(config.pairedDeviceId, '22222222-2222-4222-8222-222222222222');
    expect(
      config.trustedDevices,
      contains('22222222-2222-4222-8222-222222222222'),
    );

    // Le même pair relancé avec l'identité de cet appareil : refus explicite.
    await server!.stop();
    await config.unpair();
    server = buildServer(config.deviceId, port: 0);
    final restarted = await server!.start();
    expect(restarted, isA<Ok<int, Failure>>());

    expect(
      await controller.pair('127.0.0.1', port: server!.boundPort),
      'sync_same_device',
    );
    expect(config.hasPairedDevice, isFalse);
  });

  test('un pair v1 est refusé au handshake, sans appairage', () async {
    // Pair ancien : même route de handshake, mais aucune notion de version
    // dans sa réponse (spec §4 — refus au point de négociation).
    final v1 = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    v1.listen((request) async {
      await request.drain<void>();
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'deviceId': '33333333-3333-4333-8333-333333333333',
          'deviceName': 'Vieux PC',
          'platform': 'windows',
          'appVersion': '0.9.0',
        }),
      );
      await request.response.close();
    });
    addTearDown(() => v1.close(force: true));

    final controller = container.read(syncStatusProvider.notifier);

    expect(
      await controller.pair('127.0.0.1', port: v1.port),
      'sync_protocol_version',
    );
    expect(
      container.read(syncStatusProvider).errorCode,
      'sync_protocol_version',
    );
    expect(
      config.hasPairedDevice,
      isFalse,
      reason: 'un pair v1 ne doit jamais être enregistré',
    );
  });
}
