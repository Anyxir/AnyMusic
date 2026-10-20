// File d'attente, répétition, aléatoire et avance automatique (Phase D,
// tâche 3 — spec §8.2) : chaque opération de file, chaque transition de
// `repeatMode` pour `next()`/`previous()`, la détermination de l'ordre
// aléatoire sous graine injectée, l'avance à la fin de piste (`completed`)
// et la tenue de l'état en cas d'échec. Montage headless : faux moteur
// `implements PlaybackEngine`, faux résolveur, aucun media_kit, aucun réseau.
import 'dart:math';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_playback_engine.dart';

const Song _a = Song(id: 'AAA', title: 'Skyfall', artists: ['Adele']);
const Song _b = Song(id: 'BBB', title: 'Set Fire', artists: ['Adele']);
const Song _c = Song(id: 'CCC', title: 'Rolling', artists: ['Adele']);
const Song _d = Song(id: 'DDD', title: 'Hello', artists: ['Adele']);

/// Harnais file d'attente : moteur + résolveur surchargés, source
/// aléatoire surchargeable par une graine fixe (aucun `Random()` nu).
({
  ProviderContainer container,
  FakePlaybackEngine engine,
  FakeStreamResolver resolver,
})
_harness({
  Random? random,
  Result<MediaStream, Failure> Function(Song song)? resolve,
}) {
  final engine = FakePlaybackEngine();
  final resolver = resolve == null
      ? FakeStreamResolver.resolving(kFakeStream)
      : FakeStreamResolver(resolve);
  final container = ProviderContainer(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
      if (random != null) shuffleRandomProvider.overrideWithValue(random),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, engine: engine, resolver: resolver);
}

/// Laisse les événements de flux (broadcast) et les micro-tâches être livrés.
Future<void> _settle() => pumpEventQueue();

/// Publie la confirmation moteur (prêt + lecture) pour l'état « en lecture ».
void _confirmPlaying(FakePlaybackEngine engine) {
  engine.emitProcessingState(PlaybackProcessingState.ready);
  engine.emitPlaying(true);
}

void main() {
  // ------------------------------------------------------------------ setQueue
  test(
    'setQueue : la file remplace l’ancienne et démarre à startIndex',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);

      await notifier.setQueue([_a, _b, _c], startIndex: 1);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.queue, [
        _a,
        _b,
        _c,
      ], reason: 'la file publiée est la nouvelle');
      expect(
        state.currentIndex,
        1,
        reason: 'startIndex devient l’index courant',
      );
      expect(state.song, _b, reason: 'c’est la piste startIndex qui joue');
      expect(h.resolver.resolved, [
        _b,
      ], reason: 'résolution de la piste demandée');
      expect(h.engine.opened, [kFakeStream], reason: 'ouverture sur le moteur');
      expect(state.status, PlayerStatus.playing);
    },
  );

  test(
    'setQueue avec startIndex hors bornes : index borné, jamais invalide',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);

      await notifier.setQueue([_a, _b, _c], startIndex: 99);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.currentIndex, 2, reason: 'borné au dernier index');
      expect(state.song, _c);
      expect(h.resolver.resolved, [
        _c,
      ], reason: 'la piste bornée est bien résolue');
    },
  );

  test(
    'setQueue vide : file vidée, lecture en cours intacte, aucun appel moteur',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b]);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();
      final before = h.container.read(playerControllerProvider);
      final opened = h.engine.opened.length;
      final playCalls = h.engine.playCalls;

      await notifier.setQueue(const []);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.queue, isEmpty, reason: 'la file est vidée');
      expect(state.currentIndex, isNull, reason: 'aucun index sans file');
      expect(
        state.song,
        _a,
        reason: 'aucun contenu inventé : la lecture continue',
      );
      expect(state.status, before.status, reason: 'statut inchangé');
      expect(state.position, before.position, reason: 'position inchangée');
      expect(h.engine.opened, hasLength(opened), reason: 'aucune ouverture');
      expect(h.engine.playCalls, playCalls, reason: 'aucun appel de lecture');
    },
  );

  // ----------------------------------------------------------------- playNext
  test(
    'playNext : insertion après le courant, index inchangé, aucune lecture',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b, _c], startIndex: 0);
      await _settle();
      final resolved = h.resolver.resolved.length;

      notifier.playNext(_d);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.queue, [
        _a,
        _d,
        _b,
        _c,
      ], reason: 'insérée juste après le courant');
      expect(state.currentIndex, 0, reason: 'le courant reste à son index');
      expect(state.song, _a, reason: 'la lecture en cours n’est pas perturbée');
      expect(
        h.resolver.resolved,
        hasLength(resolved),
        reason: 'aucune résolution',
      );
      expect(h.engine.opened, hasLength(1), reason: 'aucune ouverture');
    },
  );

  test('playNext hors lecture : piste en file sans lecture, honnête', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);

    notifier.playNext(_d);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.queue, [_d], reason: 'la piste est en file');
    expect(
      state.currentIndex,
      isNull,
      reason: 'aucun morceau courant dans la file',
    );
    expect(
      state.song,
      isNull,
      reason: 'rien ne joue : playNext ne démarre pas la lecture',
    );
    expect(state.status, PlayerStatus.idle);
    expect(h.resolver.resolved, isEmpty, reason: 'aucune résolution');
    expect(h.engine.opened, isEmpty, reason: 'aucune ouverture');
  });

  // ----------------------------------------------------------- removeFromQueue
  test(
    'removeFromQueue avant le courant : index décrémenté, lecture intacte',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b, _c], startIndex: 1);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();
      final resolved = h.resolver.resolved.length;

      await notifier.removeFromQueue(0);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.queue, [_b, _c]);
      expect(state.currentIndex, 0, reason: 'le courant a suivi le décalage');
      expect(state.song, _b, reason: 'la piste courante continue');
      expect(state.status, PlayerStatus.playing);
      expect(
        h.resolver.resolved,
        hasLength(resolved),
        reason: 'aucune résolution',
      );
    },
  );

  test('removeFromQueue après le courant : aucun décalage', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b, _c]);
    await _settle();

    await notifier.removeFromQueue(2);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.queue, [_a, _b]);
    expect(state.currentIndex, 0);
    expect(state.song, _a);
  });

  test(
    'removeFromQueue hors bornes : no-op total, état strictement identique',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b]);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();
      final before = h.container.read(playerControllerProvider);

      await notifier.removeFromQueue(5);
      await notifier.removeFromQueue(-1);
      await _settle();

      expect(
        h.container.read(playerControllerProvider),
        before,
        reason: 'un index invalide ne corrompt ni file, ni piste, ni position',
      );
      expect(
        h.resolver.resolved,
        hasLength(1),
        reason: 'aucune résolution lancée',
      );
    },
  );

  test('removeFromQueue de la piste courante (milieu) : avance sur celle qui la remplace', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b, _c], startIndex: 1);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    await notifier.removeFromQueue(1);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.queue, [_a, _c], reason: 'B quitte la file');
    expect(state.song, _c, reason: 'C, qui prend sa place, joue à présent');
    expect(state.currentIndex, 1, reason: 'index de la piste qui remplace');
    expect(state.position, Duration.zero, reason: 'position remise à zéro');
    expect(h.resolver.resolved, [_b, _c], reason: 'la remplaçante est résolue');
  });

  test(
    'removeFromQueue de l’unique piste : arrêt honnête, file vidée, état idle',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a]);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();
      expect(h.engine.isAudible, isTrue, reason: 'précondition : A joue');

      await notifier.removeFromQueue(0);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(
        h.engine.isAudible,
        isFalse,
        reason: 'la piste retirée ne doit plus sonner',
      );
      expect(state.song, isNull, reason: 'aucun morceau retenu');
      expect(state.queue, isEmpty);
      expect(state.currentIndex, isNull);
      expect(state.status, PlayerStatus.idle);
      expect(state.position, Duration.zero);

      // Événements tardifs de la piste retirée : aucun droit sur l’état.
      h.engine.emitPosition(const Duration(seconds: 120));
      await _settle();
      expect(
        h.container.read(playerControllerProvider).position,
        Duration.zero,
        reason: 'la piste supprimée ne publie plus rien',
      );
    },
  );

  test('removeFromQueue de la dernière piste jouée (file conservée) : arrêt, file restante', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b], startIndex: 1);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    await notifier.removeFromQueue(1);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(
      state.song,
      isNull,
      reason: 'pas de piste suivante : on n’invente rien',
    );
    expect(state.queue, [_a], reason: 'les autres pistes restent en file');
    expect(state.currentIndex, isNull);
    expect(state.status, PlayerStatus.idle);
    expect(h.engine.isAudible, isFalse, reason: 'silence demandé au moteur');
  });

  // ------------------------------------------------------------------- playAt
  test('playAt : ouvre la piste demandée, index courant mis à jour', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b, _c]);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    await notifier.playAt(2);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.song, _c);
    expect(state.currentIndex, 2);
    expect(state.queue, [_a, _b, _c], reason: 'la file n’est pas modifiée');
    expect(h.resolver.resolved, [
      _a,
      _c,
    ], reason: 'chemin résolution→ouverture→lecture');
    expect(h.engine.opened, hasLength(2));
    expect(
      state.position,
      Duration.zero,
      reason: 'une nouvelle piste repart de zéro',
    );
  });

  test('playAt hors bornes : no-op, état strictement identique', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b]);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();
    final before = h.container.read(playerControllerProvider);

    await notifier.playAt(9);
    await notifier.playAt(-1);
    await _settle();

    expect(h.container.read(playerControllerProvider), before);
    expect(
      h.resolver.resolved,
      hasLength(1),
      reason: 'aucune résolution lancée',
    );
  });

  test('playAt en échec de résolution : échec typé, file et index intacts, position zéro', () async {
    final h = _harness(
      resolve: (song) => song.id == _b.id
          ? const Err<MediaStream, Failure>(
              StreamFailure(StreamFailureReason.expired),
            )
          : const Ok<MediaStream, Failure>(kFakeStream),
    );
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b]);
    await _settle();
    _confirmPlaying(h.engine);
    h.engine.emitPosition(const Duration(seconds: 120));
    await _settle();

    await notifier.playAt(1);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(
      state.status,
      PlayerStatus.failed,
      reason: 'échec typé, jamais propage',
    );
    expect(
      state.failure,
      const StreamFailure(StreamFailureReason.expired),
      reason: 'le motif typé est porté tel quel',
    );
    expect(state.song, _b, reason: 'la piste visée reste identifiée');
    expect(state.queue, [_a, _b], reason: 'la file n’est pas corrompue');
    expect(state.currentIndex, 1, reason: 'l’index visé est cohérent');
    expect(
      state.position,
      Duration.zero,
      reason: 'pas de position héritée de l’ancienne piste',
    );
    expect(h.engine.isAudible, isFalse, reason: 'aucun média audible en échec');
  });

  // --------------------------------------------------------- next() / repeat
  test('next(), répétition off : avance sur la suivante', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b, _c]);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    await notifier.next();
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.song, _b);
    expect(state.currentIndex, 1);
    expect(h.resolver.resolved, [_a, _b]);
  });

  test(
    'next(), répétition off en fin de file : arrêt, pas de boucle',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b], startIndex: 1);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();
      final opened = h.engine.opened.length;
      final resolved = h.resolver.resolved.length;
      final pauseCalls = h.engine.pauseCalls;

      await notifier.next();
      await _settle();
      h.engine.emitPlaying(false);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(
        h.engine.opened,
        hasLength(opened),
        reason: 'aucune piste ouverte au-delà de la fin',
      );
      expect(
        h.resolver.resolved,
        hasLength(resolved),
        reason: 'aucune résolution',
      );
      expect(
        h.engine.pauseCalls,
        greaterThan(pauseCalls),
        reason: 'la lecture est arrêtée',
      );
      expect(state.song, _b, reason: 'la dernière piste reste identifiée');
      expect(
        state.currentIndex,
        1,
        reason: 'pas de wrap : l’index reste en bout de file',
      );
      expect(
        state.status,
        PlayerStatus.paused,
        reason: 'arrêt confirmé par le moteur',
      );
    },
  );

  test('next(), répétition off en fin de file, piste déjà terminée : état completed conservé', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a]);
    await _settle();
    _confirmPlaying(h.engine);
    h.engine.emitProcessingState(PlaybackProcessingState.completed);
    h.engine.emitPlaying(false);
    await _settle();
    expect(
      h.container.read(playerControllerProvider).status,
      PlayerStatus.completed,
    );

    await notifier.next();
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(
      state.status,
      PlayerStatus.completed,
      reason: 'completed/stopped : pas de rebouclage',
    );
    expect(state.song, _a);
    expect(h.resolver.resolved, hasLength(1));
  });

  test(
    'next(), répétition all en fin de file : boucle sur la première',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      notifier.setRepeatMode(RepeatMode.all);
      await notifier.setQueue([_a, _b], startIndex: 1);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();

      await notifier.next();
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.song, _a, reason: 'wrap sur le début de la file');
      expect(state.currentIndex, 0);
      expect(h.resolver.resolved, [_b, _a]);
    },
  );

  test('next(), répétition one : la piste se relance (réouverture)', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    notifier.setRepeatMode(RepeatMode.one);
    await notifier.setQueue([_a, _b]);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();
    h.engine.emitPosition(const Duration(seconds: 90));
    await _settle();

    await notifier.next();
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(
      state.song,
      _a,
      reason: 'la piste courante se répète, on n’avance pas',
    );
    expect(state.currentIndex, 0);
    expect(h.resolver.resolved, [
      _a,
      _a,
    ], reason: 'relance par le chemin résolution→ouverture→lecture');
    expect(state.position, Duration.zero, reason: 'relancée depuis le début');
    expect(state.status, PlayerStatus.playing);
  });

  // ------------------------------------------------------ previous() / repeat
  test('previous() au milieu de la file : piste précédente', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b, _c], startIndex: 2);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    await notifier.previous();
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.song, _b);
    expect(state.currentIndex, 1);
  });

  test(
    'previous() au début, répétition all : boucle sur la dernière',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      notifier.setRepeatMode(RepeatMode.all);
      await notifier.setQueue([_a, _b]);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();

      await notifier.previous();
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.song, _b, reason: 'wrap sur la fin de la file');
      expect(state.currentIndex, 1);
    },
  );

  test('previous() au début, répétition off : relance la piste courante, sans réouverture', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b]);
    await _settle();
    _confirmPlaying(h.engine);
    h.engine.emitPosition(const Duration(seconds: 42));
    await _settle();

    await notifier.previous();
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(
      h.engine.seeks,
      [Duration.zero],
      reason:
          'retour au début de la piste courante (pas de wrap, pas d’invention)',
    );
    expect(
      h.resolver.resolved,
      hasLength(1),
      reason: 'aucune nouvelle résolution',
    );
    expect(h.engine.opened, hasLength(1), reason: 'aucune réouverture');
    expect(state.song, _a);
    expect(state.currentIndex, 0);
    expect(
      state.position,
      Duration.zero,
      reason: 'le moteur publie la position remise à zéro',
    );
  });

  test('previous(), répétition one : la piste courante se relance', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    notifier.setRepeatMode(RepeatMode.one);
    await notifier.setQueue([_a, _b], startIndex: 1);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    await notifier.previous();
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(
      state.song,
      _b,
      reason: 'one : la piste se répète dans les deux sens',
    );
    expect(state.currentIndex, 1);
    expect(h.resolver.resolved, [_b, _b]);
  });

  test('previous() sans file, sans piste : no-op honnête', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);

    await notifier.previous();
    await notifier.next();
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(
      state.status,
      PlayerStatus.idle,
      reason: 'rien à faire, rien d’inventé',
    );
    expect(h.engine.opened, isEmpty);
    expect(h.resolver.resolved, isEmpty);
  });

  // -------------------------------------------------- avance automatique (fin)
  test(
    'avance automatique : completed en file → piste suivante ouverte et jouée',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b]);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();

      h.engine.emitProcessingState(PlaybackProcessingState.completed);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(
        state.song,
        _b,
        reason: 'la piste suivante de la file prend le relais',
      );
      expect(state.currentIndex, 1);
      expect(h.resolver.resolved, [
        _a,
        _b,
      ], reason: 'chemin résolution→ouverture→lecture');
      expect(h.engine.opened, hasLength(2));
      expect(state.status, PlayerStatus.playing);
    },
  );

  test('avance automatique : completed en fin, répétition off → reste completed, rien d’inventé', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a]);
    await _settle();
    _confirmPlaying(h.engine);
    h.engine.emitProcessingState(PlaybackProcessingState.completed);
    h.engine.emitPlaying(false);
    await _settle();

    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(
      state.status,
      PlayerStatus.completed,
      reason: 'fin de file assumée, sans rebouclage',
    );
    expect(state.song, _a, reason: 'aucune piste inventée');
    expect(
      h.resolver.resolved,
      hasLength(1),
      reason: 'aucune nouvelle résolution',
    );
    expect(h.engine.opened, hasLength(1), reason: 'aucune nouvelle ouverture');
  });

  test('avance automatique : completed en fin, répétition all → boucle sur la première', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    notifier.setRepeatMode(RepeatMode.all);
    await notifier.setQueue([_a, _b], startIndex: 1);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    h.engine.emitProcessingState(PlaybackProcessingState.completed);
    await _settle();
    _confirmPlaying(h.engine);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.song, _a, reason: 'wrap sur le début de la file');
    expect(state.currentIndex, 0);
    expect(state.status, PlayerStatus.playing);
  });

  test(
    'avance automatique : completed, répétition one → la même piste relancée',
    () async {
      final h = _harness();
      final notifier = h.container.read(playerControllerProvider.notifier);
      notifier.setRepeatMode(RepeatMode.one);
      await notifier.setQueue([_a, _b]);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();

      h.engine.emitProcessingState(PlaybackProcessingState.completed);
      await _settle();
      _confirmPlaying(h.engine);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(state.song, _a, reason: 'one : boucle sur la piste courante');
      expect(state.currentIndex, 0);
      expect(h.resolver.resolved, [_a, _a]);
      expect(state.status, PlayerStatus.playing);
    },
  );

  // ------------------------------------------------------------------ aléatoire
  test(
    'shuffle déterministe sous graine : deux harnais identiques → même ordre',
    () async {
      Future<List<String>> sequence() async {
        final h = _harness(random: Random(42));
        final notifier = h.container.read(playerControllerProvider.notifier);
        await notifier.setQueue([_a, _b, _c, _d]);
        await _settle();
        notifier.setShuffle(true);
        final seen = <String>[
          h.container.read(playerControllerProvider).song!.id,
        ];
        for (var i = 0; i < 3; i++) {
          await notifier.next();
          await _settle();
          final song = h.container.read(playerControllerProvider).song;
          expect(
            song,
            isNotNull,
            reason: 'la file n’est pas épuisée avant la fin',
          );
          seen.add(song!.id);
        }
        return seen;
      }

      final first = await sequence();
      final second = await sequence();

      expect(
        first,
        second,
        reason: 'même graine → même parcours, reproductible',
      );
      expect(
        first.toSet(),
        hasLength(4),
        reason: 'permutation : 4 pistes distinctes en 4 pas',
      );
      expect(
        first,
        isNot(['AAA', 'BBB', 'CCC', 'DDD']),
        reason: 'l’ordre est mélangé',
      );
    },
  );

  test('shuffle : next puis previous retrace la piste atteinte', () async {
    final h = _harness(random: Random(7));
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b, _c, _d]);
    await _settle();
    notifier.setShuffle(true);
    await notifier.next();
    await _settle();
    final firstHop = h.container.read(playerControllerProvider).song;
    await notifier.next();
    await _settle();

    await notifier.previous();
    await _settle();

    expect(
      h.container.read(playerControllerProvider).song,
      firstHop,
      reason: 'la marche arrière suit le même ordre mélangé',
    );
  });

  test(
    'shuffle off après activation : next revient à l’ordre naturel',
    () async {
      final h = _harness(random: Random(7));
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b, _c, _d]);
      await _settle();
      notifier.setShuffle(true);
      await notifier.next();
      await _settle();
      notifier.setShuffle(false);
      await notifier.next();
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(
        state.currentIndex,
        2,
        reason:
            'sans aléatoire, next avance d’un index depuis la piste courante',
      );
    },
  );

  test(
    'shuffle en fin de file, répétition off : arrêt, pas de rebouclage',
    () async {
      final h = _harness(random: Random(7));
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b]);
      await _settle();
      notifier.setShuffle(true);
      await notifier
          .next(); // la deuxième (et dernière) piste de l’ordre mélangé
      await _settle();
      final before = h.container.read(playerControllerProvider);
      final opened = h.engine.opened.length;

      await notifier.next();
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(
        h.engine.opened,
        hasLength(opened),
        reason: 'fin de file : aucune ouverture',
      );
      expect(
        state.currentIndex,
        before.currentIndex,
        reason: 'index de fin conservé',
      );
      expect(state.song, before.song);
    },
  );

  // ---------------------------------------------------- mutations de réglages
  test('cycleRepeatMode : off → all → one → off', () {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);

    expect(
      h.container.read(playerControllerProvider).repeatMode,
      RepeatMode.off,
    );
    notifier.cycleRepeatMode();
    expect(
      h.container.read(playerControllerProvider).repeatMode,
      RepeatMode.all,
    );
    notifier.cycleRepeatMode();
    expect(
      h.container.read(playerControllerProvider).repeatMode,
      RepeatMode.one,
    );
    notifier.cycleRepeatMode();
    expect(
      h.container.read(playerControllerProvider).repeatMode,
      RepeatMode.off,
    );
  });

  test('playSong sans file préalable : la piste devient la file, réglages conservés', () async {
    final h = _harness();
    final notifier = h.container.read(playerControllerProvider.notifier);
    notifier.setRepeatMode(RepeatMode.all);
    notifier.setShuffle(true);

    await notifier.playSong(_a);
    await _settle();

    final state = h.container.read(playerControllerProvider);
    expect(state.queue, [_a], reason: 'morceau choisi = file d’attente');
    expect(state.currentIndex, 0);
    expect(state.repeatMode, RepeatMode.all, reason: 'répétition conservée');
    expect(state.shuffle, isTrue, reason: 'aléatoire conservé');
  });

  // ------------------------------------------------------------ modèle d'état
  test(
    'PlayerState : égalité de valeur sur file, index, répétition et aléatoire',
    () {
      const base = PlayerState(queue: [_a, _b], currentIndex: 0);
      expect(base, const PlayerState(queue: [_a, _b], currentIndex: 0));
      expect(
        base.hashCode,
        const PlayerState(queue: [_a, _b], currentIndex: 0).hashCode,
      );
      expect(
        base,
        isNot(const PlayerState(queue: [_a, _b], currentIndex: 1)),
        reason: 'un index différent rend les états distincts',
      );
      expect(base, isNot(const PlayerState(queue: [_b, _a], currentIndex: 0)));
      expect(
        base,
        isNot(
          const PlayerState(
            queue: [_a, _b],
            currentIndex: 0,
            repeatMode: RepeatMode.all,
          ),
        ),
      );
      expect(
        base,
        isNot(
          const PlayerState(queue: [_a, _b], currentIndex: 0, shuffle: true),
        ),
      );
    },
  );

  // --------------------------------------------------------- playNext / addToQueue
  test('playNext sous shuffle : l’invariant currentIndex == index de song tient', () async {
    // Cas limite : la piste courante est la DERNIÈRE de la file (index 2 sur
    // [a,b,c]). L'item suivant de l'ordre mélangé a alors un index de file ≤
    // courant : l'insert doit décaler currentIndex, sinon l'invariant du
    // modèle (currentIndex = index de song dans queue) est violé.
    final h = _harness(random: Random(7));
    final notifier = h.container.read(playerControllerProvider.notifier);
    await notifier.setQueue([_a, _b, _c]);
    await _settle();
    notifier.setShuffle(true);
    // Marche jusqu'à la fin de l'ordre mélangé pour atteindre une piste en fin
    // de file (position d'index ≤ courant).
    await notifier.next();
    await _settle();
    await notifier.next();
    await _settle();
    var state = h.container.read(playerControllerProvider);
    expect(state.song, isNotNull);

    final current = state.currentIndex!;
    notifier.playNext(_d);
    await _settle();

    state = h.container.read(playerControllerProvider);
    final songIndex = state.queue.indexOf(state.song!);
    expect(
      state.currentIndex,
      songIndex,
      reason: 'playNext ne doit pas désynchroniser currentIndex de song',
    );
    // En mode shuffle, « playNext » signifie « joue-la ensuite » : la piste
    // insérée occupe la position de la piste qui suivait dans l'ordre mélangé.
    expect(state.queue.length, 4);
    expect(state.queue, contains(_d), reason: 'la piste est bien en file');
    expect(current, isNotNull);
  });

  test(
    'addToQueue : la piste va en fin de file, en mode shuffle comme sans',
    () async {
      final h = _harness(random: Random(7));
      final notifier = h.container.read(playerControllerProvider.notifier);
      await notifier.setQueue([_a, _b]);
      await _settle();
      notifier.setShuffle(true);

      notifier.addToQueue(_c);
      await _settle();

      final state = h.container.read(playerControllerProvider);
      expect(
        state.queue.last,
        _c,
        reason: 'addToQueue signifie « en fin de file », pas « juste après la courante »',
      );
      expect(
        state.currentIndex,
        state.queue.indexOf(state.song!),
        reason: 'invariant currentIndex conservé après append',
      );
    },
  );
}
