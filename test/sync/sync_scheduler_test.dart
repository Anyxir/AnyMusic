import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/lifecycle/sync_scheduler.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_test_support.dart';

/// Stamp distant « loin dans le futur » : garantit que l'état du pair gagne
/// l'arbitrage LWW quel que soit l'horloge de la machine de test.
const int _futureMs = 4102444800000; // 2100-01-01.

/// Pair factice (synchro v2) : enregistre les messages d'état poussés et
/// répond à la volée. Contrôle total des réponses push/pull — c'est ce qui
/// permet de prouver la reconstruction de la baseline (spec §9.4).
class _RecordingPeer {
  _RecordingPeer._(this._server) {
    _server.listen((request) => unawaited(_handle(request)));
  }

  static Future<_RecordingPeer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _RecordingPeer._(server);
  }

  final HttpServer _server;
  bool _stopped = false;

  /// Messages d'état reçus (corps JSON décodés), dans l'ordre.
  final List<Map<String, Object?>> pushed = [];

  /// Complété dès qu'un push est enregistré (fenêtre d'édition locale).
  final Completer<void> pushReceived = Completer<void>();

  /// Si posé, la réponse de push attend ce compléteur (push in-flight).
  Completer<void>? pushGate;

  /// Échecs d'application renvoyés dans la réponse de push.
  List<SyncError> pushFailures = const [];

  /// Instantané renvoyé au pull (forme v2).
  Map<String, Object?> snapshotBody = remoteSnapshot(
    const [],
    deviceId: 'dev-b',
  ).toJson();

  int get port => _server.port;

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    await _server.close(force: true);
  }

  Future<void> _handle(HttpRequest request) async {
    final bytes = <int>[];
    await for (final chunk in request) {
      bytes.addAll(chunk);
    }

    if (request.method == 'POST' && request.uri.path == SyncRoutes.fullSync) {
      final body = bytes.isEmpty
          ? <String, Object?>{}
          : (jsonDecode(utf8.decode(bytes)) as Map).cast<String, Object?>();
      pushed.add(body);
      if (!pushReceived.isCompleted) pushReceived.complete();
      final gate = pushGate;
      if (gate != null) await gate.future;
      _respond(
        request,
        HttpStatus.ok,
        SyncStateResponse(
          protocolVersion: kSyncProtocolVersion,
          deviceId: 'dev-b',
          timestamp: 1,
          failures: pushFailures,
        ).toJson(),
      );
      return;
    }
    if (request.method == 'GET' && request.uri.path == SyncRoutes.snapshot) {
      _respond(request, HttpStatus.ok, snapshotBody);
      return;
    }
    _respond(request, HttpStatus.notFound, {'error': 'route_not_found'});
  }

  void _respond(HttpRequest request, int status, Map<String, Object?> body) {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(body));
    unawaited(request.response.close());
  }
}

void main() {
  late DeviceHarness deviceA;
  late _RecordingPeer peer;
  late SyncClient clientA;
  late SyncConfig configA;
  late SyncScheduler schedulerA;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});

    deviceA = DeviceHarness.create();
    await deviceA.addPlaylist('Road trip', [song('s1')]);
    await deviceA.like(song('s1'));

    peer = await _RecordingPeer.start();
    clientA = SyncClient(
      baseUrl: 'http://127.0.0.1:${peer.port}',
      deviceId: 'dev-a',
    );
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
    await peer.stop();
    await deviceA.close();
  });

  /// Un passage réussi ; échoue le test sur erreur typée.
  Future<SyncSummary> sync() async {
    final result = await schedulerA.syncNow();
    if (result is Err<SyncSummary, Failure>) {
      fail('sync failed: ${result.failure.code}');
    }
    return (result as Ok<SyncSummary, Failure>).value;
  }

  Map<String, Object?> pushedState(String name) {
    final states = (peer.pushed.last['states'] as List)
        .cast<Map<String, Object?>>();
    return states.firstWhere((state) => state['name'] == name);
  }

  test(
    'le_cycle_pousse_l_etat_complet_incluant_liked_songs_et_tombstones',
    () async {
      // Une playlist supprimée localement devient une tombstone sur le fil.
      await deviceA.addPlaylist('Chill', [song('s3')]);
      final chill = (await deviceA.playlists.watchAll().first).firstWhere(
        (playlist) => playlist.name == 'Chill',
      );
      await deviceA.playlists.remove(chill.id);

      final summary = await sync();

      expect(summary.errors, isEmpty);
      expect(summary.isClean, isTrue);
      expect(summary.statesPushed, 2); // Road trip + Liked Songs.
      expect(
        summary.applied.isEmpty,
        isTrue,
      ); // Pair sans état : rien à appliquer.

      expect(peer.pushed, hasLength(1));
      final message = peer.pushed.single;
      expect(message['protocolVersion'], kSyncProtocolVersion);
      expect(message['deviceId'], configA.deviceId);

      final states = (message['states'] as List).cast<Map<String, Object?>>();
      expect(
        states.map((state) => state['name']),
        containsAll(['Road trip', kLikedSongsName]),
      );
      // Stamps résolus : une ligne `''` porte l'identité de cet appareil.
      expect(pushedState('Road trip')['updatedBy'], configA.deviceId);
      expect(pushedState('Road trip')['updatedAt'], isA<int>());
      expect(
        ((pushedState(kLikedSongsName)['songs'] as List).single as Map)['id'],
        's1',
      );
      expect(pushedState(kLikedSongsName)['updatedBy'], configA.deviceId);

      final tombstones = (message['tombstones'] as List)
          .cast<Map<String, Object?>>();
      expect(tombstones.single['name'], 'Chill');
      expect(tombstones.single['deletedBy'], configA.deviceId);

      expect(configA.lastSyncAt, isNotNull);
    },
  );

  test('pull_applique_puis_baseline_reconstruite', () async {
    peer.snapshotBody = remoteSnapshot([
      remoteState(
        'Road trip',
        ['s1', 's2'],
        updatedAt: _futureMs,
        updatedBy: 'dev-b',
      ),
      remoteState('Mix', ['s3'], updatedAt: _futureMs, updatedBy: 'dev-b'),
    ], deviceId: 'dev-b').toJson();

    final summary = await sync();

    expect(summary.errors, isEmpty);
    expect(summary.applied.statesWritten, 2);
    expect(await deviceA.playlistsByName(), {
      'Road trip': ['s1', 's2'],
      'Mix': ['s3'],
    });

    // Clé fusionnée pour l'état lointain gagnant, clés du poussé ailleurs.
    final baseline = configA.baseline!.playlistSongIds;
    expect(baseline['Road trip'], {'s1', 's2'});
    expect(baseline['Mix'], {'s3'});
    expect(baseline[kLikedSongsName], {'s1'});
  });

  test('baseline_inchangee_si_push_echoue', () async {
    peer.snapshotBody = remoteSnapshot([
      remoteState('Mix', ['s3'], updatedAt: _futureMs, updatedBy: 'dev-b'),
    ], deviceId: 'dev-b').toJson();
    await peer.stop();

    final result = await schedulerA.syncNow();

    expect(result, isA<Err<SyncSummary, Failure>>());
    expect(configA.baseline, isNull, reason: 'aucun cycle aboutissable');
    expect(await deviceA.playlistsByName(), isNot(contains('Mix')));
  });

  test('baseline_inchangee_si_pull_echoue', () async {
    // Le pair accepte le push puis devient muet sur le pull.
    peer.snapshotBody = const {'error': 'boom'};

    final result = await schedulerA.syncNow();

    expect(result, isA<Err<SyncSummary, Failure>>());
    expect(configA.baseline, isNull);
  });

  test('baseline_inchangee_si_le_pair_renvoie_des_failures', () async {
    peer.pushFailures = const [
      SyncError(
        entityType: 'playlist',
        entityId: '   ',
        code: 'invalid_name',
        message: 'invalid_name',
      ),
    ];

    final summary = await sync();

    expect(summary.errors, hasLength(1));
    expect(summary.isClean, isFalse);
    expect(configA.baseline, isNull);
    expect(configA.lastSyncAt, isNotNull);
  });

  test('edition_locale_pendant_le_push_absente_de_la_baseline', () async {
    final gate = Completer<void>();
    peer.pushGate = gate;

    final pending = schedulerA.syncNow();
    await peer.pushReceived.future;
    // Édition locale pendant le push in-flight : elle n'est PAS dans le
    // message envoyé — la baseline doit refléter le poussé, pas la base
    // relue (Review Focus 5).
    final roadTrip = (await deviceA.playlists.watchAll().first).firstWhere(
      (playlist) => playlist.name == 'Road trip',
    );
    await deviceA.playlists.addSong(roadTrip.id, song('s9'));
    gate.complete();

    final first = (await pending as Ok<SyncSummary, Failure>).value;
    expect(first.errors, isEmpty);
    expect(configA.baseline!.playlistSongIds['Road trip'], {'s1'});

    // Le cycle suivant re-pousse le titre tardif.
    final second = await sync();
    expect(second.statesPushed, 2);
    expect(
      (pushedState('Road trip')['songs'] as List).map(
        (raw) => (raw as Map)['id'],
      ),
      contains('s9'),
    );
    expect(configA.baseline!.playlistSongIds['Road trip'], {'s1', 's9'});
  });

  test('renommage_du_pair_reclafe_la_cle_de_baseline', () async {
    await sync();
    expect(configA.baseline!.playlistSongIds['Road trip'], {'s1'});

    // Contenu identique à la baseline sous un autre nom → renommage détecté.
    peer.snapshotBody = remoteSnapshot([
      remoteState('Voyage', ['s1'], updatedAt: _futureMs, updatedBy: 'dev-b'),
    ], deviceId: 'dev-b').toJson();

    final summary = await sync();

    expect(summary.errors, isEmpty);
    expect(await deviceA.playlistsByName(), contains('Voyage'));
    final baseline = configA.baseline!.playlistSongIds;
    expect(baseline.keys, isNot(contains('Road trip')));
    expect(baseline['Voyage'], {'s1'});
  });

  test(
    'un resume trop rapproche est ignore, la synchro manuelle non',
    () async {
      await schedulerA.dispose();
      var now = DateTime(2026, 1, 1, 12);
      schedulerA = SyncScheduler(
        engine: deviceA.engine,
        client: clientA,
        config: configA,
        clock: () => now,
      );

      final first = await sync();
      expect(first.skipped, isFalse);

      now = now.add(const Duration(seconds: 5));
      final second = await schedulerA.syncNow(reason: 'resume');
      expect((second as Ok<SyncSummary, Failure>).value.skipped, isTrue);

      final manual = await schedulerA.syncNow();
      expect((manual as Ok<SyncSummary, Failure>).value.skipped, isFalse);
    },
  );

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
      await peer.stop();
      final result = await schedulerA.syncNow();

      expect(result, isA<Err<SyncSummary, Failure>>());
      final failure = (result as Err<SyncSummary, Failure>).failure;
      expect(failure.code, startsWith('sync_transport_'));
      expect(configA.baseline, isNull, reason: 'rien n’a été synchronisé');
    },
  );
}
