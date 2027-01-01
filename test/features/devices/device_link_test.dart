// Deux appareils complets reliés par de vrais serveurs HTTP en boucle locale :
// passage de la lecture, indépendance, et échange des fichiers ajoutés.
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/data/downloads/local_file_sync.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/devices/device_button.dart';
import 'package:anymusic/features/devices/device_link.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_feature.dart';
import 'package:anymusic/sync/transport/peer_finder.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:anymusic/sync/transport/sync_server.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/downloads/local_download_repository_test.dart'
    show FakeQualityStreamSource;
import '../../sync/sync_test_support.dart' show DeviceHarness;
import '../player/fake_playback_engine.dart';

/// Moteur qui obéit tout de suite, comme le vrai une fois le flux chargé.
class _Engine extends FakePlaybackEngine {
  @override
  Future<void> open(MediaStream stream) async {
    await super.open(stream);
    emitProcessingState(PlaybackProcessingState.ready);
  }

  @override
  Future<void> play() async {
    await super.play();
    emitPlaying(true);
  }

  @override
  Future<void> pause() async {
    await super.pause();
    emitPlaying(false);
  }
}

class _Device {
  _Device(this.config, this.platform, this.directory, SharedPreferences prefs) {
    final client = MockClient((_) async => http.Response('', 500));
    downloads = LocalDownloadRepository(
      resolver: FakeStreamResolver.resolving(kFakeStream),
      qualitySource: FakeQualityStreamSource.range(),
      client: client,
      directory: directory,
    );
    covers = OfflineCovers(directory, client);
    container = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine),
        streamResolverProvider.overrideWithValue(
          FakeStreamResolver(
            (_) => readable
                ? const Ok(kFakeStream)
                : const Err(PlaybackFailure(PlaybackFailureReason.decode)),
          ),
        ),
        downloadsRepositoryProvider.overrideWithValue(downloads),
        syncConfigProvider.overrideWith((ref) async => config),
        peerFinderProvider.overrideWithValue((_) async => found),
        syncClientProvider.overrideWith((ref) => peer),
        localFileSyncProvider.overrideWithValue(
          LocalFileSync(downloads, covers, prefs),
        ),
      ],
    );
  }

  final SyncConfig config;
  final String platform;
  final Directory directory;
  final _Engine engine = _Engine();
  late final LocalDownloadRepository downloads;
  late final OfflineCovers covers;
  late final ProviderContainer container;
  late final SyncServer server;
  SyncClient? peer;
  bool readable = true;

  /// Ce que la recherche sur le réseau trouverait.
  List<FoundPeer> found = const [];

  DeviceLink get link => container.read(deviceLinkProvider);
  PlayerNotifier get player => container.read(playerControllerProvider.notifier);
  PlayerState get state => container.read(playerControllerProvider);

  Future<void> start(DeviceHarness sync) async {
    server = SyncServer(
      engine: sync.engine,
      deviceInfo: DeviceInfo(
        deviceId: config.deviceId,
        deviceName: 'AnyMusic $platform',
        platform: platform,
        appVersion: '1',
        protocolVersion: kSyncProtocolVersion,
      ),
      port: 0,
      address: InternetAddress.loopbackIPv4,
      allowedDevices: config.trustedDevices,
      peer: link,
    );
    await server.start();
  }

  Future<List<String>> files() async => [
    for (final track
        in (await downloads.list() as Ok<List<DownloadedTrack>, Failure>).value)
      track.title,
  ];

  /// Ajoute un fichier, comme le ferait le sélecteur.
  Future<Song> add(String content, {List<int>? cover}) async {
    final file = File('${directory.path}/$content.tmp')
      ..writeAsStringSync(content);
    final song = Song(
      id: 'local_${await sha1OfFile(file.path)}',
      title: content,
      artists: const [],
      year: '1999',
      coverUrl: cover == null ? null : await covers.put(cover),
    );
    await downloads.importFile(file, song, bitrateKbps: 320);
    return song;
  }
}

/// Attend que [done] soit vrai : les échanges passent par le réseau.
Future<void> until(bool Function() done, {int seconds = 5}) async {
  final clock = Stopwatch()..start();
  while (!done()) {
    if (clock.elapsed.inSeconds >= seconds) fail('toujours pas après $seconds s');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Song _song(String id) => Song(id: id, title: 'Titre $id', artists: const ['A']);

void main() {
  group('deux appareils', () {
    late _Device phone;
    late _Device pc;
    late DeviceHarness sync;

    setUp(() async {
      // `testWidgets`, plus bas, coupe le réseau de tout le fichier.
      HttpOverrides.global = null;
      sync = DeviceHarness.create();
      Future<_Device> device(String platform) async {
        // Préférences propres à chaque appareil.
        SharedPreferences.setMockInitialValues({'sync_enabled': true});
        final directory = Directory.systemTemp.createTempSync('anymusic-dev');
        addTearDown(() => directory.deleteSync(recursive: true));
        return _Device(
          await SyncConfig.load(),
          platform,
          directory,
          await SharedPreferences.getInstance(),
        );
      }

      phone = await device('android');
      pc = await device('windows');
      for (final (here, there) in [(phone, pc), (pc, phone)]) {
        await here.config.trustDevice(there.config.deviceId);
        await here.start(sync);
      }
      for (final (here, there) in [(phone, pc), (pc, phone)]) {
        here.peer = SyncClient(
          baseUrl: 'http://127.0.0.1:${there.server.boundPort}',
          deviceId: here.config.deviceId,
        );
      }
    });

    tearDown(() async {
      for (final device in [phone, pc]) {
        device.peer?.close();
        await device.server.stop();
        device.container.dispose();
        await device.engine.close();
      }
      await sync.close();
    });

    test('la lecture passe au PC au même endroit, le téléphone le commande',
        () async {
      await phone.player.setQueue([
        _song('1'),
        _song('2'),
        _song('3'),
      ], startIndex: 1);
      phone.engine.emitPosition(const Duration(seconds: 42));
      await pumpEventQueue();

      expect(await phone.link.sendToPeer(), isNull);
      await pumpEventQueue();

      expect(pc.state.song?.id, '2');
      expect([for (final s in pc.state.queue) s.id], ['1', '2', '3']);
      expect(pc.engine.seeks, contains(const Duration(seconds: 42)));
      expect(pc.engine.isAudible, isTrue);
      expect(phone.engine.isAudible, isFalse);

      // Le téléphone affiche ce que joue le PC et avance avec lui.
      expect(phone.state.remote, 'PC');
      expect(phone.state.song?.id, '2');
      expect(phone.state.status, PlayerStatus.playing);
      final shown = phone.state.position;
      expect(shown, greaterThanOrEqualTo(const Duration(seconds: 42)));
      await until(() => phone.state.position > shown);

      // Pause, lecture, saut, volume, suivant, autre titre : tout va au PC.
      await phone.player.togglePlayPause();
      expect(phone.state.status, PlayerStatus.paused);
      await until(() => !pc.engine.isAudible);
      await phone.player.togglePlayPause();
      await until(() => pc.engine.isAudible);
      await phone.player.seekTo(const Duration(seconds: 90));
      await until(() => pc.engine.seeks.last == const Duration(seconds: 90));
      for (final v in [0.9, 0.5, 0.3]) {
        await phone.player.setVolume(v);
      }
      await until(() => pc.state.volume == 0.3);
      await phone.player.next();
      await until(() => pc.state.song?.id == '3');
      await until(() => phone.state.song?.id == '3');
      await phone.player.setQueue([_song('8'), _song('9')], startIndex: 1);
      await until(() => phone.state.song?.id == '9');
      expect(pc.state.song?.id, '9');
      await phone.player.removeFromQueue(0);
      await until(() => phone.state.queue.length == 1);
      expect(pc.state.queue.single.id, '9');
      expect(pc.engine.isAudible, isTrue);
      expect(phone.engine.isAudible, isFalse);
      expect(phone.engine.volumes, isEmpty);

      // Et ce que fait le PC se voit sur le téléphone.
      await pc.player.playSong(_song('5'));
      await until(() => phone.state.song?.id == '5');
      await pc.player.togglePlayPause();
      await until(() => phone.state.status == PlayerStatus.paused);

      // Retour ici : en pause comme là-bas, avec le volume d'ici.
      await phone.player.togglePlayPause();
      await until(() => phone.state.status == PlayerStatus.playing);
      expect(await phone.link.takeFromPeer(), isNull);
      await pumpEventQueue();
      expect(phone.state.remote, isNull);
      expect(phone.state.volume, 1);
      expect(phone.engine.isAudible, isTrue);
      expect(pc.engine.isAudible, isFalse);

      // De nouveau indépendants.
      await phone.player.playSong(_song('7'));
      await pumpEventQueue();
      expect(pc.state.song?.id, '5');
    });

    test('ne plus commander : chacun la sienne', () async {
      await phone.player.playSong(_song('1'));
      await pumpEventQueue();
      expect(await phone.link.sendToPeer(), isNull);
      await phone.link.release();
      await pumpEventQueue();
      expect(phone.state.remote, isNull);
      expect(phone.state.status, PlayerStatus.paused);
      expect(pc.engine.isAudible, isTrue);
      await phone.player.playSong(_song('2'));
      await pumpEventQueue();
      expect(pc.state.song?.id, '1');
      expect(phone.engine.isAudible, isTrue);
    });

    test('commander l’autre sans changer ce qu’il joue, puis il part avec',
        () async {
      expect(await phone.link.controlPeer(), 'nothing_playing');
      expect(phone.state.remote, isNull);
      await pc.player.playSong(_song('4'));
      await pumpEventQueue();
      expect(await phone.link.controlPeer(), isNull);
      expect(phone.state.song?.id, '4');
      expect(pc.engine.isAudible, isTrue);

      // Le PC envoie sa lecture au téléphone : les rôles s'inversent.
      expect(await pc.link.sendToPeer(), isNull);
      await pumpEventQueue();
      expect(phone.state.remote, isNull);
      expect(phone.engine.isAudible, isTrue);
      expect(pc.state.remote, 'Téléphone');
      expect(pc.engine.isAudible, isFalse);
      await pc.player.togglePlayPause();
      await until(() => !phone.engine.isAudible);
    });

    test('une file entière passe, même très longue', () async {
      await phone.player.playSong(_song('0'));
      await pumpEventQueue();
      expect(await phone.link.sendToPeer(), isNull);
      await phone.player.setQueue([
        for (var i = 0; i < 4000; i++) _song('$i'),
      ], startIndex: 3000);
      await until(() => phone.state.queue.length == 4000);
      expect(pc.state.song?.id, '3000');
    });

    test('PC disparu : le téléphone reprend la main, en pause', () async {
      await phone.player.setQueue([_song('1'), _song('2')]);
      await pumpEventQueue();
      expect(await phone.link.sendToPeer(), isNull);
      await pc.server.stop();
      await until(() => phone.state.remote == null, seconds: 20);
      await pumpEventQueue();
      expect(phone.state.song?.id, '1');
      expect(phone.state.queue, hasLength(2));
      expect(phone.state.status, PlayerStatus.paused);
      expect(phone.engine.isAudible, isFalse);
    });

    test('commandes illisibles ou périmées ignorées', () async {
      await pc.player.setQueue([_song('1'), _song('2')]);
      await pumpEventQueue();
      for (final command in <Map<String, Object?>>[
        {},
        {'do': 'volume', 'value': 'fort'},
        {'do': 'setQueue', 'start': 0, 'songs': [1]},
        {'do': 'playAt', 'index': 1, 'rev': -1},
        {'do': 'remove', 'index': 0, 'rev': -1},
      ]) {
        expect(await phone.peer!.command(command), isA<Ok<Object?, Failure>>());
      }
      expect(pc.state.song?.id, '1');
      expect(pc.state.queue, hasLength(2));
      expect(pc.state.volume, 1);
    });

    test('en aléatoire, la suite reste la même sur l’autre appareil', () async {
      await phone.player.setQueue([for (var i = 0; i < 30; i++) _song('$i')]);
      phone.player.setShuffle(true);
      await pumpEventQueue();
      List<String> next(PlayerState s) => [
        for (final i in s.upcoming) s.queue[i].id,
      ];
      final expected = next(phone.state);

      expect(await phone.link.sendToPeer(), isNull);
      expect(pc.state.shuffle, isTrue);
      expect(next(pc.state), expected);
    });

    test('titre illisible ou PC absent : la musique reprend ici', () async {
      await phone.player.playSong(_song('1'));
      await pumpEventQueue();
      pc.readable = false;
      expect(await phone.link.sendToPeer(), 'peer_cannot_play');
      await pumpEventQueue();
      expect(phone.engine.isAudible, isTrue);

      await pc.server.stop();
      expect(await phone.link.sendToPeer(), isNotNull);
      await pumpEventQueue();
      expect(phone.engine.isAudible, isTrue);
    });

    test('reprendre ici met l’autre en pause', () async {
      await phone.player.playSong(_song('7'));
      await pumpEventQueue();
      expect(await pc.link.takeFromPeer(), isNull);
      await pumpEventQueue();
      expect(pc.state.song?.id, '7');
      expect(pc.engine.isAudible, isTrue);
      expect(phone.engine.isAudible, isFalse);
    });

    test('un appareil inconnu ne commande rien et ne lit aucun fichier',
        () async {
      await phone.add('secret');
      await phone.player.playSong(_song('1'));
      await pumpEventQueue();
      final stranger = SyncClient(
        baseUrl: 'http://127.0.0.1:${phone.server.boundPort}',
        deviceId: '33333333-3333-4333-8333-333333333333',
      );
      addTearDown(stranger.close);
      for (final answer in [
        await stranger.playback(),
        await stranger.pausePlayback(),
        await stranger.watchPlayback(since: 0, rev: 0),
        await stranger.command({'do': 'next'}),
        await stranger.localFiles(),
      ]) {
        final failure = (answer as Err<Map<String, Object?>, Failure>).failure;
        expect(failure.code, contains('device_not_trusted'));
      }
      expect(phone.engine.isAudible, isTrue);
    });

    test('les fichiers ajoutés passent dans les deux sens, à l’identique',
        () async {
      final png = [0x89, 0x50, 0x4E, 0x47, for (var i = 0; i < 12; i++) i];
      final song = await phone.add('du-tel', cover: png);
      await pc.add('du-pc');

      // Un seul appareil lance l'échange, l'autre suit.
      await phone.link.syncFiles(notify: true);
      for (var i = 0; i < 50 && (await pc.files()).length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(await phone.files(), unorderedEquals(['du-tel', 'du-pc']));
      expect(await pc.files(), unorderedEquals(['du-tel', 'du-pc']));

      final copy =
          (await pc.downloads.find(song.id) as Ok<DownloadedTrack?, Failure>)
              .value!;
      expect(File(copy.localPath).readAsStringSync(), 'du-tel');
      expect(copy.year, '1999');
      expect(copy.bitrateKbps, 320);
      expect(File(pc.covers.pathOf(copy.coverUrl!)!).readAsBytesSync(), png);

      // Supprimé sur le PC : il n'y revient pas seul, le téléphone le garde.
      await pc.downloads.remove(song.id);
      await pc.link.syncFiles();
      expect(await pc.files(), ['du-pc']);
      expect(await phone.files(), contains('du-tel'));

      // Le faire jouer là-bas le ramène.
      await phone.player.playSong(song);
      await pumpEventQueue();
      expect(await phone.link.sendToPeer(), isNull);
      expect(await pc.files(), contains('du-tel'));
    });

    test('une copie altérée est refusée', () async {
      final song = await phone.add('intact');
      File(phone.downloads.pathFor(song.id)).writeAsStringSync('abîmé');
      await pc.link.syncFiles();
      expect(await pc.files(), isEmpty);
    });

    test('la recherche trouve l’autre appareil, pas soi-même', () async {
      Future<List<FoundPeer>> search(_Device from) => findPeers(
        self: from.config.deviceId,
        hosts: ['127.0.0.1'],
        port: pc.server.boundPort,
      );
      final seen = (await search(phone)).single;
      expect(seen.info.deviceId, pc.config.deviceId);
      expect(await search(pc), isEmpty);
      final near = neighboursOf(['192.168.1.10', '169.254.3.4', '8.8.8.8']);
      expect(near, hasLength(253));
      expect(near, isNot(contains('192.168.1.10')));
    });

    test('adresse changée : reprise seule ; inconnu : à associer', () async {
      FoundPeer at(String ip, _Device device) =>
          (ip: ip, info: device.server.deviceInfo);
      await phone.config.pairWithDevice('10.0.0.2', pc.config.deviceId);
      phone.found = [at('10.0.0.9', pc)];
      expect(await phone.link.locate(), isNull);
      expect(phone.config.pairedDeviceIp, '10.0.0.9');

      // Joignable mais il ne nous reconnaît plus : à associer de nouveau.
      expect((await phone.link.locate())?.ip, '10.0.0.9');

      await phone.config.unpair();
      expect((await phone.link.locate())?.ip, '10.0.0.9');
      expect(phone.config.pairedDeviceIp, isNull);
    });

    test('l’adresse de l’autre appareil est apprise quand il appelle',
        () async {
      final config = phone.config, id = pc.config.deviceId;
      expect(await config.learnPeerAddress('inconnu', '10.0.0.9'), isFalse);
      expect(await config.learnPeerAddress(id, '10.0.0.2'), isTrue);
      expect(await config.learnPeerAddress(id, '10.0.0.2'), isFalse);
      expect(await config.learnPeerAddress(id, '10.0.0.3'), isTrue);
      expect(config.pairedDeviceIp, '10.0.0.3');
      // Dissocié volontairement : il ne se réassocie pas tout seul.
      await config.unpair();
      expect(await config.learnPeerAddress(id, '10.0.0.3'), isFalse);
    });
  });

  testWidgets('le serveur redémarre après un changement de réglage', (t) async {
    SharedPreferences.setMockInitialValues({});
    var starts = 0, stops = 0;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          syncServerProvider.overrideWith((ref) async {
            await ref.watch(syncConfigProvider.future);
            starts++;
            ref.onDispose(() => stops++);
            return null;
          }),
        ],
        child: const SyncInitializer(child: SizedBox()),
      ),
    );
    await t.pumpAndSettle();
    expect((starts, stops), (1, 0));
    ProviderScope.containerOf(
      t.element(find.byType(SyncInitializer)),
    ).invalidate(syncConfigProvider);
    await t.pumpAndSettle();
    expect(stops, 1);
    expect(starts, 2);
  });

  _controlledTest();

  testWidgets('la liste montre les deux appareils et envoie au toucher', (
    t,
  ) async {
    final link = _FakeLink();
    final engine = _Engine();
    addTearDown(engine.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          streamResolverProvider.overrideWithValue(
            FakeStreamResolver.resolving(kFakeStream),
          ),
          deviceLinkProvider.overrideWithValue(link),
          peerDeviceProvider.overrideWith(
            (ref) async =>
                (
                  name: 'PC',
                  isPhone: false,
                  song: null,
                  playing: false,
                  pairIp: null,
                ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: DeviceList())),
      ),
    );
    await t.pump();
    expect(find.text('Disponible'), findsOneWidget);

    final container = ProviderScope.containerOf(
      t.element(find.byType(DeviceList)),
    );
    await container
        .read(playerControllerProvider.notifier)
        .playSong(_song('1'));
    await t.pump();
    await t.tap(find.text('Écouter là-bas « Titre 1 »'));
    await t.pump();
    expect(link.sent, 1);
    expect(t.takeException(), isNull);
  });
}

void _controlledTest() {
  testWidgets('en télécommande : appareil nommé, volume et sortie', (t) async {
    final link = _FakeLink();
    final engine = _Engine();
    addTearDown(engine.close);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          deviceLinkProvider.overrideWithValue(link),
          peerDeviceProvider.overrideWith(
            (ref) async => (
              name: 'PC',
              isPhone: false,
              song: _song('1'),
              playing: true,
              pairIp: null,
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildAnymusicTheme(AnymusicAppearance.values.first),
          home: const Scaffold(
            body: Column(children: [DeviceButton(showName: true), DeviceList()]),
          ),
        ),
      ),
    );
    final sent = <Map<String, Object?>>[];
    final container = ProviderScope.containerOf(
      t.element(find.byType(DeviceList)),
    );
    container
        .read(playerControllerProvider.notifier)
        .mirror(
          PlayerState(
            song: _song('1'),
            status: PlayerStatus.paused,
            remote: 'PC',
          ),
          sent.add,
        );
    await t.pump();
    expect(find.text('Écoute sur PC'), findsOneWidget);
    expect(find.text('En pause : Titre 1'), findsOneWidget);
    await t.tap(find.byKey(const Key('volume-slider')));
    expect(sent.single['do'], 'volume');
    expect(engine.volumes, isEmpty);
    await t.tap(find.byKey(const Key('device-release')));
    await t.pump();
    expect(link.released, 1);
    await t.pumpWidget(const SizedBox());
  });
}

class _FakeLink implements DeviceLink {
  int sent = 0;
  int released = 0;

  @override
  Future<void> release() async => released++;

  @override
  Future<String?> sendToPeer() async {
    sent++;
    return 'timeout';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
