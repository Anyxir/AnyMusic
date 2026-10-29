/// Écrivain de checkpoint (spec D4, plan T5) : observe le contrôleur du
/// lecteur et persiste un [PlaybackCheckpoint] **une fois par transition** —
/// changement de morceau, de file, de mode, pause/lecture, **et seek** —
/// jamais à chaque tick de position.
///
/// Le writer ne détecte pas les commandes : il observe l'état publié par
/// [PlayerNotifier] et écrit quand ce qui compte pour un replay change.
/// Trois décisions, indépendantes et pures (aucune ne court-circuite
/// l'autre), un seul bit d'écriture par état (jamais de double écriture
/// pour une même transition) :
///
/// 1. **signature de checkpoint** : morceau, file, index, mode de répétition,
///    ordre mélangé — le cœur de l'instantané ;
/// 2. **saut de position** : un déplacement de plus de [_kSeekJumpThreshold]
///    ou tout recul vaut seek (un tick de moteur avance de ~250 ms à 1 s et
///    ne recule jamais) — c'est le signal spec D4 « un seek suivi d'un kill
///    restaure la position visée ». *Limite assumée* : un seek avant de moins
///    de 2 s n'est pas saisi à l'instant ; la position restaurée reste alors
///    décalée d'au plus ce seuil (le tick suivant ne la corrige pas — les
///    ticks n'écrivent pas) ;
/// 3. **transition pause ↔ lecture** : en pause plus aucun tick ne vient
///    rafraîchir la position, l'instantané doit capter l'instant. Seuls les
///    états « stables » (lecture/pause) participent : `loading` est la
///    poursuite d'une commande déjà écrite, `completed`/`failed` arrivent
///    avec leur propre écriture de signature.
///
/// Une file vide (ou un index `null`) n'écrit **jamais** : rien n'est
/// restaurable, et un instantané illisible ne servirait qu'à écraser un
/// dernier état exploitable.
///
/// Les écritures sont **sérialisées** : deux transitions rapprochées ne
/// peuvent pas inverser leur ordre sur le stockage (dernière valeur gagne,
/// dans le bon sens).
library;

import 'dart:async';

import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Seuil d'un saut de position compté comme seek (spec D4).
///
/// Le vrai moteur (media_kit) publie la position ~toutes les 250 ms à 1 s ;
/// un déplacement de 2 s entre deux états n'est donc jamais un tick normal.
const Duration _kSeekJumpThreshold = Duration(seconds: 2);

/// Observe [playerControllerProvider] et persiste l'instantané de lecture.
class CheckpointWriter {
  /// Un writer branché sur le contrôleur lu dans [container], qui persiste
  /// via [prefs]. Monté à la composition (isole d'app comme isole
  /// d'arrière-plan — l'abonnement vit le temps de l'isole).
  CheckpointWriter({required this.container, required this.prefs});

  /// Container dont le contrôleur lecteur est observé.
  final ProviderContainer container;

  /// Préférences de destination (injectées : testable avec un store compteur).
  final SharedPreferences prefs;

  /// Dernier état observé — base de toutes les décisions de transition.
  PlayerState? _previous;

  /// Dernière position observée — sert à distinguer un saut (seek) d'un tick.
  Duration? _lastPosition;

  /// Chaîne d'écritures : chaque écriture attend la précédente (ordre garanti).
  Future<void> _writes = Future<void>.value();

  ProviderSubscription<PlayerState>? _subscription;

  /// Commence l'observation du contrôleur. Idempotent.
  void start() {
    if (_subscription != null) return;
    _subscription = container.listen(playerControllerProvider, (prev, next) {
      _onState(next);
    });
  }

  /// Arrête l'observation, puis laisse les écritures en vol se terminer.
  Future<void> dispose() async {
    final subscription = _subscription;
    _subscription = null;
    // `ProviderSubscription.close()` est synchrone (retour `void`) en
    // Riverpod 3.x : rien à attendre ici, seulement la chaîne d'écritures.
    subscription?.close();
    await _writes;
  }

  /// Un état reçu : les trois décisions sont évaluées systématiquement
  /// (aucune n'a le droit d'empêcher la suivante), puis une seule écriture
  /// au plus est enfilee. La position mémorisée suit **toujours** l'état
  /// reçu, écrit ou non — sinon les ticks s'accumuleraient et finiraient
  /// par ressembler à un saut.
  void _onState(PlayerState state) {
    final previous = _previous;
    final previousPosition = _lastPosition;
    _previous = state;
    _lastPosition = state.position;

    // Rien de restaurable : jamais d'écriture (spec D4, lecture fantôme).
    if (state.queue.isEmpty || state.currentIndex == null) return;

    final seek =
        previousPosition != null && _isSeek(previousPosition, state.position);
    if (!_isSignatureChanged(previous, state) &&
        !seek &&
        !_isPauseTransition(previous, state)) {
      return;
    }
    _writes = _writes.then((_) => _save(state));
  }

  /// Persiste l'instantané de [state] (une seule valeur JSON, spec D4).
  Future<void> _save(PlayerState state) async {
    final checkpoint = PlaybackCheckpoint(
      queue: state.queue,
      currentIndex: state.currentIndex!,
      position: state.position,
      repeatMode: state.repeatMode,
      shuffle: state.shuffle,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await checkpoint.save(prefs);
  }

  /// Un saut de position entre [from] et [to] vaut seek : au-delà du seuil,
  /// ou tout recul (un tick ne recule jamais).
  static bool _isSeek(Duration from, Duration to) =>
      to < from || to - from > _kSeekJumpThreshold;

  /// La signature de checkpoint (ce qui compte au replay) a-t-elle changé
  /// depuis le dernier état observé ? Comparée par valeur, file incluse.
  ///
  /// Le premier état observé avec une file non vide est une transition
  /// (reprise d'une session existante, montage du writer en cours de
  /// lecture).
  static bool _isSignatureChanged(PlayerState? previous, PlayerState state) {
    if (previous == null) return true;
    return previous.song?.id != state.song?.id ||
        !_sameQueue(previous.queue, state.queue) ||
        previous.currentIndex != state.currentIndex ||
        previous.repeatMode != state.repeatMode ||
        previous.shuffle != state.shuffle;
  }

  /// Transition pause ↔ lecture : le moment d'écriture spec D4 où plus
  /// aucun tick ne vient rafraîchir la position.
  static bool _isPauseTransition(PlayerState? previous, PlayerState state) {
    if (previous == null) return false;
    return _isStable(previous.status) &&
        _isStable(state.status) &&
        previous.status != state.status;
  }

  /// Les deux états « stables » du lecteur (spec §8.2).
  static bool _isStable(PlayerStatus status) =>
      status == PlayerStatus.playing || status == PlayerStatus.paused;

  /// Égalité de contenu entre deux files (aucune allocation).
  static bool _sameQueue(List<Song> a, List<Song> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
