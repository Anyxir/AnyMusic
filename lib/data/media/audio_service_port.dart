/// Port Android `audio_service` (spec D3, plan T7) : l'implémentation du
/// contrat pur `MediaSessionPort` lorsque le système média est `audio_service`
/// (Android). Le choix d'implémentation se fait **au montage** (`main.dart`) :
/// la logique ne voit que le contrat, jamais de `if (Platform)`.
///
/// Deux sens, un par direction du pont :
/// - **vers la notification** : `setTrack`/`setPlaybackState`/`clearTrack`
///   traduisent vers les canaux de publication du handler
///   ([AudioHandlerTarget]) — l'identifiant de piste vient du contrôleur
///   (le contrat `setTrack` n'en porte pas, jamais d'id fabriqué) et le
///   traitement (loading/ready/completed…) est conservé par le handler
///   (miroir du contrôleur), jamais réinventé ici ;
/// - **depuis le système** : [commands] republie les callbacks reçus par le
///   handler tels quels — le pont du widget tree (`MediaSessionBridge`) les
///   consomme déjà.
///
/// Best-effort, même discipline que `FlutterMediaSessionPort` : un canal mort
/// est avalé (journalisé) — le pont n'est jamais une condition de lecture.
library;

import 'package:anymusic/features/player/media_session_bridge.dart';
import 'package:flutter/foundation.dart';

/// Ce que [AudioServicePort] consomme de son handler : les deux canaux de
/// publication de la notification et le flux des commandes système.
///
/// Interface étroite et volontaire : un faux suffit en test, aucun plugin
/// `audio_service` n'est instancié. [AnyAudioHandler] l'implémente (voir
/// `audio_service_handler.dart`).
abstract interface class AudioHandlerTarget {
  /// Callbacks système reçus par le handler, déjà traduits en commandes du
  /// pont — le port les republie dans [MediaSessionPort.commands].
  Stream<MediaSessionCommand> get commands;

  /// Publie la piste courante de la notification.
  ///
  /// L'identifiant ne circule pas dans le contrat `setTrack` : le handler le
  /// reprend du contrôleur — jamais d'id fabriqué.
  void publishTrack({
    required String title,
    required String artist,
    String? album,
    String? artworkUrl,
    Duration? duration,
  });

  /// Publie l'état de lecture. Le port ne connaît que lecture/pause et la
  /// position ; le traitement (loading/completed/…) est conservé par le
  /// handler, jamais réinventé.
  void publishPlaybackState({
    required bool playing,
    required Duration position,
  });

  /// Retire la piste de la notification (file vidée, fin de lecture).
  void clearTrack();
}

/// Port de production vers `audio_service` (MediaSession Android).
class AudioServicePort implements MediaSessionPort {
  /// Un port branché sur [handler] (l'exemplaire unique de l'isole).
  AudioServicePort(this._handler);

  /// Handler dont les canaux de publication reçoivent la traduction.
  final AudioHandlerTarget _handler;

  /// Tout échec de la plateforme est avalé ici : la session système reste un
  /// effet de bord, jamais une condition de lecture.
  Future<void> _bestEffort(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      debugPrint('AudioService : publication refusée — $error');
    }
  }

  @override
  Future<void> setTrack({
    required String title,
    required String artist,
    String? album,
    String? artworkUrl,
    Duration? duration,
  }) {
    return _bestEffort(() async {
      _handler.publishTrack(
        title: title,
        artist: artist,
        album: album,
        artworkUrl: artworkUrl,
        duration: duration,
      );
    });
  }

  @override
  Future<void> setPlaybackState({
    required bool playing,
    required Duration position,
  }) {
    return _bestEffort(() async {
      _handler.publishPlaybackState(playing: playing, position: position);
    });
  }

  @override
  Future<void> clearTrack() {
    return _bestEffort(() async {
      _handler.clearTrack();
    });
  }

  /// Les callbacks système du handler, republis tels quels : la direction
  /// « système → contrôleur » passe par le pont du widget tree, qui écoute
  /// ce flux (`MediaSessionBridge.start`).
  @override
  Stream<MediaSessionCommand> get commands => _handler.commands;
}
