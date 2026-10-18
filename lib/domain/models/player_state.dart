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
/// position, la durée, le statut affichable, et l'échec typé s'il y en a un.
/// Égalité de valeur sur tous les champs : deux états identiques ne
/// reconstruisent aucun abonné.
class PlayerState {
  /// État de [song] au statut [status].
  const PlayerState({
    this.song,
    this.status = PlayerStatus.idle,
    this.position = Duration.zero,
    this.duration,
    this.failure,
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

  /// Copie avec les champs donnés (les autres sont conservés).
  PlayerState copyWith({
    Song? song,
    PlayerStatus? status,
    Duration? position,
    Duration? duration,
    Failure? failure,
    bool clearDuration = false,
    bool clearFailure = false,
  }) {
    return PlayerState(
      song: song ?? this.song,
      status: status ?? this.status,
      position: position ?? this.position,
      duration: clearDuration ? null : (duration ?? this.duration),
      failure: clearFailure ? null : (failure ?? this.failure),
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
      other.failure == failure;

  @override
  int get hashCode => Object.hash(song, status, position, duration, failure);

  @override
  String toString() => 'PlayerState('
      'song: ${song?.title}, '
      'status: $status, '
      'position: $position, '
      'duration: $duration, '
      'failure: $failure)';
}
