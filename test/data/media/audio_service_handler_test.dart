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
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:anymusic/features/player/media_session_bridge.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/data/media/audio_service_handler.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../features/player/fake_playback_engine.dart';

const Song _a = Song(id: 'AAA', title: 'Skyfall', artists: ['Adele']);
const Song _b = Song(id: 'BBB', title: 'Hello', artists: ['Adele']);

/// Troisième morceau : indispensable pour prouver qu'une commande « suivant »
/// ne saute JAMAIS deux morceaux (file d'au moins 3 pistes).
const Song _c = Song(id: 'CCC', title: 'Rolling', artists: ['Adele']);

/// Checkpoint d'un réveil casque : la file telle qu'elle a été laissée avant
/// la mort du processus (spec D5-1).
const PlaybackCheckpoint kWakeCheckpoint = PlaybackCheckpoint(
  queue: [_a, _b],
  currentIndex: 1,
  position: Duration(seconds: 42),
  repeatMode: RepeatMode.off,
  shuffle: false,
  updatedAt: 1730000000000,
);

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

  group('commandes système : pont branché (D3) — exécution UNIQUE', () {
    /// Rejoue la garde exacte de `MediaSessionListener._handleCommand` : le
    /// pont du widget tree est l'exécuteur une fois le port branché.
    void Function(MediaSessionCommand command) dispatch(_HandlerHarness h) {
      return (command) {
        final notifier = h.container.read(playerControllerProvider.notifier);
        final status = h.container.read(playerControllerProvider).status;
        switch (command.type) {
          case MediaSessionCommandType.play:
            if (status == PlayerStatus.paused) {
              unawaited(notifier.togglePlayPause());
            }
          case MediaSessionCommandType.pause:
            if (status == PlayerStatus.playing) {
              unawaited(notifier.togglePlayPause());
            }
          case MediaSessionCommandType.next:
            unawaited(notifier.next());
          case MediaSessionCommandType.previous:
            unawaited(notifier.previous());
          case MediaSessionCommandType.seekTo:
            final position = command.position;
            if (position != null) unawaited(notifier.seekTo(position));
        }
      };
    }

    test(
      'play() avec pont : la commande est republiée, l\'exécution est UNIQUE',
      () async {
        final h = await _mount();
        await h.play(_a);
        await h.container
            .read(playerControllerProvider.notifier)
            .togglePlayPause();
        h.engine.emitPlaying(false);
        await pumpEventQueue();
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.paused,
        );
        final playBefore = h.engine.playCalls;

        final received = <MediaSessionCommand>[];
        final subscription = h.handler.commands.listen((command) {
          received.add(command);
          dispatch(h)(command);
        });
        addTearDown(subscription.cancel);

        await h.handler.play();
        await pumpEventQueue();

        expect(
          received.single.type,
          MediaSessionCommandType.play,
          reason: 'le pont reçoit bien le callback republié',
        );
        expect(
          h.engine.playCalls,
          playBefore + 1,
          reason: 'UNE seule exécution — jamais de double bascule',
        );
      },
    );

    test('pause() avec pont : republiée et exécutée UNE fois', () async {
      final h = await _mount();
      await h.play(_a);
      final pauseBefore = h.engine.pauseCalls;

      final received = <MediaSessionCommand>[];
      final subscription = h.handler.commands.listen((command) {
        received.add(command);
        dispatch(h)(command);
      });
      addTearDown(subscription.cancel);

      await h.handler.pause();
      await pumpEventQueue();

      expect(received.single.type, MediaSessionCommandType.pause);
      expect(
        h.engine.pauseCalls,
        pauseBefore + 1,
        reason: 'exécution unique (le direct ET le pont ne cumulent pas)',
      );
    });

    test(
      'skipToNext() avec pont : UNE seule avance (jamais deux morceaux sautés)',
      () async {
        final h = await _mount();
        await h.container.read(playerControllerProvider.notifier).setQueue([
          _a,
          _b,
          _c,
        ], startIndex: 0);
        h.engine
          ..emitProcessingState(PlaybackProcessingState.ready)
          ..emitPlaying(true);
        await pumpEventQueue();
        final openedBefore = h.engine.opened.length;

        final received = <MediaSessionCommand>[];
        final subscription = h.handler.commands.listen((command) {
          received.add(command);
          dispatch(h)(command);
        });
        addTearDown(subscription.cancel);

        await h.handler.skipToNext();
        await pumpEventQueue();

        expect(
          received.where((c) => c.type == MediaSessionCommandType.next).length,
          1,
          reason: 'un seul callback republié',
        );
        expect(
          h.engine.opened.length,
          openedBefore + 1,
          reason:
              'un seul morceau ouvert : la double exécution sauterait '
              'deux pistes (regression D3)',
        );
        expect(h.container.read(playerControllerProvider).currentIndex, 1);
      },
    );
  });

  group('republication depuis le port (D3) — canaux de publication', () {
    test(
      'publishTrack prend l\'identifiant DU CONTRÔLEUR (jamais inventé)',
      () async {
        final h = await _mount();
        await h.play(_a);

        h.handler.publishTrack(
          title: 'Titre du port',
          artist: 'Artiste du port',
          album: 'Album du port',
          artworkUrl: 'https://img.example/port.jpg',
          duration: const Duration(seconds: 180),
        );

        final item = h.handler.mediaItem.value;
        expect(item, isNotNull);
        expect(
          item!.id,
          _a.id,
          reason:
              'le contrat setTrack ne porte pas d\'id : le contrôleur '
              'seule source, jamais d\'id fabriqué',
        );
        expect(item.title, 'Titre du port');
        expect(item.artist, 'Artiste du port');
        expect(item.album, 'Album du port');
        expect(item.artUri, Uri.parse('https://img.example/port.jpg'));
        expect(item.duration, const Duration(seconds: 180));
      },
    );

    test(
      'publishTrack sans morceau courant → rien (jamais de piste fabriquée)',
      () async {
        final h = await _mount();

        h.handler.publishTrack(title: 'X', artist: 'Y');

        expect(h.handler.mediaItem.value, isNull);
      },
    );

    test('publishPlaybackState conserve le traitement du contrôleur (le port '
        'ne connaît que lecture/pause)', () async {
      final h = await _mount();
      await h.play(_a);

      h.handler.publishPlaybackState(
        playing: true,
        position: const Duration(seconds: 42),
      );

      final published = h.handler.playbackState.value;
      expect(published.playing, isTrue);
      expect(published.updatePosition, const Duration(seconds: 42));
      expect(published.processingState, AudioProcessingState.ready);
    });

    test(
      'publishPlaybackState conserve completed (aucun traitement réinventé)',
      () async {
        final h = await _mount();
        await h.play(_a);
        h.engine.emitProcessingState(PlaybackProcessingState.completed);
        await pumpEventQueue();

        h.handler.publishPlaybackState(playing: false, position: Duration.zero);

        final published = h.handler.playbackState.value;
        expect(published.processingState, AudioProcessingState.completed);
        expect(published.playing, isFalse);
      },
    );

    test('clearTrack retire la piste de la notification', () async {
      final h = await _mount();
      await h.play(_a);
      expect(h.handler.mediaItem.value, isNotNull);

      h.handler.clearTrack();

      expect(h.handler.mediaItem.value, isNull);
    });
  });

  group(
    'D8 — focus audio minimal : pause, jamais de reprise ni de ducking',
    () {
      test('interruption qui commence (appel / notif) → pause', () async {
        final h = await _mount();
        await h.play(_a);

        await h.handler.onAudioInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        // Le moteur confirme sa mise en silence par son événement (discipline
        // des tests T3 : le statut ne change qu'à la réception moteur).
        h.engine.emitPlaying(false);
        await pumpEventQueue();

        expect(h.engine.pauseCalls, 1);
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.paused,
        );
      });

      test('fin d\'interruption → JAMAIS de reprise automatique', () async {
        final h = await _mount();
        await h.play(_a);
        await h.handler.onAudioInterruption(
          AudioInterruptionEvent(true, AudioInterruptionType.pause),
        );
        h.engine.emitPlaying(false);
        await pumpEventQueue();
        final playBefore = h.engine.playCalls;

        h.handler.onAudioInterruption(
          AudioInterruptionEvent(false, AudioInterruptionType.pause),
        );
        await pumpEventQueue();

        expect(
          h.engine.playCalls,
          playBefore,
          reason: 'la reprise reste manuelle (spec D8)',
        );
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.paused,
        );
      });

      test(
        'duck ignoré : ni pause, ni baisse de volume (hors périmètre D8)',
        () async {
          final h = await _mount();
          await h.play(_a);

          h.handler.onAudioInterruption(
            AudioInterruptionEvent(true, AudioInterruptionType.duck),
          );
          await pumpEventQueue();

          expect(h.engine.pauseCalls, 0);
          expect(
            h.engine.mutedCalls,
            isEmpty,
            reason: 'jamais de ducking fabriqué',
          );
          expect(
            h.container.read(playerControllerProvider).status,
            PlayerStatus.playing,
          );
        },
      );

      test('déconnexion Bluetooth (becomingNoisy) → pause immédiate', () async {
        final h = await _mount();
        await h.play(_a);

        await h.handler.onBecomingNoisy();
        h.engine.emitPlaying(false);
        await pumpEventQueue();

        expect(h.engine.pauseCalls, 1);
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.paused,
        );
      });

      test('musique sur un autre appareil : casque débranché sans effet, '
          'boutons de volume pour lui', () async {
        final h = await _mount();
        await h.play(_a);
        final sent = <Map<String, Object?>>[];
        h.container
            .read(playerControllerProvider.notifier)
            .mirror(
              h.container
                  .read(playerControllerProvider)
                  .copyWith(remote: 'PC', volume: 0.5),
              sent.add,
            );
        await h.handler.onBecomingNoisy();
        expect(sent, isEmpty);

        final info = h.handler.androidPlaybackInfo.value;
        expect(info, isA<RemoteAndroidPlaybackInfo>());
        expect((info as RemoteAndroidPlaybackInfo).volume, 10);
        await h.handler.androidSetRemoteVolume(15);
        expect(sent.single, {'do': 'volume', 'value': 0.75});
        await h.handler.androidAdjustRemoteVolume(AndroidVolumeDirection.raise);
        expect(sent.last['value'], closeTo(0.8, 1e-9));
        expect(h.engine.volumes, isEmpty);
      });

      test('becomingNoisy déjà en pause → neutre', () async {
        final h = await _mount();
        await h.play(_a);
        await h.handler.pause();
        h.engine.emitPlaying(false);
        await pumpEventQueue();
        final pauseBefore = h.engine.pauseCalls;

        await h.handler.onBecomingNoisy();
        await pumpEventQueue();

        expect(
          h.engine.pauseCalls,
          pauseBefore,
          reason: 'pause en pause : rien à faire',
        );
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.paused,
        );
      });

      test(
        'startAudioSession : configuration best-effort, jamais d\'exception',
        () async {
          final h = await _mount();

          await expectLater(h.handler.startAudioSession(), completes);
        },
      );
    },
  );

  group('réveil casque (spec D5-1 : reconstruire depuis le checkpoint)', () {
    test('play() sur file vide restaure le checkpoint puis joue', () async {
      final h = await _mount(loadCheckpoint: () async => kWakeCheckpoint);
      // Contrôleur vierge : le processus est mort, le service naît du
      // réveil casque — la file n'existe que dans le checkpoint.

      final flight = h.handler.play();
      await pumpEventQueue();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      await flight;
      h.engine.emitPlaying(true);
      await pumpEventQueue();

      final state = h.container.read(playerControllerProvider);
      expect(state.queue, [_a, _b]);
      expect(state.currentIndex, 1);
      expect(state.song, _b, reason: 'la piste courante du checkpoint');
      expect(state.position, const Duration(seconds: 42));
      expect(h.engine.opened, [kFakeStream], reason: 'UNE SEULE ouverture');
      expect(
        h.engine.playCalls,
        1,
        reason: 'D5-1 : l\'intention play suit la reconstruction',
      );
      expect(
        state.status,
        PlayerStatus.playing,
        reason: 'le réveil casque repart en lecture, pas en pause',
      );
    });

    test(
      'montage + réveil concurrents : une seule open(), play appliqué',
      () async {
        final h = await _mount(loadCheckpoint: () async => kWakeCheckpoint);
        final notifier = h.container.read(playerControllerProvider.notifier);

        // Le montage de l'app relit le checkpoint au moment exact où le
        // bouton casque arrive : les deux voient la file vide.
        final mount = notifier.restoreFromCheckpointIfIdle(kWakeCheckpoint);
        final flight = h.handler.play();
        await pumpEventQueue();
        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        await Future.wait([mount, flight]);
        h.engine.emitPlaying(true);
        await pumpEventQueue();

        expect(h.engine.opened, [
          kFakeStream,
        ], reason: 'le gate partagé interdit la double reconstruction');
        expect(h.engine.playCalls, 1);
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.playing,
        );
      },
    );

    test(
      'play() sans checkpoint : rien à reconstruire, jamais d\'état fabriqué',
      () async {
        final h = await _mount(loadCheckpoint: () async => null);

        await h.handler.play();
        await pumpEventQueue();

        final state = h.container.read(playerControllerProvider);
        expect(state.status, PlayerStatus.idle);
        expect(state.queue, isEmpty);
        expect(h.engine.opened, isEmpty);
        expect(h.engine.playCalls, 0);
      },
    );

    test(
      'play() avec file déjà chargée : bascule, le checkpoint n\'est pas relu',
      () async {
        var loads = 0;
        final h = await _mount(
          loadCheckpoint: () async {
            loads++;
            return kWakeCheckpoint;
          },
        );
        await h.play(_a);
        await h.container
            .read(playerControllerProvider.notifier)
            .togglePlayPause();
        h.engine.emitPlaying(false);
        await pumpEventQueue();

        await h.handler.play();
        await pumpEventQueue();
        h.engine.emitPlaying(true);
        await pumpEventQueue();

        expect(loads, 0, reason: 'file non vide : jamais de relecture (D10)');
        expect(h.engine.opened.length, 1, reason: 'UNE SEULE open()');
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.playing,
        );
      },
    );

    test(
      'pont branché, file vide : l\'appui restaure et joue quand même',
      () async {
        final h = await _mount(loadCheckpoint: () async => kWakeCheckpoint);
        final received = <MediaSessionCommand>[];
        final subscription = h.handler.commands.listen(received.add);
        addTearDown(subscription.cancel);

        final flight = h.handler.play();
        await pumpEventQueue();
        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        await flight;

        expect(received, isEmpty, reason: 'exécution unique, sans le pont');
        expect(h.engine.opened, [kFakeStream]);
        expect(h.engine.playCalls, 1);
      },
    );

    test('l\'appui annonce la lecture AVANT la fin du chargement', () async {
      final h = await _mount(loadCheckpoint: () async => kWakeCheckpoint);
      final states = <PlaybackState>[];
      final subscription = h.handler.playbackState.listen(states.add);
      addTearDown(subscription.cancel);

      unawaited(h.handler.play());
      await pumpEventQueue();

      expect(h.engine.playCalls, 0, reason: 'le moteur charge encore');
      expect(
        states.any(
          (s) => s.playing && s.processingState == AudioProcessingState.loading,
        ),
        isTrue,
      );
      expect(states.last.playing, isTrue, reason: 'tenu jusqu\'au son');
    });

    test(
      'longue pause : adresse redemandée, position gardée, éveil tenu',
      () async {
        final h = await _mount(staleStreamAfter: Duration.zero);
        await h.play(_a);
        h.engine.emitPosition(const Duration(seconds: 42));
        await h.container
            .read(playerControllerProvider.notifier)
            .togglePlayPause();
        h.engine.emitPlaying(false);
        await pumpEventQueue();

        final flight = h.handler.play();
        await pumpEventQueue();
        expect(h.engine.opened, hasLength(2), reason: 'adresse redemandée');
        expect(
          h.container.read(playerControllerProvider).position,
          const Duration(seconds: 42),
        );
        expect(
          h.handler.playbackState.value.playing,
          isTrue,
          reason: 'le chargement ne doit pas relâcher le verrou d\'éveil',
        );
        h.engine
          ..emitProcessingState(PlaybackProcessingState.ready)
          ..emitPlaying(true);
        await flight;
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.playing,
        );
      },
    );

    test('rien à reprendre : l\'annonce est retirée', () async {
      final h = await _mount(loadCheckpoint: () async => null);
      await h.handler.play();
      final last = h.handler.playbackState.value;
      expect(last.playing, isFalse);
      expect(last.processingState, AudioProcessingState.idle);
    });

    test(
      'chargement échoué (hors ligne) : l\'appui suivant réessaie',
      () async {
        var online = false;
        final h = await _mount(
          loadCheckpoint: () async => kWakeCheckpoint,
          resolver: FakeStreamResolver(
            (_) => online
                ? const Ok<MediaStream, Failure>(kFakeStream)
                : const Err<MediaStream, Failure>(
                    PlaybackFailure(PlaybackFailureReason.unknown),
                  ),
          ),
        );
        final subscription = h.handler.commands.listen((_) {});
        addTearDown(subscription.cancel);
        await h.handler.play();
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.failed,
        );

        online = true;
        final flight = h.handler.play();
        await pumpEventQueue();
        h.engine
          ..emitProcessingState(PlaybackProcessingState.ready)
          ..emitPlaying(true);
        await flight;
        final state = h.container.read(playerControllerProvider);
        expect(state.status, PlayerStatus.playing);
        expect(state.song, _b);
      },
    );

    test('Android demande le dernier titre écouté', () async {
      final h = await _mount(loadCheckpoint: () async => kWakeCheckpoint);
      final recent = await h.handler.getChildren(AudioService.recentRootId);
      expect(recent.single.id, _b.id);
      expect(recent.single.playable, isTrue);
      expect(
        await h.handler.getChildren(AudioService.browsableRootId),
        isEmpty,
      );
    });
  });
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
///
/// [loadCheckpoint] simule l'accès au checkpoint injecté à la composition
/// (spec D5-1) : par défaut aucun — le handler ne restaure rien.
Future<_HandlerHarness> _mount({
  Future<PlaybackCheckpoint?> Function()? loadCheckpoint,
  StreamResolver? resolver,
  Duration? staleStreamAfter,
}) async {
  final engine = FakePlaybackEngine();
  final container = ProviderContainer(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      if (staleStreamAfter != null)
        staleStreamAfterProvider.overrideWithValue(staleStreamAfter),
      streamResolverProvider.overrideWithValue(
        resolver ?? FakeStreamResolver.resolving(kFakeStream),
      ),
    ],
  );
  addTearDown(container.dispose);
  final handler = AnyAudioHandler(container, loadCheckpoint: loadCheckpoint);
  addTearDown(handler.dispose);
  return _HandlerHarness._(container, engine, handler);
}
