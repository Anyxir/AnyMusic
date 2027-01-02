/// Contrat domaine du moteur de lecture audio.
///
/// Le lecteur ne connaît que cette interface : `media_kit` n'apparaît
/// qu'à l'intérieur de l'adaptateur (`lib/data/audio/`), jamais ici ni dans
/// aucune autre porte du domaine — la garde
/// `test/architecture/domain_is_pure_test.dart` le vérifie. Les tests
/// surchargent ce contrat par un faux `implements PlaybackEngine`, sans
/// dépendance native ni horloge.
///
/// Le contrat est **basse niveau et sans politique** : ouvrir un flux déjà
/// résolu, jouer, mettre en pause, positionner, disposer. La séquence
/// résolution-ouverture-lecture, les états affichables et la remontée des
/// échecs vers l'utilisateur sont portés par le contrôleur de la feature
/// lecteur — une seule politique, un seul pilote (spec §8.2).
library;

import 'package:anymusic/domain/models/sound_settings.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';

/// Moteur de lecture : une instance = un flux à la fois.
abstract interface class PlaybackEngine {
  /// Position de lecture courante, publiée au fil de la lecture.
  Stream<Duration> get position;

  /// Durée réelle du média ouvert ; zéro tant que le média n'est pas prêt.
  Stream<Duration> get duration;

  /// `true` en lecture, `false` en pause (uniquement en état `ready`).
  Stream<bool> get playing;

  /// État de traitement du moteur (idle/loading/ready/completed/failed).
  ///
  /// Un cycle d'ouverture publié : `loading` (dès [open]) puis `ready`
  /// (média décodable) ; `completed` en fin de piste ; `failed` sur erreur.
  Stream<PlaybackProcessingState> get processingState;

  /// Erreurs de lecture typées (décodage, flux illisible…).
  ///
  /// Chaque émission s'accompagne d'une transition [PlaybackProcessingState]
  /// vers `failed` ; jamais une exception propagée au-delà du contrat.
  Stream<Failure> get error;

  /// Ouvre [stream] (URL déjà résolue) et le met en chargement.
  ///
  /// Ne démarre pas la lecture : [play] le fait. Léger effet de bord attendu
  /// du média : les positions/zéros des flux ci-dessus peuvent être publiés
  /// pendant l'ouverture.
  Future<void> open(MediaStream stream);

  /// Démarre (ou reprend) la lecture de la piste ouverte.
  Future<void> play();

  /// Met la lecture en pause.
  Future<void> pause();

  /// Positionne la lecture à [position] (bornée par le moteur).
  Future<void> seek(Duration position);

  /// Couvre le son (`muted` à `true`) ou le rétablit (`false`).
  ///
  /// Commande bas niveau, sans politique : le maintien de l'état entre deux
  /// pistes et son affichage reviennent au contrôleur, jamais au moteur.
  Future<void> setMuted(bool muted);

  /// Volume de l'app, de 0 à 1. Conservé d'une piste à l'autre, comme la
  /// sourdine, qui reste prioritaire.
  Future<void> setVolume(double volume);

  /// Vitesse de lecture (1 = normale), hauteur du son conservée. Conservée
  /// d'une piste à l'autre.
  Future<void> setRate(double rate);

  /// Tonalité, réverbération et égaliseur, avec la vitesse qui les
  /// accompagne. Conservés d'une piste à l'autre. Faux si la réverbération
  /// demandée n'existe pas ici.
  Future<bool> setSound(SoundSettings sound);

  /// Libère les ressources natives. Idempotent.
  Future<void> dispose();
}
