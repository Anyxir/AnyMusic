import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/lifecycle/sync_scheduler.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:anymusic/sync/transport/sync_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_test_support.dart';

const _deviceInfoB = DeviceInfo(
  deviceId: 'dev-b',
  deviceName: 'Téléphone',
  platform: 'android',
  appVersion: '1.0.0',
  protocolVersion: kSyncProtocolVersion,
);

void main() {
  late DeviceHarness deviceA;
  late DeviceHarness deviceB;
  late SyncServer serverB;
  late SyncClient clientA;
  late SyncConfig configA;
  late SyncScheduler schedulerA;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    deviceA = DeviceHarness.create();
    deviceB = DeviceHarness.create();

    await deviceA.addPlaylist('Road trip', [song('s1')]);
    await deviceA.like(song('s1'));

    await deviceB.addPlaylist('Road trip', [song('s2')]);
    await deviceB.addPlaylist('Chill', [song('s3')]);
    await deviceB.like(song('s4'));

    serverB = SyncServer(
      engine: deviceB.engine,
      deviceInfo: _deviceInfoB,
      port: 0,
      address: InternetAddress.loopbackIPv4,
    );
    final started = await serverB.start();
    final port = (started as Ok<int, Failure>).value;

    clientA = SyncClient(baseUrl: 'http://127.0.0.1:$port', deviceId: 'dev-a');
    configA = await SyncConfig.load();
    await configA.setEnabled(true);
    await configA.pairWithDevice('127.0.0.1', 'dev-b');

    schedulerA = SyncScheduler(
      engine: deviceA.engine,
      client: clientA,
      config: configA,
    );
  });

  tearDown(() async {
    await schedulerA.dispose();
    clientA.close();
    await serverB.stop();
    await deviceA.close();
    await deviceB.close();
  });

  test('un passage pousse les ajouts puis fusionne l état du pair', () async {
    final result = await schedulerA.syncNow();
    if (result is Err<SyncSummary, Failure>) {
      fail('sync failed: ${result.failure.code}');
    }
    final summary = (result as Ok<SyncSummary, Failure>).value;

    expect(summary.pushedOperations, 2, reason: '1 favori + 1 playlist');
    expect(summary.acceptedOperations, 2);
    expect(summary.errors, isEmpty);
    expect(summary.applied.likedSongsAdded, 1);
    expect(summary.applied.playlistsCreated, 1);
    expect(
      summary.applied.songsAdded,
      2,
      reason: 's2 dans Road trip + s3 dans Chill',
    );

    expect(await deviceA.likedIds(), ['s1', 's4']);
    expect(await deviceA.playlistsByName(), {
      'Road trip': ['s1', 's2'],
      'Chill': ['s3'],
    });

    expect(await deviceB.likedIds(), containsAll(['s1', 's4']));
    expect((await deviceB.playlistsByName())['Road trip'], ['s2', 's1']);
  });

  test('le second passage est idempotent et ne renvoie rien', () async {
    await schedulerA.syncNow();
    final second =
        (await schedulerA.syncNow() as Ok<SyncSummary, Failure>).value;

    expect(second.pushedOperations, 0);
    expect(second.applied.isEmpty, isTrue);
    expect(await deviceA.likedIds(), ['s1', 's4']);
    expect((await deviceA.playlistsByName())['Chill'], ['s3']);
  });

  test('les suppressions locales se propagent au pair', () async {
    await schedulerA.syncNow();

    // Le pair a maintenant s1 en favori, s1 et s2 dans Road trip, et Chill.
    final liked = await deviceA.playlists.getOrCreateLikedSongs();
    await deviceA.playlists.removeSong((liked as Ok).value.id, 's4');
    final chill = (await deviceA.playlists.watchAll().first).firstWhere(
      (playlist) => playlist.name == 'Chill',
    );
    await deviceA.playlists.remove(chill.id);

    final third =
        (await schedulerA.syncNow() as Ok<SyncSummary, Failure>).value;
    expect(third.pushedOperations, 2);

    expect(await deviceB.likedIds(), isNot(contains('s4')));
    expect(await deviceB.playlistsByName(), isNot(contains('Chill')));
  });

  test('une suppression de téléchargement se propage, un ajout non', () async {
    // Premier passage : la base de référence ignore encore la bibliothèque.
    await schedulerA.syncNow();

    deviceA.downloads.removed.clear();
    await deviceA.downloads.download(song('d9'));
    await schedulerA.syncNow();
    expect(configA.baseline!.librarySongIds, {'d9'});
    expect(deviceB.downloads.removed, isEmpty);

    await deviceA.downloads.remove('d9');
    await schedulerA.syncNow();

    expect(deviceB.downloads.removed, ['d9']);
    expect(configA.baseline!.librarySongIds, isEmpty);
  });

  test('un appareil non appairé est refusé localement, sans réseau', () async {
    await configA.unpair();
    final result = await schedulerA.syncNow();

    expect(result, isA<Err<SyncSummary, Failure>>());
    expect(
      (result as Err<SyncSummary, Failure>).failure.code,
      'sync_not_paired',
    );
  });

  test('une synchronisation désactivée est refusée explicitement', () async {
    await configA.setEnabled(false);
    final result = await schedulerA.syncNow();

    expect(result, isA<Err<SyncSummary, Failure>>());
    expect((result as Err<SyncSummary, Failure>).failure.code, 'sync_disabled');
  });

  test(
    'un pair injoignable remonte un échec typé, sans base corrompue',
    () async {
      await serverB.stop();
      final result = await schedulerA.syncNow();

      expect(result, isA<Err<SyncSummary, Failure>>());
      final failure = (result as Err<SyncSummary, Failure>).failure;
      expect(failure.code, startsWith('sync_transport_'));
      expect(configA.baseline, isNull, reason: 'rien n’a été synchronisé');
    },
  );
}
