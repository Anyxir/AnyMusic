/// Modèle d'état du lecteur : l'état de traitement du moteur, le statut
/// affichable, et la valeur immuable [PlayerState] qui les porte.
///
/// Dart pur : ni Flutter, ni media_kit — la garde
/// `test/architecture/domain_is_pure_test.dart` le vérifie. Sans Flutter,
/// l'annotation `@immutable` de `foundation` n'est pas disponible ici : le
/// caractère immuable est garanti par des champs `final` et l'égalité de
/// valeur écrite à la main (le type n'est jamais étendu hors de ce fichier).
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/domain/models/song.dart';

/// État de traitement du moteur, tel que publié par un [PlaybackEngine].
///
/// C'est le vocabulaire du contrat : `ready` couvre à la fois la lecture en
/// cours et la pause (le booléen [PlaybackEngine.playing] départage). Le
/// découpage en `playing`/`paused` côté affichage est porté par
/// [PlayerStatus], dérivé par le contrôleur — jamais par le moteur.
enum PlaybackProcessingState {
  /// Aucune piste ouverte.
  idle,

  /// Ouverture / chargement / tamponnage d'une piste.
  loading,

  /// Piste prête : lecture en cours ou en pause selon `playing`.
  ready,

  /// Fin de piste atteinte.
  completed,

  /// Échec de lecture (décodage, flux illisible…).
  failed,
}

/// Mode de répétition de la file d'attente (spec §8.2 : off / all / one).
///
/// Dart pur, comme tout le modèle du domaine. La sémantique exacte de
/// chaque mode (wrap sur la fin de file, relance de la piste courante) est
/// portée par le contrôleur lecteur — ici n'est que le vocabulaire.
enum RepeatMode {
  /// Pas de répétition : en fin de file, la lecture s'arrête (pas de wrap).
  off,

  /// La fin de file reboucle sur le début.
  all,

  /// La piste courante se répète (réouverture) avant toute avance.
  one;

  /// Mode suivant du cycle `off → all → one → off`.
  RepeatMode get next => switch (this) {
    RepeatMode.off => RepeatMode.all,
    RepeatMode.all => RepeatMode.one,
    RepeatMode.one => RepeatMode.off,
  };
}

/// Statut affichable du lecteur : la dérivation [PlaybackProcessingState] ×
/// `playing` opérée par le contrôleur, dans le vocabulaire de la spec §8.2
/// (idle → loading → playing → paused → completed → failed).
enum PlayerStatus {
  /// Aucun morceau en lecture.
  idle,

  /// Morceau choisi, flux en cours de résolution ou d'ouverture.
  loading,

  /// Lecture en cours.
  playing,

  /// Lecture en pause.
  paused,

  /// Fin de piste atteinte (relance possible).
  completed,

  /// Échec : voir [PlayerState.failure] pour le motif typé.
  failed,
}

/// État immuable du lecteur, piloté entièrement par le contrôleur.
///
/// Une seule valeur d'état par morceau (spec §8.2) : le morceau courant, la
/// file d'attente, la position, la durée, le statut affichable, le mode de
/// répétition, l'ordre aléatoire et l'échec typé s'il y en a un.
/// Égalité de valeur sur tous les champs : deux états identiques ne
/// reconstruisent aucun abonné.
class PlayerState {
  /// État de [song] au statut [status], dans la file [queue].
  ///
  /// Invariants (maintenus par le contrôleur, jamais violés par ce modèle) :
  /// - [currentIndex] est l'index de [song] dans [queue] quand le morceau
  ///   courant fait partie de la file, `null` sinon (aucune file, morceau
  ///   retiré de la file, ou rien en lecture) ;
  /// - [queue] est immuable : aucune opération ne la mute sur place, chaque
  ///   opération publie une nouvelle liste.
  const PlayerState({
    this.song,
    this.status = PlayerStatus.idle,
    this.position = Duration.zero,
    this.duration,
    this.failure,
    this.queue = const [],
    this.currentIndex,
    this.repeatMode = RepeatMode.off,
    this.shuffle = false,
    this.smartShuffle = false,
    this.playOrder,
    this.suggestedIds = const {},
    this.muted = false,
    this.volume = 1,
    this.rate = 1,
    this.stopAtTrackEnd = false,
    this.remote,
  });

  /// Morceau en lecture ; `null` tant qu'aucun morceau n'a été choisi.
  final Song? song;

  /// Statut affichable (dérivé du moteur par le contrôleur).
  final PlayerStatus status;

  /// Position de lecture courante.
  final Duration position;

  /// Durée réelle du média, si le moteur (ou le catalogue) l'a donnée ;
  /// `null` sinon — jamais une durée inventée.
  final Duration? duration;

  /// Échec typé quand [status] est [PlayerStatus.failed] ; `null` sinon.
  final Failure? failure;

  /// File d'attente immuable ; vide tant qu'aucune file n'a été constituée.
  final List<Song> queue;

  /// Index de [song] dans [queue], ou `null` (voir invariant du modèle).
  final int? currentIndex;

  /// Mode de répétition de la file.
  final RepeatMode repeatMode;

  /// Ordre de lecture aléatoire actif (le contrôleur en porte l'ordre
  /// concret, déterministe sous graine injectée).
  final bool shuffle;

  /// Lecture aléatoire intelligente : artistes espacés et suggestions mêlées
  /// à la file. Implique [shuffle].
  final bool smartShuffle;

  /// Ordre réel de lecture en aléatoire : index de [queue], dans l'ordre où
  /// ils passent. `null` hors aléatoire (la file se lit alors telle quelle).
  final List<int>? playOrder;

  /// Identifiants des morceaux de [queue] ajoutés par [smartShuffle].
  final Set<String> suggestedIds;

  /// Index de [queue] encore à jouer après le morceau courant, dans l'ordre
  /// réel de lecture.
  List<int> get upcoming {
    final order = playOrder;
    final current = currentIndex;
    if (order == null || order.length != queue.length) {
      return [for (var i = (current ?? -1) + 1; i < queue.length; i++) i];
    }
    final at = current == null ? -1 : order.indexOf(current);
    return order.sublist(at + 1);
  }

  /// Son coupé (bouton muet) — commande moteur [PlaybackEngine.setMuted],
  /// défaut : le son passe.
  final bool muted;

  /// Volume de l'app, de 0 à 1.
  final double volume;

  /// Vitesse de lecture (1 = normale).
  final double rate;

  /// Minuteur de veille « fin du titre » : le suivant est préparé en pause.
  final bool stopAtTrackEnd;

  /// Nom de l'appareil qui joue à notre place : cet état est alors le sien et
  /// les commandes lui sont envoyées. `null` : la musique sort d'ici.
  final String? remote;

  /// Copie avec les champs donnés (les autres sont conservés).
  PlayerState copyWith({
    Song? song,
    PlayerStatus? status,
    Duration? position,
    Duration? duration,
    Failure? failure,
    List<Song>? queue,
    int? currentIndex,
    RepeatMode? repeatMode,
    bool? shuffle,
    bool? smartShuffle,
    List<int>? playOrder,
    Set<String>? suggestedIds,
    bool? muted,
    double? volume,
    double? rate,
    bool? stopAtTrackEnd,
    String? remote,
    bool clearDuration = false,
    bool clearFailure = false,
    bool clearCurrentIndex = false,
    bool clearPlayOrder = false,
    bool clearRemote = false,
  }) {
    return PlayerState(
      song: song ?? this.song,
      status: status ?? this.status,
      position: position ?? this.position,
      duration: clearDuration ? null : (duration ?? this.duration),
      failure: clearFailure ? null : (failure ?? this.failure),
      queue: queue ?? this.queue,
      currentIndex: clearCurrentIndex
          ? null
          : (currentIndex ?? this.currentIndex),
      repeatMode: repeatMode ?? this.repeatMode,
      shuffle: shuffle ?? this.shuffle,
      smartShuffle: smartShuffle ?? this.smartShuffle,
      playOrder: clearPlayOrder ? null : (playOrder ?? this.playOrder),
      suggestedIds: suggestedIds ?? this.suggestedIds,
      muted: muted ?? this.muted,
      volume: volume ?? this.volume,
      rate: rate ?? this.rate,
      stopAtTrackEnd: stopAtTrackEnd ?? this.stopAtTrackEnd,
      remote: clearRemote ? null : (remote ?? this.remote),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerState &&
      runtimeType == other.runtimeType &&
      other.song == song &&
      other.status == status &&
      other.position == position &&
      other.duration == duration &&
      other.failure == failure &&
      _listEquals(other.queue, queue) &&
      other.currentIndex == currentIndex &&
      other.repeatMode == repeatMode &&
      other.shuffle == shuffle &&
      other.smartShuffle == smartShuffle &&
      _sameOrder(other.playOrder, playOrder) &&
      other.suggestedIds.length == suggestedIds.length &&
      other.suggestedIds.containsAll(suggestedIds) &&
      other.muted == muted &&
      other.volume == volume &&
      other.rate == rate &&
      other.stopAtTrackEnd == stopAtTrackEnd &&
      other.remote == remote;

  @override
  int get hashCode => Object.hash(
    song,
    status,
    position,
    duration,
    failure,
    Object.hashAll(queue),
    currentIndex,
    repeatMode,
    shuffle,
    smartShuffle,
    playOrder == null ? null : Object.hashAll(playOrder!),
    Object.hashAllUnordered(suggestedIds),
    muted,
    volume,
    rate,
    stopAtTrackEnd,
    remote,
  );

  @override
  String toString() =>
      'PlayerState('
      'song: ${song?.title}, '
      'status: $status, '
      'position: $position, '
      'duration: $duration, '
      'failure: $failure, '
      'queue: ${queue.length} piste(s), '
      'currentIndex: $currentIndex, '
      'repeatMode: $repeatMode, '
      'shuffle: $shuffle, '
      'smartShuffle: $smartShuffle, '
      'muted: $muted, '
      'volume: $volume, '
      'rate: $rate, '
      'stopAtTrackEnd: $stopAtTrackEnd, '
      'remote: $remote)';
}

bool _sameOrder(List<int>? a, List<int>? b) =>
    identical(a, b) || (a != null && b != null && _listEquals(a, b));

/// Égalité de contenu pour les listes immuables (pas d'import Flutter ici —
/// la garde `domain_is_pure_test.dart` le vérifie).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
