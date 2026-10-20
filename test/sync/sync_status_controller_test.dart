import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_feature.dart';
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

  SyncServer buildServer(String deviceId) => SyncServer(
    engine: remote.engine,
    deviceInfo: DeviceInfo(
      deviceId: deviceId,
      deviceName: 'Pair de test',
      platform: 'windows',
      appVersion: '1.0.0',
      protocolVersion: kSyncProtocolVersion,
    ),
    port: kDefaultSyncPort,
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
    server = buildServer('22222222-2222-4222-8222-222222222222');
    final started = await server!.start();
    if (started is Err<int, Failure>) {
      markTestSkipped(
        'port 8899 occupé (${started.failure.code}) : appairage non testé',
      );
      return;
    }

    final controller = container.read(syncStatusProvider.notifier);
    expect(await controller.pair('127.0.0.1'), isNull);
    expect(config.pairedDeviceIp, '127.0.0.1');
    expect(config.pairedDeviceId, '22222222-2222-4222-8222-222222222222');
    expect(
      config.trustedDevices,
      contains('22222222-2222-4222-8222-222222222222'),
    );

    // Le même pair relancé avec l'identité de cet appareil : refus explicite.
    await server!.stop();
    await config.unpair();
    server = buildServer(config.deviceId);
    final restarted = await server!.start();
    expect(restarted, isA<Ok<int, Failure>>());

    expect(await controller.pair('127.0.0.1'), 'sync_same_device');
    expect(config.hasPairedDevice, isFalse);
  });
}
