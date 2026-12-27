/// Tests de l'écrivain de checkpoint (spec D4, plan T5) : le checkpoint est
/// écrit **une fois par transition** — changement de morceau, de file, pause,
/// seek — et **jamais** à chaque tick de position. Un faux
/// `SharedPreferencesStorePlatform` compte réellement les écritures.
library;

import 'dart:async';
import 'dart:math';

import 'package:anymusic/data/persistence/checkpoint_writer.dart';
import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../../features/player/fake_playback_engine.dart';

const Song kSongA = Song(id: 'a', title: 'Titre A', artists: ['Artiste A']);
const Song kSongB = Song(id: 'b', title: 'Titre B', artists: ['Artiste B']);

void main() {
  late _CountingStore store;
  late ProviderContainer container;
  late FakePlaybackEngine engine;
  late CheckpointWriter writer;

  setUp(() async {
    // Reset du cache SharedPreferences, puis compteur d'écritures en place.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = _CountingStore();
    SharedPreferencesStorePlatform.instance = store;
    container = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine = FakePlaybackEngine()),
        streamResolverProvider.overrideWithValue(
          FakeStreamResolver.resolving(kFakeStream),
        ),
        shuffleRandomProvider.overrideWithValue(Random(42)),
      ],
    );
    final prefs = await SharedPreferences.getInstance();
    writer = CheckpointWriter(container: container, prefs: prefs)..start();
  });

  tearDown(() async {
    await writer.dispose();
    await engine.close();
    container.dispose();
  });

  test(
    'play, seek, pause → exactement 3 écritures (ticks intercalés : 0)',
    () async {
      final notifier = container.read(playerControllerProvider.notifier);

      await notifier.playSong(kSongA);
      engine.emitProcessingState(PlaybackProcessingState.ready);
      engine.emitPlaying(true);
      await pumpEventQueue();

      expect(store.checkpointWrites, 1, reason: 'playSong = 1 transition');

      // Ticks de position : la progression régulière n'est PAS une transition.
      engine.emitPosition(const Duration(seconds: 1));
      engine.emitPosition(const Duration(seconds: 2));
      engine.emitPosition(const Duration(seconds: 3));
      await pumpEventQueue();

      expect(
        store.checkpointWrites,
        1,
        reason: 'ticks de position = zéro écriture',
      );

      // Seek : saut de position → transition (spec D4).
      await notifier.seekTo(const Duration(seconds: 42));
      await pumpEventQueue();

      expect(store.checkpointWrites, 2, reason: 'seek = 1 transition');

      // Pause : le moteur confirme, le statut bascule → transition.
      await notifier.togglePlayPause();
      engine.emitPlaying(false);
      await pumpEventQueue();

      expect(store.checkpointWrites, 3, reason: 'pause = 1 transition');
    },
  );

  test('une séquence de ticks de position → zéro écriture', () async {
    final notifier = container.read(playerControllerProvider.notifier);
    await notifier.playSong(kSongA);
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    await pumpEventQueue();
    final baseline = store.checkpointWrites;

    for (var i = 1; i <= 20; i++) {
      engine.emitPosition(Duration(seconds: i));
    }
    await pumpEventQueue();

    expect(store.checkpointWrites, baseline);
  });

  test(
    'la valeur persistée reflète la dernière transition (aller-retour)',
    () async {
      final notifier = container.read(playerControllerProvider.notifier);
      await notifier.setQueue([kSongA, kSongB], startIndex: 1);
      engine.emitProcessingState(PlaybackProcessingState.ready);
      engine.emitPlaying(true);
      // Laisser le moteur livrer `ready` : sans cela `_processing` est encore
      // `loading` et `seekTo` est neutralisé (jamais de position à persister).
      await pumpEventQueue();
      await notifier.seekTo(const Duration(seconds: 42));
      await pumpEventQueue();

      final prefs = await SharedPreferences.getInstance();
      final restored = PlaybackCheckpoint.load(prefs);

      expect(restored, isNotNull);
      expect(restored!.queue, [kSongA, kSongB]);
      expect(restored.currentIndex, 1);
      expect(restored.position, const Duration(seconds: 42));
    },
  );

  test('changement de morceau (next) → une écriture de plus', () async {
    final notifier = container.read(playerControllerProvider.notifier);
    await notifier.setQueue([kSongA, kSongB], startIndex: 0);
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    await pumpEventQueue();
    final baseline = store.checkpointWrites;

    await notifier.next();
    await pumpEventQueue();

    expect(store.checkpointWrites, baseline + 1);
    final prefs = await SharedPreferences.getInstance();
    expect(PlaybackCheckpoint.load(prefs)!.currentIndex, 1);
  });

  test('changement de file → écriture ; file vide → aucune écriture', () async {
    final notifier = container.read(playerControllerProvider.notifier);
    await notifier.playSong(kSongA);
    await pumpEventQueue();
    final baseline = store.checkpointWrites;

    await notifier.setQueue([kSongA, kSongB], startIndex: 0);
    await pumpEventQueue();

    expect(store.checkpointWrites, baseline + 1);

    // File vidée : rien de restaurable, donc jamais d'écriture qui
    // écraserait un dernier état exploitable.
    await notifier.setQueue(const []);
    await pumpEventQueue();

    expect(store.checkpointWrites, baseline + 1);
  });

  test(
    'toggleMute n\'écrit pas (ni aucun autre bruit non-transition)',
    () async {
      final notifier = container.read(playerControllerProvider.notifier);
      await notifier.playSong(kSongA);
      engine.emitProcessingState(PlaybackProcessingState.ready);
      engine.emitPlaying(true);
      await pumpEventQueue();
      final baseline = store.checkpointWrites;

      await notifier.toggleMute();
      engine.emitDuration(const Duration(seconds: 180));
      await pumpEventQueue();

      expect(store.checkpointWrites, baseline);
    },
  );

  group('sauvegarde périodique', () {
    test('écrit la position écoulée sans aucune transition', () async {
      final notifier = container.read(playerControllerProvider.notifier);
      await notifier.playSong(kSongA);
      engine.emitProcessingState(PlaybackProcessingState.ready);
      engine.emitPlaying(true);
      engine.emitPosition(const Duration(seconds: 1));
      engine.emitPosition(const Duration(seconds: 2));
      await pumpEventQueue();
      expect(store.checkpointWrites, 1);

      await writer.autosave();
      expect(store.checkpointWrites, 2);
      final prefs = await SharedPreferences.getInstance();
      expect(
        PlaybackCheckpoint.load(prefs)!.position,
        const Duration(seconds: 2),
      );

      await writer.autosave();
      expect(store.checkpointWrites, 2, reason: 'rien de neuf : rien écrit');
    });

    testWidgets('bat à la période demandée et écrit aussi les réglages', (
      t,
    ) async {
      var settings = 0;
      final periodic = CheckpointWriter(
        container: container,
        prefs: await SharedPreferences.getInstance(),
        autosaveEvery: const Duration(minutes: 1),
        onAutosave: () async => settings++,
      )..start();
      await t.pump(const Duration(seconds: 59));
      expect(settings, 0);
      await t.pump(const Duration(seconds: 1));
      expect(settings, 1);
      await t.pump(const Duration(minutes: 1));
      expect(settings, 2);
      unawaited(periodic.dispose());
      await t.pump(const Duration(minutes: 5));
      expect(settings, 2, reason: 'arrêtée avec l écrivain');
    });

    test('un échec d écriture ne bloque pas les suivantes', () async {
      final prefs = await SharedPreferences.getInstance();
      var calls = 0;
      final flaky = CheckpointWriter(
        container: container,
        prefs: prefs,
        onAutosave: () async {
          calls++;
          if (calls == 1) throw StateError('disque plein');
        },
      );
      await flaky.autosave();
      await flaky.autosave();
      expect(calls, 2);
    });
  });
}

/// Store SharedPreferences qui compte les écritures de la clé de checkpoint.
///
/// `SharedPreferences._setValue` préfixe la clé (`flutter.audio_queue_v1`)
/// avant de la passer au store, tandis que son cache interne garde la clé
/// nue — d'où ce test sur le suffixe.
class _CountingStore extends SharedPreferencesStorePlatform {
  final Map<String, Object> values = <String, Object>{};
  int checkpointWrites = 0;

  bool _isCheckpoint(String key) =>
      key == PlaybackCheckpoint.kPrefKey ||
      key.endsWith('.${PlaybackCheckpoint.kPrefKey}');

  @override
  Future<Map<String, Object>> getAll() async => values;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (_isCheckpoint(key)) checkpointWrites += 1;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    if (_isCheckpoint(key)) checkpointWrites += 1;
    values.remove(key);
    return true;
  }

  @override
  Future<bool> clear() async {
    values.clear();
    return true;
  }
}
