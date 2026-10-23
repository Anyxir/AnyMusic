// Faux port système pour les tests du pont média : capture tout ce que le
// pont publie (métadonnées, état de lecture, effacement de piste) et laisse
// le test injecter des actions système (`emit`), comme le ferait la
// plateforme. Aucun framework de mock, aucun canal méthode.
import 'dart:async';

import 'package:anymusic/features/player/media_session_bridge.dart';

/// Captures d'un [MediaSessionPort] : tout ce que le pont a publié.
class FakeMediaSessionPort implements MediaSessionPort {
  /// Métadonnées reçues, dans l'ordre.
  final List<
    ({
      String title,
      String artist,
      String? album,
      String? artworkUrl,
      Duration? duration,
    })
  >
  tracks = [];

  /// États de lecture reçus, dans l'ordre.
  final List<({bool playing, Duration position})> states = [];

  /// Nombre d'effacements de piste reçus.
  int clearTrackCalls = 0;

  final StreamController<MediaSessionCommand> _controller =
      StreamController<MediaSessionCommand>.broadcast();

  @override
  Stream<MediaSessionCommand> get commands => _controller.stream;

  /// Injecte une action système comme le ferait la plateforme.
  void emit(MediaSessionCommand command) => _controller.add(command);

  @override
  Future<void> clearTrack() async {
    clearTrackCalls++;
  }

  @override
  Future<void> setPlaybackState({
    required bool playing,
    required Duration position,
  }) async {
    states.add((playing: playing, position: position));
  }

  @override
  Future<void> setTrack({
    required String title,
    required String artist,
    String? album,
    String? artworkUrl,
    Duration? duration,
  }) async {
    tracks.add((
      title: title,
      artist: artist,
      album: album,
      artworkUrl: artworkUrl,
      duration: duration,
    ));
  }
}
