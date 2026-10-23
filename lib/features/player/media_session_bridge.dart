/// Pont média système (vague 2026-10-23, commanditaire : intégration
/// système média sur **tout le périmètre**, Windows SMTC + Android
/// MediaSession).
///
/// Le pont est un traducteur en deux sens :
/// - **vers le système** : chaque [PlayerState] publié devient des
///   métadonnées ([MediaSessionPort.setTrack]) et un état de lecture
///   ([MediaSessionPort.setPlaybackState]) — jamais plus d'une fois par
///   seconde de position, jamais à chaque tick du moteur ;
/// - **depuis le système** : les actions des contrôles système (lecture,
///   pause, suivant, précédent, recherche) sont redirigées vers le
///   contrôleur via [MediaSessionBridge.onCommand].
///
/// Ce fichier est **pur** (dart:async + modèles de domaine) : il ne voit
/// jamais `flutter_media_session`. La traduction vers les canaux de la
/// plateforme vit dans l'implémentation de production
/// (`lib/data/media/flutter_media_session_port.dart`), injectée au montage.
library;

import 'dart:async';

import 'package:anymusic/domain/models/player_state.dart';

/// Action système en provenance des contrôles média de l'OS.
enum MediaSessionCommandType {
  /// Reprendre la lecture.
  play,

  /// Mettre en pause.
  pause,

  /// Morceau suivant.
  next,

  /// Morceau précédent.
  previous,

  /// Aller à une position donnée (position de recherche fournie).
  seekTo,
}

/// Commande système traduite, avec sa cible de recherche le cas échéant.
class MediaSessionCommand {
  /// Une commande système, [position] renseignée pour [seekTo] uniquement.
  const MediaSessionCommand(this.type, {this.position});

  /// Nature de l'action.
  final MediaSessionCommandType type;

  /// Cible de recherche pour [MediaSessionCommandType.seekTo].
  final Duration? position;
}

/// Port pur vers la plateforme média — l'implémentation production traduit
/// vers `flutter_media_session` (SMTC / MediaSession) ; les tests utilisent
/// un faux qui capture tout.
abstract interface class MediaSessionPort {
  /// Publie les métadonnées du morceau courant. Les champs optionnels sont
  /// transmis tels quels — jamais de valeur inventée.
  Future<void> setTrack({
    required String title,
    required String artist,
    String? album,
    String? artworkUrl,
    Duration? duration,
  });

  /// Publie l'état de lecture (lecture/pause + position courante).
  Future<void> setPlaybackState({
    required bool playing,
    required Duration position,
  });

  /// Retire la piste des contrôles système (fin de lecture, retrait).
  Future<void> clearTrack();

  /// Flux des actions système, émis par la plateforme.
  Stream<MediaSessionCommand> get commands;
}

/// Pont entre le contrôleur du lecteur et le système.
class MediaSessionBridge {
  /// Un pont vers [port] qui exécute [onCommand] pour chaque action système.
  MediaSessionBridge({required this.port, required this.onCommand});

  /// Port vers la plateforme.
  final MediaSessionPort port;

  /// Exécute une action système reçue (redirigée vers le contrôleur).
  final void Function(MediaSessionCommand command) onCommand;

  StreamSubscription<MediaSessionCommand>? _subscription;
  String? _publishedTrackId;
  bool? _publishedPlaying;
  Duration _publishedPosition = Duration.zero;

  /// S'abonne aux actions système (idempotent).
  void start() {
    _subscription ??= port.commands.listen(onCommand);
  }

  /// Publie l'état courant du lecteur vers le système.
  ///
  /// Règles de publication, testées dans
  /// `test/features/player/media_session_bridge_test.dart` :
  /// - les métadonnées ne sont republiées qu'au **changement de morceau** ;
  /// - l'état de lecture est republié à chaque changement lecture/pause et
  ///   dès que la position a avancé (ou reculé, seek) d'**au moins une
  ///   seconde** — les ticks plus fins du moteur ne bombardent pas le
  ///   canal de la plateforme ;
  /// - sans morceau, rien n'est publié (jamais d'état fabriqué).
  Future<void> publish(PlayerState state) async {
    final song = state.song;
    if (song == null) {
      if (_publishedTrackId != null) {
        _publishedTrackId = null;
        _publishedPlaying = null;
        _publishedPosition = Duration.zero;
        await port.clearTrack();
      }
      return;
    }

    final playing = state.status == PlayerStatus.playing;
    final trackChanged = song.id != _publishedTrackId;
    if (trackChanged) {
      _publishedTrackId = song.id;
      _publishedPlaying = null;
      _publishedPosition = Duration.zero;
      await port.setTrack(
        title: song.title,
        artist: song.artists.join(', '),
        album: song.albumName,
        artworkUrl: song.coverUrl,
        duration: song.durationSeconds == null
            ? null
            : Duration(seconds: song.durationSeconds!),
      );
    }

    final statusChanged = playing != _publishedPlaying;
    final moved =
        (state.position - _publishedPosition).abs() >=
        const Duration(seconds: 1);
    if (!trackChanged && !statusChanged && !moved) return;

    _publishedPlaying = playing;
    _publishedPosition = state.position;
    await port.setPlaybackState(playing: playing, position: state.position);
  }

  /// Coupe l'abonnement aux actions système.
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
