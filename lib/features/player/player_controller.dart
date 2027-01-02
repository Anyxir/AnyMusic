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
import 'dart:math';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/playback_engine.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:anymusic/features/player/smart_shuffle.dart';
import 'package:flutter/foundation.dart';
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

/// Source aléatoire de l'ordre de lecture mélangé (spec §8.2 : `shuffle`).
///
/// En production, un `Random()` sans graine (l'ordre n'a pas besoin d'être
/// reproductible pour l'utilisateur). En test, un `Random(graine)` surchargé
/// rend le parcours mélangé **entièrement déterministe** — les tests ne
/// s'appuient jamais sur un `Random()` nu.
final shuffleRandomProvider = Provider<Random>((ref) => Random());

/// Âge au-delà duquel l'adresse audio ouverte est redemandée avant de
/// reprendre : elle expire côté serveur pendant une longue pause.
final staleStreamAfterProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 30),
);

/// Délai avant une reprise automatique de lecture après un échec transitoire.
///
/// Une coupure réseau au moment de l'ouverture d'un flux fait échouer mpv
/// (`stream: Failed to open <url>`) : publier cet échec affichait le faux
/// « La lecture a échoué » alors que la reprise manuelle fonctionnait. Le
/// contrôleur relance donc la séquence après [Duration.zero] en test
/// (`pumpEventQueue` pilote les timers) et une seconde en production, le
/// temps que la connexion se résorbe.
final autoRetryDelayProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 1),
);

/// Provider du contrôleur lecteur — non autoDispose : la lecture survit aux
/// changements d'onglet (le son ne s'arrête pas en changeant de branche).
final playerControllerProvider = NotifierProvider<PlayerNotifier, PlayerState>(
  PlayerNotifier.new,
);

/// Envoie une commande à l'appareil qui joue à notre place.
typedef RemoteSend = void Function(Map<String, Object?> command);

/// Contrôleur du lecteur : la seule machine à états de la lecture.
///
/// En télécommande ([mirror]), le moteur d'ici se tait : l'état publié est
/// celui de l'autre appareil et chaque commande lui est envoyée.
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

  /// Génération de la piste effectivement ouverte sur le moteur ; `null`
  /// tant qu'aucune piste n'y a été ouverte.
  int? _openGeneration;

  /// Ordre de lecture mélangé ([PlayerState.playOrder]) : permutation des
  /// index de la file, en service uniquement en aléatoire. La piste
  /// courante ouvre le parcours ; les autres index sont tirés au sort au
  /// moment de l'activation (ou d'un changement de file) depuis
  /// [shuffleRandomProvider] — déterministe sous graine. Une simple avance
  /// ne le reconstruit jamais : `next()`/`previous()` marchent et
  /// remarchent dans le même ordre.
  List<int>? get _shuffleOrder => state.playOrder;

  /// Publie [order] pour la file courante.
  void _setShuffleOrder(List<int> order) {
    state = state.copyWith(playOrder: List<int>.unmodifiable(order));
    _shuffleOrderQueue = state.queue;
  }

  /// Dernière demande de suggestions : une réponse plus ancienne est ignorée.
  int _suggestionRequest = 0;

  /// File sur laquelle [_shuffleOrder] a été tiré : permet de détecter un
  /// changement de file sans reconstruire l'ordre à chaque avance.
  List<Song>? _shuffleOrderQueue;

  /// Restauration de checkpoint en vol, le cas échéant — voir
  /// [restoreFromCheckpointIfIdle].
  Future<void>? _restoreInFlight;

  /// Heure d'ouverture du flux courant — voir [staleStreamAfterProvider].
  DateTime? _streamOpenedAt;

  /// Position de reprise demandée au moteur pendant le chargement, à
  /// ré-appliquer dès que le moteur publie `ready` (spec D5-2).
  Duration? _pendingRestoreSeek;

  /// Nombre de reprises automatiques consécutives pour un échec transitoire
  /// (`PlaybackFailure(unknown)`). Réinitialisé à 0 quand la lecture reprend
  /// normalement (`ready` + `playing`) ou sur reprise manuelle. Budget = 2
  /// reprises avant d'afficher l'échec.
  int _transientRetryCount = 0;

  /// Indique qu'un échec transitoire vient d'être absorbé et qu'une reprise
  /// est en cours — évite de traiter un deuxième échec moteur sur la même
  /// tentative comme un nouvel essai.
  bool _inTransientRecovery = false;

  /// Une reprise automatique (`_retryCurrentTrack`) est en cours : tout
  /// échec transitoire survenant pendant cette fenêtre (résolution, ouverture,
  /// seek) appartient au MÊME cycle de reprise et ne consomme pas de budget
  /// supplémentaire. Remis à `false` sur succès (`ready` + `playing`) ou
  /// épuisement du budget (échec publié).
  bool _autoRetryInProgress = false;

  /// Génération au moment où la reprise auto a été planifiée. Permet de
  /// vérifier dans le callback différé qu'aucun nouveau morceau n'a supplanté
  /// la reprise (lequel aurait incrémenté `_generation`).
  int? _scheduledRetryGeneration;

  /// Télécommande en service ; `null` : la musique sort d'ici.
  RemoteSend? _remote;

  /// Volume, son coupé et vitesse d'ici, rendus en quittant la télécommande.
  (double, bool, double) _ownSound = (1, false, 1);

  /// Fait avancer la position entre deux nouvelles de l'autre appareil.
  Timer? _remoteTick;
  final Stopwatch _remoteClock = Stopwatch();

  /// Saut demandé il y a peu : une ancienne position reçue est ignorée.
  DateTime? _remoteSeekUntil;

  @override
  PlayerState build() {
    final engine = ref.read(playbackEngineProvider);
    _engine = engine;

    // Les événements moteur sont les seules sources de position / durée /
    // lecture-pause / traitement / erreur : le contrôleur ne devine rien.
    // Ils ne s'appliquent que si la piste ouverte sur le moteur est celle de
    // la génération courante (_holdsCurrentTrack) : une piste supplantée par
    // un changement de morceau n'a aucun droit sur le nouvel état.
    final subscriptions = <StreamSubscription<Object?>>[
      engine.position.listen((value) {
        if (_holdsCurrentTrack) _update(position: value);
      }),
      engine.duration.listen((value) {
        if (_holdsCurrentTrack) _update(duration: value);
      }),
      engine.playing.listen((value) {
        if (!_holdsCurrentTrack) return;
        _playing = value;
        _playIntent = value;
        _update();
      }),
      engine.processingState.listen((value) {
        if (!_holdsCurrentTrack) return;
        _processing = value;
        _update();
        // Lecture reprise normalement (prêt + intention de lecture) :
        // remise à zéro du budget de reprise transitoire SEULEMENT si on n'est
        // pas en train de terminer une reprise auto (sinon le budget
        // persiste pour l'épisode d'erreur en cours).
        if (value == PlaybackProcessingState.ready &&
            (_playing || _playIntent)) {
          if (!_autoRetryInProgress) {
            _transientRetryCount = 0;
          }
          _inTransientRecovery = false;
          _autoRetryInProgress = false;
        }
        // Fin de chargement : la position de reprise mémorisée est
        // redemandée au moteur (spec D5-2) — pendant le chargement, media_kit
        // ignore ou écrase le seek initial (constat émulateur, plan T10).
        // Une commande survenue entre-temps a déjà annulé la mémorisation.
        final pendingSeek = _pendingRestoreSeek;
        if (value == PlaybackProcessingState.ready && pendingSeek != null) {
          _pendingRestoreSeek = null;
          unawaited(_engine.seek(pendingSeek));
        }
        // Fin de piste : avance automatique selon `repeatMode` (spec §8.2,
        // `completed` est un statut de premier plan). La garde de génération
        // ci-dessous retoque toute action périmée ; en fin de file sans
        // répétition, rien ne se passe — jamais d'invention de contenu.
        if (value == PlaybackProcessingState.completed) {
          final generation = _generation;
          unawaited(_autoAdvanceOnCompleted(generation));
        }
      }),
      engine.error.listen((failure) {
        if (_holdsCurrentTrack) _onEngineFailure(failure);
      }),
    ];

    ref.onDispose(() {
      _remoteTick?.cancel();
      for (final subscription in subscriptions) {
        unawaited(subscription.cancel());
      }
      // Le contrôleur est le seul consommateur du moteur : il en est le seul
      // propriétaire. Le contrat garantit `dispose` idempotent.
      unawaited(engine.dispose());
    });

    return const PlayerState();
  }

  /// Affiche [next], l'état de l'autre appareil ([PlayerState.remote] le
  /// nomme), et lui envoie désormais les commandes par [send].
  void mirror(PlayerState next, RemoteSend send) {
    if (_remote == null) {
      _ownSound = (state.volume, state.muted, state.rate);
      // Plus aucun événement ni chargement d'ici n'a de droit sur l'état.
      _generation++;
      _suggestionRequest++;
      _pendingRestoreSeek = null;
      _remoteClock.start();
      _remoteTick = Timer.periodic(
        const Duration(milliseconds: 200),
        (_) => _advanceRemote(),
      );
      unawaited(_engine.pause().catchError((Object _) {}));
    }
    _remote = send;
    _advanceRemote();
    final gap = (next.position - state.position).abs();
    final seeking = _remoteSeekUntil?.isAfter(DateTime.now()) ?? false;
    final keep =
        next.song?.id == state.song?.id &&
        (seeking
            ? gap > const Duration(milliseconds: 1500)
            : next.status == PlayerStatus.playing &&
                  gap < const Duration(milliseconds: 250));
    state = keep ? next.copyWith(position: state.position) : next;
  }

  void _advanceRemote() {
    final elapsed = _remoteClock.elapsed;
    _remoteClock.reset();
    if (state.remote == null || state.status != PlayerStatus.playing) return;
    final position = state.position + elapsed * state.rate;
    final end = state.duration;
    state = state.copyWith(
      position: end != null && position > end ? end : position,
    );
  }

  /// Rend le lecteur à cet appareil, sans rien jouer.
  void _endRemote() {
    if (_remote == null) return;
    _remote = null;
    _remoteTick?.cancel();
    _remoteClock.stop();
    _remoteSeekUntil = null;
    final (volume, muted, rate) = _ownSound;
    state = state.copyWith(
      volume: volume,
      muted: muted,
      rate: rate,
      stopAtTrackEnd: false,
      clearRemote: true,
    );
    // Un minuteur de veille a pu laisser le moteur en plein fondu.
    unawaited(_engine.setVolume(volume).catchError((Object _) {}));
  }

  /// Quitte la télécommande : même file, même endroit, en pause ici. L'autre
  /// appareil continue.
  Future<void> leaveRemote() async {
    if (_remote == null) return;
    final checkpoint = handoff();
    _endRemote();
    if (checkpoint == null) {
      state = PlayerState(
        volume: state.volume,
        muted: state.muted,
        rate: state.rate,
      );
      return;
    }
    await restoreFromCheckpoint(checkpoint, queueIsPlayOrder: true);
  }

  /// Lance la lecture de [song] : le morceau choisi devient la file
  /// d'attente ([song] seule, index 0), puis résolution du flux puis
  /// ouverture et lecture sur le moteur. L'état passe immédiatement en
  /// `loading` (la résolution est réseau) ; un échec de résolution devient
  /// `failed` typé. Les réglages `repeatMode`/`shuffle` sont conservés.
  Future<void> playSong(Song song) => setQueue([song]);

  /// Réessaie la lecture après un échec : le flux est résolu à nouveau
  /// (l'URL peut avoir expiré entre-temps) et la lecture reprend à la
  /// position connue [PlayerState.position] — jamais à zéro. La file et
  /// l'index courant sont conservés (un retry ne réduit pas la file à un
  /// seul morceau, contrairement à [playSong]). Sans morceau courant :
  /// neutre, rien à réessayer.
  Future<void> retry() async {
    if (_remote case final send?) {
      send({'do': 'retry'});
      return;
    }
    final song = state.song;
    if (song == null) return;
    final queue = state.queue;
    await _play(
      song,
      queue: queue.isEmpty
          ? List<Song>.unmodifiable([song])
          : List<Song>.unmodifiable(queue),
      currentIndex: state.currentIndex ?? 0,
      startPosition: state.position,
    );
  }

  /// Résout [song] sur [streamResolverProvider], ouvre le résultat sur le
  /// moteur et le joue — le chemin unique de toute lecture (piste choisie,
  /// file, avance, relance). Publie d'emblée la nouvelle file et l'index
  /// courant avec l'état `loading`, puis laisse les événements moteur
  /// piloter la suite. La garde de génération et les échecs typés de la
  /// tâche 2 sont intacts.
  Future<void> _play(
    Song song, {
    required List<Song> queue,
    required int? currentIndex,
    bool autoPlay = true,
    Duration startPosition = Duration.zero,
    bool resetTransientBudget = true,
    Set<String>? suggestedIds,
  }) async {
    // Journal de diagnostic : qui déclenche une séquence de lecture (utile
    // pour voir un `playSong` intempestif en cours d'écoute).
    debugPrint(
      '[anymusic][controller] _play "${song.title}" '
      'auto=$autoPlay pos=$startPosition file=${queue.length} idx=$currentIndex '
      'resetBudget=$resetTransientBudget',
    );
    final generation = ++_generation;
    _processing = PlaybackProcessingState.loading;
    _playing = false;
    _playIntent = autoPlay;
    // Toute demande de reprise périmée disparaît avec la nouvelle piste.
    _pendingRestoreSeek = null;
    // Nouvelle séquence de lecture = budget de reprise transitoire remis à zéro
    // (sauf auto-reprise qui préserve le compteur).
    if (resetTransientBudget) {
      _transientRetryCount = 0;
      _inTransientRecovery = false;
      _scheduledRetryGeneration = null;
    }

    // Durée de catalogue connue : affichable pendant le chargement, jamais
    // inventée ; remplacée par la durée réelle dès que le moteur la publie.
    final catalogDuration = song.durationSeconds;
    final sameQueue = _sameQueue(state.queue, queue);
    state = PlayerState(
      song: song,
      status: PlayerStatus.loading,
      // [startPosition] renseignée = reprise d'un checkpoint (spec D5-2) :
      // la position de reprise est réelle (dernière connue), affichable dès
      // le chargement — zéro ailleurs, jamais de position inventée.
      position: startPosition,
      duration: catalogDuration == null
          ? null
          : Duration(seconds: catalogDuration),
      queue: queue,
      currentIndex: currentIndex,
      repeatMode: state.repeatMode,
      shuffle: state.shuffle,
      smartShuffle: state.smartShuffle,
      playOrder: sameQueue ? state.playOrder : null,
      suggestedIds: suggestedIds ?? (sameQueue ? state.suggestedIds : const {}),
      // Le moteur garde son, volume et vitesse d'un morceau à l'autre.
      muted: state.muted,
      volume: state.volume,
      rate: state.rate,
      stopAtTrackEnd: state.stopAtTrackEnd,
    );
    // La file vient de changer : l'ordre mélangé (s'il est en service) doit
    // couvrir exactement cette nouvelle file.
    _syncShuffleOrder();
    if (!sameQueue && suggestedIds == null) unawaited(_addSuggestions());

    // Silencier délibérément la piste en cours avant de résoudre la nouvelle
    // : elle ne doit plus sonner sous le titre de [song] — surtout si la
    // résolution échoue (l'écran affiche alors `failed` avec les commandes
    // neutralisées ; sans cette pause, l'ancien audio continuerait sans
    // moyen de l'arrêter). La génération est déjà incrémentée : les
    // événements de l'ancienne piste sont de toute façon sans effet.
    if (_openGeneration != null) {
      try {
        await _engine.pause();
      } catch (error) {
        // Frontière : un moteur trop défaillant pour se taire devient un
        // échec typé — la séquence s'arrête, jamais d'exception au-delà.
        if (_isCurrent(generation)) _fail(error);
        return;
      }
    }

    final Result<MediaStream, Failure> result;
    try {
      result = await ref.read(streamResolverProvider).resolve(song);
    } catch (error) {
      // Frontière : une exception du résolveur devient un échec typé, après
      // journalisation du contexte par le type d'origine.
      // En reprise auto, on autorise la reprise auto pour les erreurs réseau.
      if (_isCurrent(generation)) {
        final failure = error is Failure
            ? error
            : const PlaybackFailure(PlaybackFailureReason.unknown);
        _onEngineFailure(failure, allowAutoRetry: _autoRetryInProgress);
      }
      return;
    }

    // Résolution périmée (autre morceau demandé) : ignorée, le moteur n'est
    // pas touché.
    if (!_isCurrent(generation)) return;

    switch (result) {
      case Ok<MediaStream, Failure>(:final value):
        try {
          // La piste ouverte devient LA piste du moteur : ses événements
          // (y compris ceux publiés pendant l'ouverture, prévus par le
          // contrat) sont les seuls désormais applicables.
          _openGeneration = generation;
          _streamOpenedAt = DateTime.now();
          await _engine.open(value);
          // Un morceau a pu être demandé pendant l'ouverture : la piste
          // ouverte ne doit alors jamais démarrer à son profit — le morceau
          // demandé la remplacera par la sienne.
          if (!_isCurrent(generation)) return;
          if (startPosition > Duration.zero) {
            // Reprise à une position donnée (checkpoint D5-2 en pause, ou
            // retry après échec en lecture) : le seek est demandé au moteur
            // quelle que soit la suite. Le vrai moteur (media_kit) ignore ou
            // écrase ce seek tant que le flux charge (constat émulateur, plan
            // T10) : la position est mémorisée pour être redemandée dès que
            // le moteur publie `ready`.
            _pendingRestoreSeek = startPosition;
            await _engine.seek(startPosition);
          }
          if (autoPlay) {
            await _engine.play();
          }
        } catch (error) {
          if (_isCurrent(generation)) _fail(error);
        }
      case Err<MediaStream, Failure>(:final failure):
        // En reprise auto, on autorise la reprise auto pour les erreurs réseau.
        _onEngineFailure(failure, allowAutoRetry: _autoRetryInProgress);
    }
  }

  /// Remplace la file par [songs] et lance la piste [startIndex] (bornée aux
  /// bornes de la file). File vide : la file est purgée et l'index devient
  /// `null`, mais la lecture éventuellement en cours continue — aucun appel
  /// moteur, aucun contenu inventé.
  Future<void> setQueue(List<Song> songs, {int startIndex = 0}) async {
    if (_remote case final send?) {
      send({
        'do': 'setQueue',
        'songs': [
          for (final song in songs) PlaybackCheckpoint.songToJson(song),
        ],
        'start': startIndex,
      });
      return;
    }
    if (songs.isEmpty) {
      state = state.copyWith(queue: const [], clearCurrentIndex: true);
      _syncShuffleOrder();
      return;
    }
    var index = startIndex;
    if (index < 0) index = 0;
    if (index >= songs.length) index = songs.length - 1;
    await _play(
      songs[index],
      queue: List<Song>.unmodifiable(songs),
      currentIndex: index,
    );
  }

  /// Restaure un [PlaybackCheckpoint] (spec D5-2, plan T6) : file, index,
  /// position et modes, **sans jamais lire** — le contrôleur se retrouve en
  /// `paused`, prêt à jouer sur commande (un simple relancement de l'app ne
  /// doit pas déclencher de lecture toute seule).
  ///
  /// File vide : aucune action (rien de restaurable, jamais d'état fabriqué).
  /// Index hors bornes : borné à la file (jamais d'invention hors file).
  ///
  /// [autoPlay] : lecture reprise d'un autre appareil. [queueIsPlayOrder] : la
  /// file est déjà dans l'ordre d'écoute ([handoff]), l'aléatoire ne la
  /// remélange pas.
  Future<void> restoreFromCheckpoint(
    PlaybackCheckpoint checkpoint, {
    bool autoPlay = false,
    bool queueIsPlayOrder = false,
  }) async {
    if (checkpoint.queue.isEmpty) return;
    _endRemote();
    var index = checkpoint.currentIndex;
    if (index < 0) index = 0;
    if (index >= checkpoint.queue.length) index = checkpoint.queue.length - 1;
    // Les modes sont restaurés AVANT `_play`, qui les préserve tels quels.
    setRepeatMode(checkpoint.repeatMode);
    setShuffle(checkpoint.shuffle);
    state = state.copyWith(smartShuffle: checkpoint.smartShuffle);
    final opening = _play(
      checkpoint.queue[index],
      queue: List<Song>.unmodifiable(checkpoint.queue),
      currentIndex: index,
      autoPlay: autoPlay,
      startPosition: checkpoint.position,
      suggestedIds: checkpoint.suggestedIds,
    );
    // `_play` a déjà publié la file (et tiré un ordre) avant sa première
    // attente : l'ordre d'écoute reçu le remplace.
    if (queueIsPlayOrder && state.shuffle) {
      _setShuffleOrder([for (var i = 0; i < state.queue.length; i++) i]);
    }
    await opening;
  }

  /// Lecture courante à confier à un autre appareil, file rangée dans l'ordre
  /// d'écoute ; `null` sans morceau.
  PlaybackCheckpoint? handoff() {
    final current = state.currentIndex;
    if (state.song == null || current == null) return null;
    final order =
        state.playOrder ?? [for (var i = 0; i < state.queue.length; i++) i];
    final rank = order.indexOf(current);
    if (rank < 0) return null;
    return PlaybackCheckpoint(
      queue: [for (final i in order) state.queue[i]],
      currentIndex: rank,
      position: state.position,
      repeatMode: state.repeatMode,
      shuffle: state.shuffle,
      smartShuffle: state.smartShuffle,
      suggestedIds: state.suggestedIds,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Restaure [checkpoint] si — et seulement si — la file est encore vide,
  /// **en une seule opération** (spec D5-2 au montage, D5-1 au réveil casque).
  ///
  /// Deux chemins peuvent arriver ensemble : le montage de l'app relit le
  /// checkpoint pendant que le bouton casque délivre `play()` au handler —
  /// les deux voient la file vide. Le gate partagé (ce contrôleur est une
  /// instance unique par isolat, et l'app comme le service partagent le
  /// même) leur donne la MÊME restauration : une reconstruction, une seule
  /// `open()` sur le moteur, aucun chargement supplanté.
  ///
  /// Un contrôleur qui a déjà une file n'est jamais dérangé (spec D10 : la
  /// lecture en cours — adoptée par ce même conteneur à la réouverture —
  /// se poursuit sans réouverture ni reprise à zéro). [checkpoint] `null`
  /// (rien de persisté, ou illisible) : neutre, jamais d'état fabriqué.
  Future<void> restoreFromCheckpointIfIdle(PlaybackCheckpoint? checkpoint) {
    final inFlight = _restoreInFlight;
    if (inFlight != null) return inFlight;
    if (checkpoint == null || state.queue.isNotEmpty) {
      return Future<void>.value();
    }
    final tracked = restoreFromCheckpoint(checkpoint)
        .whenComplete(() => _restoreInFlight = null);
    _restoreInFlight = tracked;
    return tracked;
  }

  /// Reconstruction de checkpoint en vol (montage de l'app ou réveil
  /// casque), ou future déjà terminée s'il n'y en a pas.
  ///
  /// Le réveil casque attend cette propriété AVANT de juger son intention
  /// `play` : la reconstruction remplit la file de façon synchrone, mais
  /// termine plus tard — sans cette attente, le statut `loading` avalerait
  /// l'intention (lecture fantôme : état « playing » sans moteur joué).
  Future<void> get checkpointRestoration =>
      _restoreInFlight ?? Future<void>.value();

  /// Insère [song] juste après la piste courante, sans la lire. File vide :
  /// la piste est en file sans devenir courante (rien ne joue, index `null`).
  void playNext(Song song) {
    if (_remote case final send?) {
      send({'do': 'playNext', 'song': PlaybackCheckpoint.songToJson(song)});
      return;
    }
    if (state.queue.isEmpty) {
      state = state.copyWith(
        queue: List<Song>.unmodifiable([song]),
        clearCurrentIndex: true,
      );
      _syncShuffleOrder();
      return;
    }
    final queue = List<Song>.of(state.queue);
    final at = _insertionIndex();
    queue.insert(at, song);
    // L'insertion décale tout index ≥ [at] d'un cran : si la piste courante
    // était à cet index ou au-delà, son index réel dans la nouvelle file
    // avance d'un rang. Sans ce re-basage, [PlayerState.currentIndex] pointe
    // une autre piste que [PlayerState.song] — violation de l'invariant du
    // modèle (`currentIndex` = index de `song` dans `queue`).
    final current = state.currentIndex;
    final shiftedCurrent = (current != null && at <= current)
        ? current + 1
        : current;
    state = state.copyWith(
      queue: List<Song>.unmodifiable(queue),
      currentIndex: shiftedCurrent,
    );
    // La file a changée : l'ordre mélangé (s'il est en service) la re-couvre,
    // en partant du courant déjà re-basé.
    _shuffleInsert(at);
  }

  /// Ajoute [song] à la fin de la file, sans la lire.
  void addToQueue(Song song) {
    if (_remote case final send?) {
      send({'do': 'addToQueue', 'song': PlaybackCheckpoint.songToJson(song)});
      return;
    }
    final queue = List<Song>.of(state.queue)..add(song);
    state = state.copyWith(queue: List<Song>.unmodifiable(queue));
    _shuffleInsert(queue.length - 1);
  }

  /// Retire la piste à [index]. Si c'est la piste courante, celle qui prend
  /// sa place enfile la lecture ; si elle était la dernière jouée, la lecture
  /// s'arrête honnête (moteur silencieux, `idle`, sans contenu inventé) tout
  /// en gardant le reste de la file.
  Future<void> removeFromQueue(int index) async {
    if (_remote case final send?) {
      send({'do': 'remove', 'index': index});
      return;
    }
    final queue = List<Song>.of(state.queue);
    if (index < 0 || index >= queue.length) return;
    final current = state.currentIndex;
    final removingCurrent = current != null && index == current;
    queue.removeAt(index);

    if (removingCurrent) {
      final newIndex = index < queue.length ? index : null;
      if (newIndex == null) {
        // Rien à enchaîner : arrêt délibéré, jamais une piste inventée.
        await _stopPlayback(remainingQueue: List.unmodifiable(queue));
        return;
      }
      state = state.copyWith(
        queue: List.unmodifiable(queue),
        currentIndex: newIndex,
      );
      _shuffleRemove(index);
      await _play(
        queue[newIndex],
        queue: List.unmodifiable(queue),
        currentIndex: newIndex,
      );
      return;
    }

    final int? newIndex;
    if (current == null) {
      newIndex = null;
    } else if (index < current) {
      newIndex = current - 1;
    } else {
      newIndex = current;
    }
    state = state.copyWith(
      queue: List.unmodifiable(queue),
      currentIndex: newIndex,
      clearCurrentIndex: newIndex == null,
    );
    _shuffleRemove(index);
  }

  /// Réordonne la file : déplace l'élément [oldIndex] vers [newIndex].
  /// Met à jour `currentIndex` si la piste courante est déplacée.
  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (_remote case final send?) {
      send({'do': 'reorder', 'from': oldIndex, 'to': newIndex});
      return;
    }
    if (oldIndex < 0 || oldIndex >= state.queue.length) return;
    if (newIndex < 0 || newIndex >= state.queue.length) return;
    if (oldIndex == newIndex) return;

    final queue = List<Song>.of(state.queue);
    final item = queue.removeAt(oldIndex);
    queue.insert(newIndex, item);

    int? newCurrentIndex = state.currentIndex;
    if (state.currentIndex != null) {
      if (oldIndex == state.currentIndex) {
        newCurrentIndex = newIndex;
      } else if (oldIndex < state.currentIndex! &&
          newIndex >= state.currentIndex!) {
        newCurrentIndex = state.currentIndex! - 1;
      } else if (oldIndex > state.currentIndex! &&
          newIndex <= state.currentIndex!) {
        newCurrentIndex = state.currentIndex! + 1;
      }
    }

    state = state.copyWith(
      queue: List.unmodifiable(queue),
      currentIndex: newCurrentIndex,
    );
    _shuffleReorder(oldIndex, newIndex);
  }

  /// Arrêt volontaire de la lecture (file vidée, dernière piste retirée) :
  /// le moteur est mis en silence, l'état revient à `idle` sans morceau —
  /// les événements tardifs de la piste supprimée n'ont plus aucun droit
  /// sur l'état (génération incrémentée).
  Future<void> _stopPlayback({List<Song> remainingQueue = const []}) async {
    _generation++;
    _processing = PlaybackProcessingState.idle;
    _playing = false;
    _playIntent = false;
    state = PlayerState(
      queue: remainingQueue,
      repeatMode: state.repeatMode,
      shuffle: state.shuffle,
      smartShuffle: state.smartShuffle,
      suggestedIds: state.suggestedIds,
      muted: state.muted,
      volume: state.volume,
      rate: state.rate,
    );
    _syncShuffleOrder(force: true);
    try {
      await _engine.pause();
    } catch (error) {
      // Un moteur qui refuse de se taire reste un échec typé, jamais une
      // exception asynchrone non traitée.
      if (!ref.mounted) return;
      _fail(error);
    }
  }

  /// Saute à la piste [index] de la file et la joue.
  Future<void> playAt(int index) async {
    if (_remote case final send?) {
      send({'do': 'playAt', 'index': index});
      return;
    }
    if (index < 0 || index >= state.queue.length) return;
    await _play(state.queue[index], queue: state.queue, currentIndex: index);
  }

  /// Piste suivante selon `repeatMode`/`shuffle` ; en fin de file avec
  /// répétition éteinte, la lecture est arrêtée (pause), jamais rebouclée.
  Future<void> next() async {
    if (_remote case final send?) {
      send({'do': 'next'});
      return;
    }
    final target = _peekNext();
    if (target == null) {
      if (state.song != null) {
        _playIntent = false;
        try {
          await _engine.pause();
        } catch (error) {
          _fail(error);
        }
      }
      return;
    }
    await _play(state.queue[target], queue: state.queue, currentIndex: target);
  }

  /// Piste précédente : `one` relance la piste courante ; au-delà de 3 s,
  /// retour au début de la piste ; sinon la piste d'avant (wrap en `all`),
  /// ou simple retour à zéro en `off`.
  Future<void> previous() async {
    if (_remote case final send?) {
      send({'do': 'previous'});
      return;
    }
    final queue = state.queue;
    final current = state.currentIndex;
    if (queue.isEmpty || current == null || state.song == null) return;

    if (state.position > const Duration(seconds: 3)) {
      await seekTo(Duration.zero);
      return;
    }
    if (state.repeatMode == RepeatMode.one) {
      await _play(queue[current], queue: queue, currentIndex: current);
      return;
    }

    int? target;
    if (state.shuffle && _shuffleOrder != null) {
      final order = _shuffleOrder!;
      final pos = order.indexOf(current);
      if (pos > 0) {
        target = order[pos - 1];
      } else if (state.repeatMode == RepeatMode.all) {
        target = order[order.length - 1];
      }
    } else if (current > 0) {
      target = current - 1;
    } else if (state.repeatMode == RepeatMode.all) {
      target = queue.length - 1;
    }

    if (target == null) {
      // Début de file, répétition éteinte : retour au début, sans invention.
      await seekTo(Duration.zero);
      return;
    }
    await _play(queue[target], queue: queue, currentIndex: target);
  }

  /// Fixe le mode de répétition.
  void setRepeatMode(RepeatMode mode) {
    if (_remote case final send?) {
      send({'do': 'repeat', 'mode': mode.name});
      return;
    }
    state = state.copyWith(repeatMode: mode);
  }

  /// Cycle : `off → all → one → off`.
  void cycleRepeatMode() => setRepeatMode(state.repeatMode.next);

  /// Active ou désactive le mélange. L'activation tire une nouvelle
  /// permutation depuis [shuffleRandomProvider] (semable en test) ; la piste
  /// courante reste courante. L'activation conserve l'aléatoire intelligent
  /// s'il est en service ; la désactivation retire ses suggestions.
  void setShuffle(bool enabled) {
    if (enabled == state.shuffle) return;
    if (_remote case final send?) {
      send({'do': 'shuffle', 'value': enabled});
      return;
    }
    if (!enabled) _dropSuggestions();
    state = state.copyWith(shuffle: enabled, smartShuffle: false);
    _syncShuffleOrder();
  }

  /// Active ou désactive l'aléatoire intelligent (voir `smart_shuffle.dart`).
  /// Désactivé, l'aléatoire simple reste en service.
  void setSmartShuffle(bool enabled) {
    if (enabled == state.smartShuffle) return;
    if (_remote case final send?) {
      send({'do': 'smartShuffle', 'value': enabled});
      return;
    }
    if (!enabled) _dropSuggestions();
    state = state.copyWith(
      shuffle: enabled || state.shuffle,
      smartShuffle: enabled,
    );
    _syncShuffleOrder(force: true);
    unawaited(_addSuggestions());
  }

  /// Cycle du bouton : ordre de la file → aléatoire → intelligent → ordre.
  void cycleShuffle() {
    if (!state.shuffle) {
      setShuffle(true);
    } else if (!state.smartShuffle) {
      setSmartShuffle(true);
    } else {
      setShuffle(false);
    }
  }

  /// Mêle des suggestions à la suite de la file. Sans effet hors aléatoire
  /// intelligent ; une panne du catalogue laisse la file telle quelle.
  Future<void> _addSuggestions() async {
    final request = ++_suggestionRequest;
    if (!state.smartShuffle || state.song == null) return;
    final upcoming = state.upcoming;
    final List<Song> found;
    try {
      found = await ref.read(suggestionSourceProvider)([
        state.song!,
        for (final i in upcoming) state.queue[i],
      ], limit: suggestionCount(upcoming.length));
    } catch (error) {
      debugPrint('[anymusic][controller] suggestions indisponibles : $error');
      return;
    }
    if (!ref.mounted || request != _suggestionRequest) return;

    final known = {for (final song in state.queue) songFingerprint(song)};
    final ids = {for (final song in state.queue) song.id};
    final added = [
      for (final song in found)
        if (ids.add(song.id) && known.add(songFingerprint(song))) song,
    ];
    final order = _shuffleOrder;
    if (added.isEmpty || order == null) return;
    final start = state.queue.length;
    final rest = state.upcoming;
    state = state.copyWith(
      queue: List<Song>.unmodifiable([...state.queue, ...added]),
      suggestedIds: {...state.suggestedIds, for (final song in added) song.id},
    );
    _setShuffleOrder([
      ...order.take(order.length - rest.length),
      ...weave(rest, [for (var i = 0; i < added.length; i++) start + i]),
    ]);
  }

  /// Retire de la file les suggestions, sauf celle en cours de lecture.
  void _dropSuggestions() {
    _suggestionRequest++;
    if (state.suggestedIds.isEmpty) return;
    final current = state.currentIndex;
    final kept = [
      for (var i = 0; i < state.queue.length; i++)
        if (i == current || !state.suggestedIds.contains(state.queue[i].id)) i,
    ];
    state = state.copyWith(
      queue: List<Song>.unmodifiable([for (final i in kept) state.queue[i]]),
      currentIndex: current == null ? null : kept.indexOf(current),
      suggestedIds: const {},
    );
  }

  /// Reconstruit l'ordre mélangé si la file a changé (ou si [force]) :
  /// la piste courante ouvre le parcours, les autres sont tirées au sort
  /// depuis [shuffleRandomProvider] — déterministe sous graine en test.
  /// Une simple avance (même file) ne remélange jamais.
  void _syncShuffleOrder({bool force = false}) {
    final queue = state.queue;
    if (!state.shuffle || queue.isEmpty) {
      if (state.playOrder != null) state = state.copyWith(clearPlayOrder: true);
      _shuffleOrderQueue = null;
      return;
    }
    if (!force &&
        _shuffleOrder != null &&
        _sameQueue(_shuffleOrderQueue, queue)) {
      return;
    }
    final index = state.currentIndex;
    final current = index != null && index < queue.length ? index : null;
    final random = ref.read(shuffleRandomProvider);
    if (state.smartShuffle) {
      _setShuffleOrder(spreadOrder(queue, first: current, random: random));
      return;
    }
    final rest = <int>[
      for (var i = 0; i < queue.length; i++)
        if (i != current) i,
    ];
    for (var i = rest.length - 1; i > 0; i--) {
      final j = random.nextInt(i + 1);
      final tmp = rest[i];
      rest[i] = rest[j];
      rest[j] = tmp;
    }
    _setShuffleOrder([?current, ...rest]);
  }

  /// Égalité de contenu entre la file mémorisée par l'ordre mélangé et la
  /// file courante (élément par élément, aucune allocation).
  bool _sameQueue(List<Song>? remembered, List<Song> queue) {
    if (remembered == null || remembered.length != queue.length) return false;
    for (var i = 0; i < queue.length; i++) {
      if (remembered[i] != queue[i]) return false;
    }
    return true;
  }

  /// Insère l'index [at] dans l'ordre mélangé, juste après la piste courante
  /// (à la fin si rien ne joue) : les index sont re-basés, le reste du
  /// parcours est préservé — une insertion ne remélange pas la file.
  void _shuffleInsert(int at) {
    final order = _shuffleOrder;
    if (order == null) return;
    final shifted = <int>[
      for (final i in order)
        if (i >= at) i + 1 else i,
    ];
    final current = state.currentIndex;
    final pos = current == null ? shifted.length - 1 : shifted.indexOf(current);
    shifted.insert(pos < 0 ? shifted.length : pos + 1, at);
    _setShuffleOrder(shifted);
  }

  /// Retire l'index [index] de l'ordre mélangé, en re-basant les index
  /// supérieurs : le parcours reste cohérent avec la file publiée.
  void _shuffleRemove(int index) {
    final order = _shuffleOrder;
    if (order == null) return;
    _setShuffleOrder([
      for (final i in order)
        if (i != index) i > index ? i - 1 : i,
    ]);
  }

  /// La file a été réordonnée : chaque index de l'ordre mélangé suit son
  /// morceau. L'ordre d'écoute, lui, ne change pas.
  void _shuffleReorder(int oldIndex, int newIndex) {
    final order = _shuffleOrder;
    if (order == null) return;
    _setShuffleOrder([
      for (final i in order)
        if (i == oldIndex)
          newIndex
        else if (oldIndex < i && i <= newIndex)
          i - 1
        else if (newIndex <= i && i < oldIndex)
          i + 1
        else
          i,
    ]);
  }

  /// Déplace un morceau à venir : [from] et [to] sont des rangs dans
  /// [PlayerState.upcoming]. En aléatoire, seul l'ordre d'écoute bouge.
  Future<void> moveUpcoming(int from, int to) async {
    if (_remote case final send?) {
      send({'do': 'move', 'from': from, 'to': to});
      return;
    }
    final upcoming = state.upcoming;
    if (from < 0 || from >= upcoming.length) return;
    if (to < 0 || to >= upcoming.length || from == to) return;
    final order = _shuffleOrder;
    if (order == null) {
      await reorderQueue(upcoming[from], upcoming[to]);
      return;
    }
    final moved = List<int>.of(upcoming);
    moved.insert(to, moved.removeAt(from));
    _setShuffleOrder([...order.take(order.length - upcoming.length), ...moved]);
  }

  /// Index suivant dans la file, ou `null` si la lecture doit s'arrêter.
  int? _peekNext() {
    final queue = state.queue;
    if (queue.isEmpty) return null;
    final current = state.currentIndex ?? 0;
    switch (state.repeatMode) {
      case RepeatMode.one:
        return current < queue.length ? current : null;
      case RepeatMode.all:
        if (state.shuffle && _shuffleOrder != null) {
          final pos = _shuffleOrder!.indexOf(current);
          if (pos < 0) return null;
          return _shuffleOrder![(pos + 1) % queue.length];
        }
        if (queue.isEmpty) return null;
        return (current + 1) % queue.length;
      case RepeatMode.off:
        if (state.shuffle && _shuffleOrder != null) {
          final pos = _shuffleOrder!.indexOf(current);
          if (pos < 0 || pos + 1 >= _shuffleOrder!.length) return null;
          return _shuffleOrder![pos + 1];
        }
        final candidate = current + 1;
        return candidate < queue.length ? candidate : null;
    }
  }

  /// Auto-avance à la fin de piste (`ProcessingState.completed`) selon
  /// `repeatMode`. Jamais d'avance au-delà de la file : `off` s'arrête.
  ///
  /// Minuteur « fin du titre » : le suivant est préparé, en pause.
  Future<void> _autoAdvanceOnCompleted(int generation) async {
    // Course avec une action utilisateur : l'événement a vieilli.
    if (generation != _generation) return;
    final stop = state.stopAtTrackEnd;
    if (stop) state = state.copyWith(stopAtTrackEnd: false);
    final target = _peekNext();
    if (target == null) return;
    if (target < 0 || target >= state.queue.length) return;
    await _play(
      state.queue[target],
      queue: state.queue,
      currentIndex: target,
      autoPlay: !stop,
    );
  }

  /// Index d'insertion de `playNext`, cohérent avec l'ordre mélangé.
  int _insertionIndex() {
    final currentIndex = state.currentIndex;
    if (currentIndex == null) return state.queue.length;
    if (state.shuffle && _shuffleOrder != null) {
      final pos = _shuffleOrder!.indexOf(currentIndex);
      if (pos >= 0 && pos + 1 < _shuffleOrder!.length) {
        return _shuffleOrder![pos + 1];
      }
      return state.queue.length;
    }
    return currentIndex + 1;
  }

  /// Bascule lecture/pause. Neutre hors `paused`/`playing`/`completed` :
  /// les contrôles correspondants sont désactivés à l'écran. Une exception
  /// du moteur (course de démontage, démontage natif) devient un échec
  /// typé : l'UI n'attend jamais le Future, aucune erreur asynchrone ne
  /// doit s'échapper.
  Future<void> togglePlayPause() async {
    if (_remote case final send?) {
      // L'intention, pas une bascule : l'autre a pu changer entre-temps.
      final play = state.status != PlayerStatus.playing;
      if (state.status == PlayerStatus.idle ||
          state.status == PlayerStatus.failed) {
        return;
      }
      send({'do': 'playing', 'value': play});
      if (state.status != PlayerStatus.loading) {
        _advanceRemote();
        state = state.copyWith(
          status: play ? PlayerStatus.playing : PlayerStatus.paused,
        );
      }
      return;
    }
    try {
      switch (state.status) {
        case PlayerStatus.playing:
          _playIntent = false;
          await _engine.pause();
        case PlayerStatus.paused:
        case PlayerStatus.completed:
          final openedAt = _streamOpenedAt;
          if (openedAt != null &&
              DateTime.now().difference(openedAt) >=
                  ref.read(staleStreamAfterProvider)) {
            if (state.status == PlayerStatus.completed) {
              state = state.copyWith(position: Duration.zero);
            }
            await retry();
            return;
          }
          _playIntent = true;
          if (state.status == PlayerStatus.completed) {
            // Fin de piste : rejouer depuis le début, jamais au milieu du néant.
            await _engine.seek(Duration.zero);
          }
          await _engine.play();
        case PlayerStatus.idle:
        case PlayerStatus.failed:
          break;
        case PlayerStatus.loading:
          // Reprise différée : l'intention est mémorisée et appliquée dès
          // que le moteur publie `ready` (voir écoute processingState ci-dessous).
          _playIntent = true;
          break;
      }
    } catch (error) {
      // Frontière : l'intention échoue → échec typé unique ([_fail]),
      // jamais d'exception propagée ni de publication en double.
      _fail(error);
    }
  }

  /// Positionne la lecture à [position], bornée à `[0, durée]`. Même
  /// discipline que [togglePlayPause] : un moteur qui rejette devient un
  /// échec typé, pas une exception asynchrane non traitée.
  Future<void> seekTo(Duration position) async {
    if (state.song == null ||
        (_remote == null &&
            (_processing == PlaybackProcessingState.idle ||
                _processing == PlaybackProcessingState.loading))) {
      return;
    }
    var bounded = position < Duration.zero ? Duration.zero : position;
    final max = state.duration;
    if (max != null && bounded > max) bounded = max;
    if (_remote case final send?) {
      send({'do': 'seek', 'ms': bounded.inMilliseconds});
      _remoteSeekUntil = DateTime.now().add(const Duration(seconds: 1));
      _remoteClock.reset();
      state = state.copyWith(position: bounded);
      return;
    }
    try {
      await _engine.seek(bounded);
    } catch (error) {
      _fail(error);
    }
  }

  /// Coupe le son ou le rétablit (bouton muet). Même discipline que
  /// [togglePlayPause] : l'état n'est publié qu'après succès moteur, un
  /// rejet devient un échec typé.
  Future<void> toggleMute() async {
    final target = !state.muted;
    if (_remote case final send?) {
      send({'do': 'muted', 'value': target});
      state = state.copyWith(muted: target);
      return;
    }
    try {
      await _engine.setMuted(target);
    } catch (error) {
      _fail(error);
      return;
    }
    if (!ref.mounted) return;
    state = state.copyWith(muted: target);
  }

  /// Avance ou recule de [delta] dans le morceau.
  Future<void> skip(Duration delta) => seekTo(state.position + delta);

  /// Volume de l'app, borné à 0..1. Monter le son rétablit un son coupé.
  Future<void> setVolume(double volume) async {
    final target = volume.clamp(0.0, 1.0).toDouble();
    if (_remote case final send?) {
      send({'do': 'volume', 'value': target});
      state = state.copyWith(volume: target, muted: state.muted && target == 0);
      return;
    }
    if (state.muted && target > 0) await toggleMute();
    try {
      await _engine.setVolume(target);
    } catch (error) {
      _fail(error);
      return;
    }
    if (ref.mounted) state = state.copyWith(volume: target);
  }

  /// Vitesse de lecture, bornée à [minRate]..[maxRate].
  Future<void> setRate(double rate) async {
    final target = rate.clamp(minRate, maxRate).toDouble();
    if (_remote case final send?) {
      send({'do': 'rate', 'value': target});
      return;
    }
    // Annoncée avant d'être appliquée : deux changements rapprochés
    // finiraient sinon sur le premier.
    state = state.copyWith(rate: target);
    try {
      await _engine.setRate(target);
    } catch (error) {
      _fail(error);
    }
  }

  static const double minRate = 0.5;
  static const double maxRate = 2;

  void setStopAtTrackEnd(bool value) {
    if (_remote case final send?) {
      send({'do': 'stopAtTrackEnd', 'value': value});
      return;
    }
    state = state.copyWith(stopAtTrackEnd: value);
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
  ///
  /// Sur `PlaybackFailure(unknown)` (échec transitoire type réseau), le
  /// contrôleur absorbe l'échec jusqu'à 2 fois : il relance la séquence de
  /// lecture (ré-résolution + ré-ouverture + seek position) sans afficher
  /// l'erreur. Au 3e échec consécutif, l'échec est publié et l'utilisateur
  /// peut réessayer manuellement. Le compteur est remis à 0 quand la lecture
  /// reprend normalement (état `ready` + `playing` SANS reprise en cours)
  /// ou sur reprise manuelle.
  ///
  /// [allowAutoRetry] : si `false`, l'échec est publié immédiatement même
  /// s'il est transitoire (utilisé pour les erreurs d'opérations contrôleur
  /// comme seekTo, toggleMute, qui ne doivent pas déclencher de reprise auto).
  void _onEngineFailure(Failure failure, {bool allowAutoRetry = true}) {
    if (!ref.mounted) return;

    // Échec transitoire ? (réseau : `PlaybackFailure(unknown)`,
    // `NoConnectionFailure`, `TimeoutFailure`, `RateLimitedFailure`,
    // `StreamFailure(network)`). `decode` et `interruption` sont des vrais
    /// échecs → affichage immédiat.
    final isTransient = switch (failure) {
      PlaybackFailure(reason: PlaybackFailureReason.unknown) => true,
      NoConnectionFailure() => true,
      TimeoutFailure() => true,
      RateLimitedFailure() => true,
      StreamFailure(reason: StreamFailureReason.network) => true,
      _ => false,
    };

    if (allowAutoRetry &&
        isTransient &&
        _transientRetryCount < 2 &&
        !_inTransientRecovery) {
      _transientRetryCount++;
      _inTransientRecovery = true;
      // Mémoriser la génération courante pour la vérifier dans le callback.
      _scheduledRetryGeneration = _generation;
      debugPrint(
        '[anymusic][controller] échec transitoire absorbé '
        '(budget=$_transientRetryCount/2) : reprise auto '
        'position=${state.position} morceau=${state.song?.title}',
      );

      // Re-lance la séquence après le délai (0 en test, 1s en prod).
      final delay = ref.read(autoRetryDelayProvider);
      Future.delayed(delay, () {
        if (!ref.mounted) return;
        // Vérification : la reprise planifiée est-elle toujours d'actualité ?
        // Si un nouveau morceau a été demandé (_generation a changé), on annule.
        if (_scheduledRetryGeneration != _generation) {
          _scheduledRetryGeneration = null;
          return;
        }
        _scheduledRetryGeneration = null;
        _inTransientRecovery = false;
        _retryCurrentTrack();
      });
      return;
    }

    // Budget épuisé ou vrai échec : publication.
    debugPrint(
      '[anymusic][controller] échec moteur PUBLIÉ: $failure '
      'position=${state.position} morceau=${state.song?.title} '
      '(transitoire=$isTransient, retryCount=$_transientRetryCount)',
    );
    _processing = PlaybackProcessingState.failed;
    _playing = false;
    _playIntent = false;
    _transientRetryCount =
        0; // reset sur échec publié (réessaie manuel repart à 0)
    _inTransientRecovery = false;
    _autoRetryInProgress = false;
    _scheduledRetryGeneration = null;
    state = state.copyWith(status: PlayerStatus.failed, failure: failure);
  }

  /// Relance la lecture du morceau courant : ré-résolution + ré-ouverture + seek.
  /// Utilisé par l'auto-reprise (échec transitoire) — pas le retry manuel.
  Future<void> _retryCurrentTrack() async {
    final song = state.song;
    final queue = state.queue;
    if (song == null) return;
    final position = state.position;
    final index = state.currentIndex ?? 0;
    _autoRetryInProgress = true;
    debugPrint(
      '[anymusic][controller] _retryCurrentTrack "$song" '
      'pos=$position idx=$index (autoRetryInProgress=true)',
    );
    await _play(
      song,
      queue: queue.isEmpty
          ? List<Song>.unmodifiable([song])
          : List<Song>.unmodifiable(queue),
      currentIndex: index,
      startPosition: position,
      resetTransientBudget: false,
    );
  }

  /// Échec au cours d'une séquence [playSong] (résolution ou ouverture) :
  /// tout objet non-[Failure] devient un échec de lecture non classé, sans
  /// jamais lever au-delà de la frontière.
  void _fail(Object error) {
    // Journal de diagnostic : erreur brute avant classification.
    debugPrint(
      '[anymusic][controller] _fail brut: ${error.runtimeType} '
      '$error',
    );
    final failure = error is Failure
        ? error
        : const PlaybackFailure(PlaybackFailureReason.unknown);
    // Erreur d'opération contrôleur (seekTo, toggleMute, etc.) : pas de reprise auto.
    _onEngineFailure(failure, allowAutoRetry: false);
  }

  /// Une génération n'a le droit de publier ni d'agir que si elle est la
  /// courante et que le contrôleur est toujours monté.
  bool _isCurrent(int generation) => ref.mounted && generation == _generation;

  /// Les événements moteur ne s'appliquent que si la piste ouverte sur le
  /// moteur (`_openGeneration`) est bien celle de la génération courante :
  /// une piste supplantée par un changement de morceau n'a aucun droit sur
  /// le nouvel état (position, durée, lecture, traitement, erreur).
  bool get _holdsCurrentTrack =>
      ref.mounted && _openGeneration != null && _openGeneration == _generation;
}
