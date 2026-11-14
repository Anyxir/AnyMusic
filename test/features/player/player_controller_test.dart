// Tests du contrôleur lecteur (spec §8.2) : chaque transition
// idle→loading→playing→paused→completed→failed est pilotée par le faux moteur
// et nommée à part. Aucun media_kit, aucun réseau : le contrat domaine est
// seul en jeu ici (review focus « zéro live »).
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_playback_engine.dart';

const Song _song = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

/// Deuxième morceau, sans durée de catalogue : toute durée affichée vient
/// donc du moteur — jamais d'une valeur héritée de la piste précédente.
const Song _songB = Song(id: 'B17E5CDE', title: 'Set Fire', artists: ['Adele']);

/// Montage headless : moteur et résolveur surchargés par les faux, jamais le
/// vrai media_kit (le contrat est tout ce que le contrôleur connaît).
({
  ProviderContainer container,
  FakePlaybackEngine engine,
  StreamResolver resolver,
})
_harness({required StreamResolver resolver}) {
  final engine = FakePlaybackEngine();
  final container = ProviderContainer(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
      // Reprise automatique sans attente : les timers de zéro milliseconde
      // sont purgés par `pumpEventQueue`, jamais par l'horloge réelle.
      autoRetryDelayProvider.overrideWithValue(Duration.zero),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, engine: engine, resolver: resolver);
}

/// Laisse les événements de flux (broadcast) être livrés.
Future<void> _settle() => pumpEventQueue();

void main() {
  test(
    'transition idle → loading : playSong passe en chargement immédiatement',
    () async {
      // Résolution en vol : le test la contrôle lui-même.
      final pending = _pendingResolver();
      final h = _harness(resolver: pending.resolver);

      final notifier = h.container.read(playerControllerProvider.notifier);
      var settled = false;
      final flight = notifier.playSong(_song).then((_) => settled = true);

      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.loading,
        reason:
            'idle → loading : le chargement est publié dès playSong, avant '
            'toute résolution',
      );
      expect(h.container.read(playerControllerProvider).song, _song);

      pending.resolver.completeOk(kFakeStream);
      await flight;
      await _settle();
      expect(settled, isTrue);
    },
  );

  test(
    'transition loading → playing : flux résolu, ouvert puis lecture',
    () async {
      final resolver = FakeStreamResolver.resolving(kFakeStream);
      final h = _harness(resolver: resolver);
      final notifier = h.container.read(playerControllerProvider.notifier);

      await notifier.playSong(_song);
      await _settle();

      expect(resolver.resolved, [
        _song,
      ], reason: 'le flux est résolu via StreamResolver');
      expect(h.engine.opened, [
        kFakeStream,
      ], reason: 'le flux résolu est ouvert sur le moteur');
      expect(h.engine.playCalls, 1, reason: 'la lecture suit l’ouverture');

      // Le moteur publie « prêt » puis « lecture » : le contrôleur reflète.
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.playing,
      );
    },
  );

  test('transition playing → paused : togglePlayPause met en pause', () async {
    final h = await _playingHarness();
    final notifier = h.container.read(playerControllerProvider.notifier);

    await notifier.togglePlayPause();
    await _settle();
    expect(h.engine.pauseCalls, 1);

    h.engine.emitPlaying(false);
    await _settle();
    expect(
      h.container.read(playerControllerProvider).status,
      PlayerStatus.paused,
    );
  });

  test(
    'transition paused → playing : togglePlayPause reprend la lecture',
    () async {
      final h = await _playingHarness();
      final notifier = h.container.read(playerControllerProvider.notifier);

      await notifier.togglePlayPause();
      h.engine.emitPlaying(false);
      await _settle();
      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.paused,
      );

      await notifier.togglePlayPause();
      await _settle();
      expect(h.engine.playCalls, 2, reason: 'la reprise rappelle play');

      h.engine.emitPlaying(true);
      await _settle();
      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.playing,
      );
    },
  );

  test(
    'transition playing → completed : le moteur publie la fin de piste',
    () async {
      final h = await _playingHarness();

      h.engine.emitProcessingState(PlaybackProcessingState.completed);
      h.engine.emitPlaying(false);
      await _settle();

      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.completed,
      );
    },
  );

  test(
    'transition → failed (erreur moteur) : PlaybackFailure typé, état failed',
    () async {
      final h = await _playingHarness();
      const failure = PlaybackFailure(PlaybackFailureReason.decode);

      h.engine.emitError(failure);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.status, PlayerStatus.failed);
      expect(
        state.failure,
        failure,
        reason: 'l’échec du moteur est porté tel quel',
      );
    },
  );

  test(
    'retry après échec moteur : reprend à la position connue, jamais à zéro',
    () async {
      final h = await _playingHarness();
      const at = Duration(seconds: 42);
      h.engine.emitPosition(at);
      await _settle();

      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.decode));
      await _settle();

      final failed = h.container.read(playerControllerProvider);
      expect(failed.status, PlayerStatus.failed);
      expect(
        failed.position,
        at,
        reason: 'la dernière position connue survit à l’échec',
      );

      await h.container.read(playerControllerProvider.notifier).retry();
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(
        h.resolver,
        isA<FakeStreamResolver>(),
        reason: 'précondition : résolveur factice',
      );
      expect(
        (h.resolver as FakeStreamResolver).resolved,
        hasLength(2),
        reason: 'le flux est résolu à nouveau (URL potentiellement expirée)',
      );
      expect(h.engine.opened, hasLength(2), reason: 'réouverture du flux');
      expect(
        h.engine.seeks,
        contains(at),
        reason: 'le moteur est repositionné à la position de l’échec',
      );
      expect(
        state.position,
        at,
        reason: 'l’état affiche la position de reprise pendant le chargement',
      );
      expect(
        state.status,
        isNot(PlayerStatus.failed),
        reason: 'le retry relance la séquence, l’échec ne latched plus',
      );
    },
  );

  test(
    'retry après échec moteur : la file et l’index courant sont conservés',
    () async {
      final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_song, _songB], startIndex: 1);
      await _settle();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.decode));
      await _settle();

      await notifier.retry();
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.queue, [
        _song,
        _songB,
      ], reason: 'le retry ne réduit pas la file à un seul morceau');
      expect(state.currentIndex, 1, reason: 'l’index courant est conservé');
    },
  );

  test(
    'auto-reprise sur échec transitoire : jamais de failed, relance bornée',
    () async {
      final h = await _playingHarness();
      const at = Duration(seconds: 42);
      h.engine.emitPosition(at);
      await _settle();

      // mpv n'arrive pas à ouvrir le flux (coupure réseau) : premier échec.
      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      // La reprise s'exécute (async, Duration.zero) : simuler sa réussite
      // (ready + playing) pour que le contrôleur marque le cycle comme fini.
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      var state = h.container.read(playerControllerProvider);
      expect(
        state.status,
        isNot(PlayerStatus.failed),
        reason: 'un échec transitoire ne s’affiche pas, la reprise part',
      );
      expect(
        state.failure,
        isNull,
        reason: 'aucun message d’échec n’est publié pendant la reprise',
      );
      expect(
        h.engine.opened,
        hasLength(2),
        reason: 'la séquence est relancée (ouverture initiale + reprise)',
      );
      expect(
        h.engine.seeks,
        contains(at),
        reason: 'la reprise repart à la position de l’échec, jamais à zéro',
      );

      // L’échec persiste : deuxième (et dernière) reprise automatique.
      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();
      state = h.container.read(playerControllerProvider);
      expect(
        state.status,
        isNot(PlayerStatus.failed),
        reason: 'la deuxième relance part encore sans afficher l’échec',
      );
      expect(h.engine.opened, hasLength(3), reason: 'deuxième relance');

      // Budget épuisé : l’échec devient visible, la reprise manuelle reste.
      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      state = h.container.read(playerControllerProvider);
      expect(
        state.status,
        PlayerStatus.failed,
        reason:
            'après le budget, l’échec est publié (jamais de boucle '
            'infinie)',
      );
      expect(
        state.failure,
        const PlaybackFailure(PlaybackFailureReason.unknown),
      );
    },
  );

  test(
    'auto-reprise : coupure réseau à la résolution, reprise sans erreur',
    () async {
      var attempts = 0;
      final h = _harness(
        resolver: FakeStreamResolver((_) {
          attempts++;
          // Première résolution (lecture initiale) et troisième (deuxième
          // reprise) passent ; la reprise intermédiaire tombe sur la
          // coupure réseau.
          if (attempts == 2) {
            return const Err<MediaStream, Failure>(NoConnectionFailure());
          }
          return const Ok<MediaStream, Failure>(kFakeStream);
        }),
      );
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.playSong(_song);
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));

      // La reprise auto peut necessiter plusieurs cycles (retry 1 echoue au
      // resolver, retry 2 reussit) : on boucle jusqu'a succes ou echec final.
      for (var i = 0; i < 5; i++) {
        await _settle();
        final state = h.container.read(playerControllerProvider);
        if (state.status == PlayerStatus.failed) break;
        if (attempts >= 3) break;
        // Simuler la fin de la reprise en cours (ready + playing).
        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        h.engine.emitPlaying(true);
      }

      final state = h.container.read(playerControllerProvider);
      expect(
        state.status,
        isNot(PlayerStatus.failed),
        reason: 'echec reseau de resolution = transitoire : pas d\'erreur affichee, la reprise continue',
      );
      expect(
        attempts,
        greaterThanOrEqualTo(3),
        reason: 'la reprise a rÃ©essayÃ© apres la coupure reseau',
      );
      expect(h.engine.opened, hasLength(2), reason: 'flux rouvert au bout');
    },
  );

  test(
    'auto-reprise : le budget se renouvelle quand la lecture reprend',
    () async {
      final h = await _playingHarness();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      // Budget épuisé : deux reprises auto (3 échecs = 2 absorbés, 3e publié).
      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      // 3e échec -> budget épuisé, échec publié.
      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.failed,
        reason: 'précondition : budget épuisé (2 reprises max)',
      );

      // Une reprise manuelle remet le compteur à zéro (volonté
      // utilisateur) : le prochain échec est de nouveau absorbé.
      final openedBefore = h.engine.opened.length;
      await h.container.read(playerControllerProvider.notifier).retry();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();
      expect(
        h.container.read(playerControllerProvider).status,
        isNot(PlayerStatus.failed),
        reason: 'budget renouvelé : un échec après reprise est absorbé',
      );
      expect(
        h.engine.opened.length,
        openedBefore + 2,
        reason: 'la relance manuelle + la reprise auto ont rouvert le flux',
      );

      // Mais le budget reste borné : deux reprises max, puis échec.
      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      h.engine.emitPlaying(true);
      await _settle();

      // 3e après renouvellement -> budget épuisé, échec publié.
      h.engine.emitError(const PlaybackFailure(PlaybackFailureReason.unknown));
      await _settle();
      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.failed,
        reason:
            'après renouvellement, le budget épuisé réaffiche l\'échec '
            '(jamais de boucle infinie)',
      );
    },
  );

  test(
    'transition → failed (résolution en échec) : échec typé, rien d’inventé',
    () async {
      const failure = StreamFailure(StreamFailureReason.expired);
      final h = _harness(
        resolver: FakeStreamResolver(
          (_) => const Err<MediaStream, Failure>(failure),
        ),
      );

      await h.container.read(playerControllerProvider.notifier).playSong(_song);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.status, PlayerStatus.failed);
      expect(
        state.failure,
        failure,
        reason: 'l’échec de résolution devient un état typé',
      );
      expect(
        h.engine.opened,
        isEmpty,
        reason: 'rien n’est ouvert sans flux résolu',
      );
      expect(h.engine.playCalls, 0);
    },
  );

  test('seekTo délègue au moteur, position publiée répercutée', () async {
    final h = await _playingHarness();
    final notifier = h.container.read(playerControllerProvider.notifier);

    await notifier.seekTo(const Duration(seconds: 90));
    await _settle();

    expect(h.engine.seeks, [const Duration(seconds: 90)]);
    expect(
      h.container.read(playerControllerProvider).position,
      const Duration(seconds: 90),
    );
  });

  test('togglePlayPause sans morceau : neutre, aucun appel moteur', () async {
    final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));

    await h.container.read(playerControllerProvider.notifier).togglePlayPause();
    await _settle();

    expect(h.engine.playCalls, 0);
    expect(h.engine.pauseCalls, 0);
    expect(
      h.container.read(playerControllerProvider).status,
      PlayerStatus.idle,
    );
  });

  test(
    'course entre deux playSong : seule la dernière résolution s’applique',
    () async {
      final first = _pendingResolver();
      final second = _pendingResolver();
      final engine = FakePlaybackEngine();
      final container = ProviderContainer(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          // Deux résolveurs : le premier appel reste en vol, le second répond.
          streamResolverProvider.overrideWithValue(
            _FirstThen(second.resolver, first.resolver),
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(playerControllerProvider.notifier);

      const other = Song(id: 'OTHER', title: 'Autre', artists: ['X']);
      final a = notifier.playSong(_song);
      final b = notifier.playSong(other);
      first.resolver.completeOk(kFakeStream); // réponse périmée : ignorée
      second.resolver.completeOk(kFakeStream);
      await Future.wait([a, b]);
      await _settle();

      expect(engine.opened, [
        kFakeStream,
      ], reason: 'une seule ouverture, la plus récente');
      expect(container.read(playerControllerProvider).song, other);
    },
  );

  test('position publiée par le moteur alimente l’état', () async {
    final h = await _playingHarness();

    h.engine.emitPosition(const Duration(seconds: 42));
    await _settle();

    expect(
      h.container.read(playerControllerProvider).position,
      const Duration(seconds: 42),
    );
  });

  test('durée publiée par le moteur alimente l’état', () async {
    final h = await _playingHarness();

    h.engine.emitDuration(const Duration(seconds: 286));
    await _settle();

    expect(
      h.container.read(playerControllerProvider).duration,
      const Duration(seconds: 286),
    );
  });

  test('dispose du conteneur libère le moteur', () async {
    final h = await _playingHarness();

    h.container.dispose();
    expect(h.engine.disposeCalls, 1);
  });

  test(
    'PlayerState : égalité de valeur (deux états identiques sont égaux)',
    () {
      const a = PlayerState(
        song: _song,
        status: PlayerStatus.playing,
        position: Duration(seconds: 10),
        duration: Duration(seconds: 286),
      );
      const b = PlayerState(
        song: _song,
        status: PlayerStatus.playing,
        position: Duration(seconds: 10),
        duration: Duration(seconds: 286),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(const PlayerState(song: _song, status: PlayerStatus.paused)),
      );
    },
  );

  test(
    'intention pause : exception moteur → failed typé, rien propagé',
    () async {
      final h = await _playingHarness();
      h.engine.throwOnPause = StateError('moteur démonté');

      await h.container
          .read(playerControllerProvider.notifier)
          .togglePlayPause();
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(
        state.status,
        PlayerStatus.failed,
        reason:
            'une intention qui échoue devient un état failed typé, jamais '
            'une exception propagée au-delà du contrôleur',
      );
      expect(
        state.failure,
        const PlaybackFailure(PlaybackFailureReason.unknown),
        reason: 'objet non-[Failure] → échec de lecture non classé',
      );
    },
  );

  test(
    'intention lecture : exception moteur → failed typé, rien propagé',
    () async {
      final h = await _playingHarness();
      final notifier = h.container.read(playerControllerProvider.notifier);

      await notifier.togglePlayPause();
      h.engine.emitPlaying(false);
      await _settle();
      expect(
        h.container.read(playerControllerProvider).status,
        PlayerStatus.paused,
      );

      h.engine.throwOnPlay = StateError('moteur démonté');
      await notifier.togglePlayPause();
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.status, PlayerStatus.failed);
      expect(
        state.failure,
        const PlaybackFailure(PlaybackFailureReason.unknown),
        reason:
            'la reprise qui échoue devient un échec typé, pas un crash async',
      );
    },
  );

  test('seekTo : exception moteur → failed typé, rien propagé', () async {
    final h = await _playingHarness();
    h.engine.throwOnSeek = StateError('moteur démonté');

    await h.container
        .read(playerControllerProvider.notifier)
        .seekTo(const Duration(seconds: 90));
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.status, PlayerStatus.failed);
    expect(
      state.failure,
      const PlaybackFailure(PlaybackFailureReason.unknown),
      reason: 'un seek qui rejette devient un échec typé, pas un crash async',
    );
  });

  test('changement de piste en échec : piste précédente silencieuse, failed typé, position zéro', () async {
    final h = _harness(
      resolver: FakeStreamResolver(
        (song) => song.id == _songB.id
            ? const Err<MediaStream, Failure>(
                StreamFailure(StreamFailureReason.expired),
              )
            : const Ok<MediaStream, Failure>(kFakeStream),
      ),
    );
    final notifier = h.container.read(playerControllerProvider.notifier);

    await notifier.playSong(_song);
    h.engine.emitProcessingState(PlaybackProcessingState.ready);
    h.engine.emitPlaying(true);
    h.engine.emitPosition(const Duration(seconds: 120));
    await _settle();
    expect(
      h.container.read(playerControllerProvider).status,
      PlayerStatus.playing,
      reason: 'précondition : A joue et avance',
    );

    // Le lien de B est expiré : la résolution de B échoue.
    await notifier.playSong(_songB);
    await _settle();

    expect(
      h.engine.pauseCalls,
      1,
      reason:
          'A est silenciée dès la bascule de piste : aucun audio stale '
          'ne continue sous le titre de B',
    );
    expect(h.engine.isAudible, isFalse, reason: 'aucun média audible en échec');

    var state = h.container.read(playerControllerProvider);
    expect(state.status, PlayerStatus.failed);
    expect(
      state.failure,
      const StreamFailure(StreamFailureReason.expired),
      reason: 'l’échec de résolution de B est porté tel quel',
    );
    expect(state.song, _songB);
    expect(
      state.position,
      Duration.zero,
      reason: 'la position résiduelle de A ne s’affiche pas sous B',
    );

    // Événements tardifs de la piste A (audio stale) : aucun droit sur l’état.
    h.engine.emitPosition(const Duration(seconds: 150));
    h.engine.emitDuration(const Duration(minutes: 5));
    h.engine.emitPlaying(true);
    h.engine.emitProcessingState(PlaybackProcessingState.ready);
    await _settle();

    state = h.container.read(playerControllerProvider);
    expect(state.status, PlayerStatus.failed, reason: 'failed tenu malgré A');
    expect(state.position, Duration.zero);
    expect(state.duration, isNull, reason: 'aucune durée héritée de A');
    expect(state.song, _songB);
  });

  test('changement de piste : les événements tardifs de la piste supplantée n’altèrent pas la nouvelle', () async {
    final pendingB = _PendingFor(_songB);
    final engine = FakePlaybackEngine();
    final container = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine),
        streamResolverProvider.overrideWithValue(pendingB),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(playerControllerProvider.notifier);

    await notifier.playSong(_song);
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    engine.emitPosition(const Duration(seconds: 120));
    await _settle();
    expect(
      container.read(playerControllerProvider).position,
      const Duration(seconds: 120),
      reason: 'précondition : A joue à 2:00',
    );

    final flight = notifier.playSong(_songB);
    await _settle();
    expect(
      container.read(playerControllerProvider).status,
      PlayerStatus.loading,
    );

    // Événements tardifs de A, pendant la résolution (réseau) de B.
    engine.emitPosition(const Duration(seconds: 150));
    engine.emitDuration(const Duration(minutes: 5));
    engine.emitPlaying(true);
    engine.emitProcessingState(PlaybackProcessingState.ready);
    await _settle();

    var state = container.read(playerControllerProvider);
    expect(
      state.status,
      PlayerStatus.loading,
      reason: 'la piste supplantée ne détourne pas le statut de B',
    );
    expect(
      state.position,
      Duration.zero,
      reason: 'la position de A ne s’applique pas sous le titre de B',
    );
    expect(
      state.duration,
      isNull,
      reason: 'la durée de A ne s’applique pas à B',
    );
    expect(state.song, _songB);

    // B se résout enfin : ouverture, lecture, événements de B appliqués.
    pendingB.completeOk(kFakeStream);
    await flight;
    await _settle();
    expect(engine.opened, hasLength(2), reason: 'A puis B ouvertes');

    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    engine.emitPosition(const Duration(seconds: 5));
    engine.emitDuration(const Duration(seconds: 200));
    await _settle();

    state = container.read(playerControllerProvider);
    expect(state.status, PlayerStatus.playing);
    expect(state.position, const Duration(seconds: 5));
    expect(state.duration, const Duration(seconds: 200));
    expect(state.song, _songB);
  });

  test('toggleMute : coupe puis rétablit — état et moteur alignés', () async {
    final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
    final notifier = h.container.read(playerControllerProvider.notifier);

    // Défaut : le son passe, aucune commande envoyée au moteur.
    expect(
      h.container.read(playerControllerProvider).muted,
      isFalse,
      reason: 'par défaut le son est rétabli (muted = faux)',
    );
    expect(h.engine.mutedCalls, isEmpty);

    await notifier.toggleMute();
    expect(h.container.read(playerControllerProvider).muted, isTrue);
    expect(h.engine.mutedCalls, [
      true,
    ], reason: 'le moteur reçoit bien la coupure (setMuted)');

    await notifier.toggleMute();
    expect(h.container.read(playerControllerProvider).muted, isFalse);
    expect(h.engine.mutedCalls, [true, false]);
  });

  group('restoreFromCheckpoint (spec D5-2 : relancement simple, en pause)', () {
    const kCheckpoint = PlaybackCheckpoint(
      queue: [_song, _songB],
      currentIndex: 1,
      position: Duration(seconds: 42),
      repeatMode: RepeatMode.all,
      shuffle: true,
      updatedAt: 1730000000000,
    );

    test('reconstruit la file, l\'index et la position, SANS play()', () async {
      final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
      final notifier = h.container.read(playerControllerProvider.notifier);

      await notifier.restoreFromCheckpoint(kCheckpoint);
      // Le moteur confirme la fin de chargement — sans jamais avoir joué.
      h.engine.emitProcessingState(PlaybackProcessingState.ready);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.queue, [_song, _songB]);
      expect(state.currentIndex, 1);
      expect(state.song, _songB, reason: 'la piste courante est index 1');
      expect(
        state.status,
        PlayerStatus.paused,
        reason: 'D5-2 : jamais de lecture automatique au montage',
      );
      expect(state.position, const Duration(seconds: 42));
      expect(
        state.repeatMode,
        RepeatMode.all,
        reason: 'D5 : les modes du checkpoint sont restaurés',
      );
      expect(state.shuffle, isTrue, reason: 'D5 : idem pour le mélange');
      expect(
        h.engine.playCalls,
        0,
        reason: 'aucun play() à la restauration — le moteur reste silencieux',
      );
      expect(h.engine.pauseCalls, 0, reason: 'inutile de pauser : jamais joué');
      expect(h.engine.opened, [
        kFakeStream,
      ], reason: 'la piste courante est bien ouverte (prête à jouer)');
      expect(
        h.engine.seeks,
        [
          const Duration(seconds: 42),
          // Ré-appliqué à `ready` : le vrai moteur ignore le seek envoyé
          // pendant le chargement (constat émulateur, plan T10) — la
          // position de reprise doit donc revenir une seconde fois.
          const Duration(seconds: 42),
        ],
        reason: 'la position de reprise est demandée au moteur, prête comprise',
      );
    });

    test(
      'un checkpoint à file vide ne fait rien (aucun appel moteur)',
      () async {
        final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
        final notifier = h.container.read(playerControllerProvider.notifier);
        const empty = PlaybackCheckpoint(
          queue: [],
          currentIndex: 0,
          position: Duration.zero,
          repeatMode: RepeatMode.off,
          shuffle: false,
          updatedAt: 1,
        );

        await notifier.restoreFromCheckpoint(empty);
        await _settle();

        expect(h.engine.opened, isEmpty, reason: 'rien à ouvrir, rien à jouer');
        expect(h.engine.playCalls, 0);
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.idle,
          reason: 'l\'état reste vierge : jamais de contenu fabriqué',
        );
      },
    );

    test(
      'un index hors bornes est borné à la file (pas d\'invention)',
      () async {
        final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
        final notifier = h.container.read(playerControllerProvider.notifier);
        const outOfRange = PlaybackCheckpoint(
          queue: [_song, _songB],
          currentIndex: 99,
          position: Duration.zero,
          repeatMode: RepeatMode.off,
          shuffle: false,
          updatedAt: 1,
        );

        await notifier.restoreFromCheckpoint(outOfRange);
        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        await _settle();

        final state = h.container.read(playerControllerProvider);
        expect(state.currentIndex, 1, reason: 'borné au dernier index');
        expect(state.song, _songB);
        expect(state.status, PlayerStatus.paused);
      },
    );
  });

  group('restoreFromCheckpointIfIdle (spec D5-2/D10 : un seul chemin)', () {
    const kCheckpoint = PlaybackCheckpoint(
      queue: [_song, _songB],
      currentIndex: 1,
      position: Duration(seconds: 42),
      repeatMode: RepeatMode.off,
      shuffle: false,
      updatedAt: 1730000000000,
    );

    test('null, ou file déjà chargée : JAMAIS de restauration (D10)', () async {
      final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
      final notifier = h.container.read(playerControllerProvider.notifier);

      await notifier.restoreFromCheckpointIfIdle(null);
      expect(
        h.engine.opened,
        isEmpty,
        reason: 'pas de checkpoint, rien à faire',
      );

      // Lecture en cours (cas D10 : l'UI relancée partage le conteneur du
      // service) : la restauration ne doit jamais la déranger.
      await notifier.playSong(_song);
      h.engine
        ..emitProcessingState(PlaybackProcessingState.ready)
        ..emitPlaying(true);
      await _settle();
      final openedBefore = h.engine.opened.length;
      final positionBefore = h.container
          .read(playerControllerProvider)
          .position;

      await notifier.restoreFromCheckpointIfIdle(kCheckpoint);
      await _settle();

      expect(
        h.engine.opened.length,
        openedBefore,
        reason:
            'D10 : UNE SEULE open(), la lecture en cours n\'est pas réouverte',
      );
      expect(h.engine.playCalls, 1, reason: 'aucun play() supplémentaire');
      expect(
        h.container.read(playerControllerProvider).song,
        _song,
        reason: 'le morceau en cours reste le morceau en cours',
      );
      expect(
        h.container.read(playerControllerProvider).position,
        positionBefore,
        reason: 'position conservée',
      );
    });

    test(
      'appels concurrents (montage + réveil) : une seule reconstruction',
      () async {
        final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
        final notifier = h.container.read(playerControllerProvider.notifier);

        // Le montage de l'app relit le checkpoint au moment exact où le
        // bouton casque arrive au handler : les deux voient la file vide.
        final mount = notifier.restoreFromCheckpointIfIdle(kCheckpoint);
        final wake = notifier.restoreFromCheckpointIfIdle(kCheckpoint);
        await Future.wait([mount, wake]);
        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        await _settle();

        expect(h.engine.opened, [
          kFakeStream,
        ], reason: 'montage + réveil partagent la MÊME opération, une open()');
        final state = h.container.read(playerControllerProvider);
        expect(state.queue, [_song, _songB]);
        expect(state.currentIndex, 1);
        expect(state.status, PlayerStatus.paused);
      },
    );

    test(
      'le gate se libère : un appel suivant traite bien son checkpoint',
      () async {
        final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
        final notifier = h.container.read(playerControllerProvider.notifier);

        await notifier.restoreFromCheckpointIfIdle(null);
        await notifier.restoreFromCheckpointIfIdle(kCheckpoint);
        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        await _settle();

        expect(h.engine.opened, [kFakeStream]);
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.paused,
        );
      },
    );
  });

  group('seek de reprise ré-appliqué à ready (spec D5-2, constat T10)', () {
    // Le vrai moteur (media_kit) ignore ou écrase le seek envoyé pendant le
    // chargement du flux : vérifié sur émulateur (plan T10), la lecture
    // repartait de zéro malgré le seek demandé. Le contrat ré-applique donc
    // la position de reprise dès que le moteur publie `ready`.
    const kCheckpoint = PlaybackCheckpoint(
      queue: [_song, _songB],
      currentIndex: 1,
      position: Duration(seconds: 42),
      repeatMode: RepeatMode.off,
      shuffle: false,
      updatedAt: 1730000000000,
    );

    test(
      'restauration : le seek revient quand le moteur publie ready',
      () async {
        final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
        final notifier = h.container.read(playerControllerProvider.notifier);

        await notifier.restoreFromCheckpoint(kCheckpoint);
        expect(h.engine.seeks, [const Duration(seconds: 42)]);

        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        await _settle();

        expect(h.engine.seeks, [
          const Duration(seconds: 42),
          const Duration(seconds: 42),
        ], reason: 'le moteur prêt reçoit la position de reprise une 2e fois');
        expect(
          h.container.read(playerControllerProvider).status,
          PlayerStatus.paused,
          reason: 'la ré-application du seek ne joue jamais',
        );
        expect(h.engine.playCalls, 0);
      },
    );

    test(
      'lecture normale : aucun seek ré-appliqué (pas de position en attente)',
      () async {
        final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
        final notifier = h.container.read(playerControllerProvider.notifier);

        await notifier.playSong(_song);
        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        await _settle();

        expect(h.engine.seeks, isEmpty);
      },
    );

    test(
      'une commande utilisateur pendant le chargement annule la ré-application',
      () async {
        final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
        final notifier = h.container.read(playerControllerProvider.notifier);

        await notifier.restoreFromCheckpoint(kCheckpoint);
        // L'utilisateur choisit un autre morceau avant la fin du chargement :
        // la position périmée ne doit jamais être ré-appliquée à la piste
        // qui la remplace.
        await notifier.playSong(_songB);
        h.engine.emitProcessingState(PlaybackProcessingState.ready);
        await _settle();

        expect(h.engine.seeks, [const Duration(seconds: 42)]);
      },
    );
  });
}

/// Résolveur dont la réponse est tenue par le test ([completeOk]).
class _PendingResolver implements StreamResolver {
  final _completer = Completer<Result<MediaStream, Failure>>();

  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) => _completer.future;

  void completeOk(MediaStream stream) =>
      _completer.complete(Ok<MediaStream, Failure>(stream));
}

({_PendingResolver resolver}) _pendingResolver() =>
    (resolver: _PendingResolver());

/// Deux résolveurs en chaîne : le premier appel obtient [first], les suivants
/// [then] — pour rejouer une course entre deux morceaux.
class _FirstThen implements StreamResolver {
  _FirstThen(this.first, this.then);

  final StreamResolver first;
  final StreamResolver then;
  var _calls = 0;

  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) =>
      _calls++ == 0 ? first.resolve(song) : then.resolve(song);
}

/// Résolveur différé pour une seule cible : la résolution de [target] reste
/// en vol jusqu'à [completeOk] (réseau lent simulé), tous les autres
/// morceaux sont résolus immédiatement avec [kFakeStream].
class _PendingFor implements StreamResolver {
  _PendingFor(this.target);

  final Song target;
  final _completer = Completer<Result<MediaStream, Failure>>();

  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) =>
      song.id == target.id
      ? _completer.future
      : Future<Result<MediaStream, Failure>>.value(
          const Ok<MediaStream, Failure>(kFakeStream),
        );

  /// Libère la résolution en cours avec un succès.
  void completeOk(MediaStream stream) =>
      _completer.complete(Ok<MediaStream, Failure>(stream));
}

/// Harnais « déjà en lecture » : playSong + ready + playing publiés.
Future<
  ({
    ProviderContainer container,
    FakePlaybackEngine engine,
    StreamResolver resolver,
  })
>
_playingHarness() async {
  final h = _harness(resolver: FakeStreamResolver.resolving(kFakeStream));
  await h.container.read(playerControllerProvider.notifier).playSong(_song);
  h.engine.emitProcessingState(PlaybackProcessingState.ready);
  h.engine.emitPlaying(true);
  await _settle();
  expect(
    h.container.read(playerControllerProvider).status,
    PlayerStatus.playing,
    reason: 'précondition : la lecture est bien lancée',
  );
  return h;
}
