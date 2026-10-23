/// Port de production vers `flutter_media_session` (vague 2026-10-23) :
/// SMTC Windows + MediaSession Android, sur **tout le périmètre** de
/// lecture.
///
/// C'est le SEUL fichier de l'application qui importe
/// `flutter_media_session` (même discipline que `media_kit` confiné dans
/// `media_kit_playback_engine.dart`) : le contrat domaine
/// ([MediaSessionPort]) est pur, la traduction vers les canaux de la
/// plateforme est confinée ici.
///
/// Contrat best-effort : la session système est un **effet de bord** —
/// une plateforme qui refuse (canal absent, permission refusée, hôte de
/// test sans plugin) ne doit jamais casser la lecture. Chaque appel est
/// donc protégé : l'échec est journalisé et avalé, jamais propagé.
library;

import 'package:anymusic/features/player/media_session_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_media_session/flutter_media_session.dart';

/// Port production vers les contrôles média du système.
class FlutterMediaSessionPort implements MediaSessionPort {
  /// Un port vers [platform] (injectable pour la lecture directe).
  FlutterMediaSessionPort({FlutterMediaSessionPlatform? platform})
    : platform = platform ?? FlutterMediaSessionPlatform.instance;

  /// Plateforme fédérée (Windows SMTC, Android MediaSession, web…).
  final FlutterMediaSessionPlatform platform;

  /// Session activée au premier appel de publication (idempotent) —
  /// l'activation Android demande aussi la permission de notification.
  bool _activated = false;

  Future<void> _activateOnce() async {
    if (_activated) return;
    _activated = true;
    await platform.activate();
  }

  /// Tout échec de la plateforme est avalé ici : le pont est un effet de
  /// bord, jamais une condition de lecture. L'erreur reste journalisée
  /// pour le diagnostic.
  Future<void> _bestEffort(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      debugPrint('MediaSession : action refusée par la plateforme — $error');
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
      await _activateOnce();
      await platform.updateMetadata(
        MediaMetadata(
          title: title,
          artist: artist,
          album: album,
          artworkUri: artworkUrl,
          duration: duration,
        ),
      );
    });
  }

  @override
  Future<void> setPlaybackState({
    required bool playing,
    required Duration position,
  }) {
    return _bestEffort(() async {
      await _activateOnce();
      await platform.updatePlaybackState(
        PlaybackState(
          status: playing ? PlaybackStatus.playing : PlaybackStatus.paused,
          position: position,
        ),
      );
    });
  }

  @override
  Future<void> clearTrack() {
    return _bestEffort(() async {
      await platform.updatePlaybackState(
        const PlaybackState(status: PlaybackStatus.idle),
      );
    });
  }

  @override
  Stream<MediaSessionCommand> get commands => platform.onMediaAction
      .map(_translate)
      .where((command) => command != null)
      .cast<MediaSessionCommand>();

  /// Traduit une action de la plateforme en commande du pont. Les actions
  /// hors contrat (shuffle, repeat, custom…) sont volontairement **filtrées**
  /// : le pont ne redirige que ce que le contrôleur sait exécuter, et ne
  /// fabrique jamais une commande que le système n'a pas demandée.
  static MediaSessionCommand? _translate(MediaAction action) {
    switch (action.name) {
      case 'play':
        return const MediaSessionCommand(MediaSessionCommandType.play);
      case 'pause':
        return const MediaSessionCommand(MediaSessionCommandType.pause);
      case 'skipToNext':
        return const MediaSessionCommand(MediaSessionCommandType.next);
      case 'skipToPrevious':
        return const MediaSessionCommand(MediaSessionCommandType.previous);
      case 'seekTo':
        return MediaSessionCommand(
          MediaSessionCommandType.seekTo,
          position: action.seekPosition,
        );
      default:
        return null;
    }
  }
}
