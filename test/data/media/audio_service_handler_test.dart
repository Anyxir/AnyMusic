// TDD du handler audio_service (spec D2, plan T3) : [AnyAudioHandler] traduit
// les commandes du système média Android (notification / boutons casque) vers
// le contrôleur du lecteur — la **seule** source de vérité. Le handler n'a
// aucun état de lecture propre : il délègue, il ne décide de rien.
//
// Montage headless, sans widget ni plateforme : un `ProviderContainer` avec un
// faux moteur `implements PlaybackEngine` et un faux résolveur ; le handler est
// construit directement (il vit hors du widget tree, comme dans l'isolat
// d'arrière-plan). Les assertions portent sur les appels réellement reçus par
// le faux moteur — preuve que la commande est bien passée par le contrôleur.
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/data/media/audio_service_handler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/player/fake_playback_engine.dart';

const Song _a = Song(id: 'AAA', title: 'Skyfall', artists: ['Adele']);
const Song _b = Song(id: 'BBB', title: 'Hello', artists: ['Adele']);

void main() {
  test(
    'play() reprend la lecture (toggle) quand le contrôleur est en pause',
    () async {
      final h = await _mount();
      await h.play(_a);
      expect(h.engine.playCalls, 1);

      // Mise en pause par le contrôleur : status devient paused.
      await h.container
          .read(playerControllerProvider.notifier)
          .togglePlayPause();
      h.engine.emitPlaying(false);
      await pumpEventQueue();
      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.paused,
      );
      final playCallsBefore = h.engine.playCalls;

      // La commande système « lecture » reprend : le moteur reçoit play().
      await h.handler.play();
      await pumpEventQueue();

      expect(h.engine.playCalls, playCallsBefore + 1);
    },
  );

  test(
    'play() ne met JAMAIS en pause (la commande système double parfois)',
    () async {
      final h = await _mount();
      await h.play(_a);
      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.playing,
      );
      final pauseCallsBefore = h.engine.pauseCalls;

      // Déjà en lecture : play() est neutre, il ne doit pas basculer en pause.
      await h.handler.play();
      await pumpEventQueue();

      expect(h.engine.pauseCalls, pauseCallsBefore);
    },
  );

  test('pause() met en pause quand le contrôleur joue', () async {
    final h = await _mount();
    await h.play(_a);
    expect(
      h.container.read(playerControllerProvider).status,
      PlayerStatus.playing,
    );

    await h.handler.pause();
    await pumpEventQueue();

    expect(h.engine.pauseCalls, 1);
  });

  test(
    'skipToNext() / skipToPrevious() changent de morceau via le contrôleur',
    () async {
      final h = await _mount();
      await h.container.read(playerControllerProvider.notifier).setQueue([
        _a,
        _b,
      ], startIndex: 0);
      h.engine
        ..emitProcessingState(PlaybackProcessingState.ready)
        ..emitPlaying(true);
      await pumpEventQueue();
      final openedBefore = h.engine.opened.length;

      await h.handler.skipToNext();
      await pumpEventQueue();
      await h.handler.skipToPrevious();
      await pumpEventQueue();

      expect(h.engine.opened.length, openedBefore + 2);
    },
  );

  test('seek() se traduit en recherche moteur via le contrôleur', () async {
    final h = await _mount();
    await h.play(_a);

    await h.handler.seek(const Duration(seconds: 42));
    await pumpEventQueue();

    expect(h.engine.seeks, [const Duration(seconds: 42)]);
  });

  test(
    'le handler publie le morceau et l’état de lecture (notification)',
    () async {
      final h = await _mount();
      await h.play(_a);

      expect(h.handler.mediaItem.value?.id, 'AAA');
      expect(h.handler.mediaItem.value?.title, 'Skyfall');
      expect(h.handler.mediaItem.value?.artist, 'Adele');
      expect(h.handler.playbackState.value.playing, isTrue);
    },
  );

  test(
    'le handler n’a aucun état de lecture propre (délégation totale)',
    () async {
      final h = await _mount();
      await h.play(_a);
      // L’état lu par le handler EST l’état du contrôleur : aucune copie.
      expect(
        h.handler.playbackState.value.playing,
        h.container.read(playerControllerProvider).status ==
            PlayerStatus.playing,
      );
    },
  );
}

/// Harnais : container contrôlé par le test, faux moteur, handler branché dessus.
class _HandlerHarness {
  _HandlerHarness._(this.container, this.engine, this.handler);

  final ProviderContainer container;
  final FakePlaybackEngine engine;
  final AnyAudioHandler handler;

  /// Joue [song] via le contrôleur, puis confirme la lecture côté moteur.
  Future<void> play(Song song) async {
    await container.read(playerControllerProvider.notifier).playSong(song);
    engine
      ..emitProcessingState(PlaybackProcessingState.ready)
      ..emitPlaying(true);
    await pumpEventQueue();
  }
}

/// Construit le container (faux moteur / résolveur) et le handler, sans widget.
Future<_HandlerHarness> _mount() async {
  final engine = FakePlaybackEngine();
  final container = ProviderContainer(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
    ],
  );
  addTearDown(container.dispose);
  final handler = AnyAudioHandler(container);
  addTearDown(handler.dispose);
  return _HandlerHarness._(container, engine, handler);
}
