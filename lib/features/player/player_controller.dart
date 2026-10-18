/// Contrôleur du lecteur (plan Phase D, tâche 2 — spec §8.2).
///
/// Un seul [Notifier] ([PlayerNotifier]) pilote une seule valeur immuable
/// [PlayerState] : morceau courant, position, durée, statut affichable et
/// échec typé. Aucun `StateProvider`/`StateNotifier` — la discipline
/// Riverpod 3.x du projet.
///
/// Le contrôleur est le **seul** pilote de la séquence de lecture :
/// 1. `playSong` résout le flux via le contrat [StreamResolver], ouvre le
///    résultat sur le contrat [PlaybackEngine], démarre la lecture ;
/// 2. les événements du moteur (position, durée, playing, état de
///    traitement, erreur) sont les seules sources de mise à jour de l'état —
///    jamais d'invention côté UI ;
/// 3. un échec de résolution devient un état `failed` typé ([Failure]),
///    jamais une exception ni du contenu fabriqué.
///
/// Les deux providers de contrat ([playbackEngineProvider],
/// [streamResolverProvider]) sont surchargés à la composition
/// (`main.dart`) et dans les tests — les tests ne montent jamais media_kit
/// ni le réseau.
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/playback_engine.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Source du moteur de lecture de la feature lecteur.
///
/// En production, `main.dart` la surcharge par le moteur `media_kit`
/// (adaptateur `lib/data/audio/media_kit_playback_engine.dart`). En test,
/// par un faux `implements PlaybackEngine` : aucune dépendance native dans
/// les tests.
final playbackEngineProvider = Provider<PlaybackEngine>((ref) {
  throw UnimplementedError(
    'playbackEngineProvider non configuré : surchargez-le au montage '
    '(main.dart en production, override dans les tests).',
  );
});

/// Source du résolveur de flux de la feature lecteur.
///
/// En production, `main.dart` la surcharge par
/// [ListenFreeStreamResolver] — la feature ne dépend que du contrat du
/// domaine. En test, par un faux.
final streamResolverProvider = Provider<StreamResolver>((ref) {
  throw UnimplementedError(
    'streamResolverProvider non configuré : surchargez-le au montage '
    '(main.dart en production, override dans les tests).',
  );
});

/// Provider du contrôleur lecteur — non autoDispose : la lecture survit aux
/// changements d'onglet (le son ne s'arrête pas en changeant de branche).
final playerControllerProvider =
    NotifierProvider<PlayerNotifier, PlayerState>(PlayerNotifier.new);

/// Contrôleur du lecteur : la seule machine à états de la lecture.
class PlayerNotifier extends Notifier<PlayerState> {
  /// Moteur courant, fixé au montage.
  late final PlaybackEngine _engine;

  /// Dernier état de traitement publié par le moteur.
  PlaybackProcessingState _processing = PlaybackProcessingState.idle;

  /// Dernier booléen lecture/pause publié par le moteur.
  bool _playing = false;

  /// Intention de lecture : vraie tant que l'utilisateur n'a pas demandé de
  /// pause. Évite l'instant « en pause » qui apparaîtrait entre la
  /// confirmation `ready` du moteur et l'événement `playing` suivant —
  /// l'intention est celle de l'utilisateur, le moteur la confirme ensuite.
  bool _playIntent = false;

  /// Compteur de génération : une résolution périmée (un autre morceau a
  /// été demandé entre-temps) n'a aucun droit sur l'état ni sur le moteur.
  int _generation = 0;

  @override
  PlayerState build() {
    final engine = ref.read(playbackEngineProvider);
    _engine = engine;

    // Les événements moteur sont les seules sources de position / durée /
    // lecture-pause / traitement / erreur : le contrôleur ne devine rien.
    final subscriptions = <StreamSubscription<Object?>>[
      engine.position.listen((value) => _update(position: value)),
      engine.duration.listen((value) => _update(duration: value)),
      engine.playing.listen((value) {
        _playing = value;
        _playIntent = value;
        _update();
      }),
      engine.processingState.listen((value) {
        _processing = value;
        _update();
      }),
      engine.error.listen((failure) {
        _onEngineFailure(failure);
      }),
    ];

    ref.onDispose(() {
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
      // Le contrôleur est le seul consommateur du moteur : il en est le seul
      // propriétaire. Le contrat garantit `dispose` idempotent.
      unawaited(engine.dispose());
    });

    return const PlayerState();
  }

  /// Lance la lecture de [song] : résolution du flux puis ouverture et
  /// lecture sur le moteur. L'état passe immédiatement en `loading` (la
  /// résolution est réseau) ; un échec de résolution devient `failed` typé.
  Future<void> playSong(Song song) async {
    final generation = ++_generation;
    _processing = PlaybackProcessingState.loading;
    _playing = false;
    _playIntent = true;

    // Durée de catalogue connue : affichable pendant le chargement, jamais
    // inventée ; remplacée par la durée réelle dès que le moteur la publie.
    final catalogDuration = song.durationSeconds;
    state = PlayerState(
      song: song,
      status: PlayerStatus.loading,
      position: Duration.zero,
      duration: catalogDuration == null
          ? null
          : Duration(seconds: catalogDuration),
    );

    final Result<MediaStream, Failure> result;
    try {
      result = await ref.read(streamResolverProvider).resolve(song);
    } catch (error) {
      // Frontière : une exception du résolveur devient un échec typé, après
      // journalisation du contexte par le type d'origine.
      if (_isCurrent(generation)) _fail(error);
      return;
    }

    // Résolution périmée (autre morceau demandé) : ignorée, le moteur n'est
    // pas touché.
    if (!_isCurrent(generation)) return;

    switch (result) {
      case Ok<MediaStream, Failure>(:final value):
        try {
          await _engine.open(value);
          await _engine.play();
        } catch (error) {
          if (_isCurrent(generation)) _fail(error);
        }
      case Err<MediaStream, Failure>(:final failure):
        _fail(failure);
    }
  }

  /// Bascule lecture/pause. Neutre hors `paused`/`playing`/`completed` :
  /// les contrôles correspondants sont désactivés à l'écran.
  Future<void> togglePlayPause() async {
    switch (state.status) {
      case PlayerStatus.playing:
        _playIntent = false;
        await _engine.pause();
      case PlayerStatus.paused:
      case PlayerStatus.completed:
        _playIntent = true;
        if (state.status == PlayerStatus.completed) {
          // Fin de piste : rejouer depuis le début, jamais au milieu du néant.
          await _engine.seek(Duration.zero);
        }
        await _engine.play();
      case PlayerStatus.idle:
      case PlayerStatus.loading:
      case PlayerStatus.failed:
        break;
    }
  }

  /// Positionne la lecture à [position], bornée à `[0, durée]`.
  Future<void> seekTo(Duration position) async {
    if (state.song == null ||
        _processing == PlaybackProcessingState.idle ||
        _processing == PlaybackProcessingState.loading) {
      return;
    }
    var bounded = position < Duration.zero ? Duration.zero : position;
    final max = state.duration;
    if (max != null && bounded > max) bounded = max;
    await _engine.seek(bounded);
  }

  /// Publie l'état avec les champs donnés, en recalcule le statut.
  void _update({Duration? position, Duration? duration}) {
    if (!ref.mounted) return;
    state = state.copyWith(
      position: position,
      duration: duration,
      status: _deriveStatus(),
    );
  }

  /// Statut affichable dérivé de l'état de traitement du moteur et de la
  /// lecture — la table de dérivation unique (spec §8.2).
  PlayerStatus _deriveStatus() => switch (_processing) {
    PlaybackProcessingState.idle => PlayerStatus.idle,
    PlaybackProcessingState.loading => PlayerStatus.loading,
    // `ready` : en lecture si le moteur le dit, ou si c'est encore
    // l'intention de l'utilisateur en attente de confirmation.
    PlaybackProcessingState.ready =>
      (_playing || _playIntent) ? PlayerStatus.playing : PlayerStatus.paused,
    PlaybackProcessingState.completed => PlayerStatus.completed,
    PlaybackProcessingState.failed => PlayerStatus.failed,
  };

  /// Échec du moteur : typé,état `failed` — l'écran affiche le message lisible.
  void _onEngineFailure(Failure failure) {
    if (!ref.mounted) return;
    _processing = PlaybackProcessingState.failed;
    _playing = false;
    _playIntent = false;
    state = state.copyWith(status: PlayerStatus.failed, failure: failure);
  }

  /// Échec au cours d'une séquence [playSong] (résolution ou ouverture) :
  /// tout objet non-[Failure] devient un échec de lecture non classé, sans
  /// jamais lever au-delà de la frontière.
  void _fail(Object error) {
    final failure = error is Failure
        ? error
        : const PlaybackFailure(PlaybackFailureReason.unknown);
    _onEngineFailure(failure);
  }

  /// Une génération n'a le droit de publier ni d'agir que si elle est la
  /// courante et que le contrôleur est toujours monté.
  bool _isCurrent(int generation) =>
      ref.mounted && generation == _generation;
}
