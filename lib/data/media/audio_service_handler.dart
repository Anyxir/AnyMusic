/// Handler `audio_service` (spec D2, plan T3) : le traducteur entre les
/// commandes du système média Android (notification, boutons casque) et le
/// contrôleur du lecteur.
///
/// **Aucun état de lecture propre.** Le contrôleur `PlayerNotifier` reste la
/// seule source de vérité : chaque méthode du handler lit l'état courant puis
/// délègue (`togglePlayPause`/`next`/`previous`/`seekTo`). Les gardes rejouent
/// la même discipline que `MediaSessionListener._handleCommand` : une commande
/// « lecture » déjà en lecture est neutre, jamais un basculement — le système
/// peut doubler son intention.
///
/// Le handler vit **hors du widget tree** : il reçoit un [ProviderContainer]
/// (l'application fournit celui du `ProviderScope`, l'isolat d'arrière-plan
/// audio_service un container monté à la main dans `main()`). Il publie aussi
/// [mediaItem] et [playbackState] pour que la notification et le verrouillage
/// restent à jour.
library;

import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Handler audio_service branché sur le contrôleur du lecteur.
class AnyAudioHandler extends BaseAudioHandler {
  /// Un handler qui délégue au contrôleur lu dans le container fourni.
  AnyAudioHandler(this._container) {
    // Chaque publication du contrôleur devient la notification système.
    // `fireImmediately` : au montage, l'état courant (souvent vide) est déjà
    // publié — jamais d'état factice, le contrôleur décide.
    _subscription = _container.listen(
      playerControllerProvider,
      (previous, next) => _publish(next),
      fireImmediately: true,
    );
  }

  final ProviderContainer _container;
  late final ProviderSubscription<PlayerState> _subscription;

  /// Commande « lecture » : reprend si et seulement si la lecture est en
  /// pause. Déjà en lecture → neutre (le système peut répéter son intention).
  @override
  Future<void> play() async {
    if (state.status == PlayerStatus.paused) {
      await _notifier.togglePlayPause();
    }
  }

  /// Commande « pause » : met en pause si et seulement si la lecture joue.
  @override
  Future<void> pause() async {
    if (state.status == PlayerStatus.playing) {
      await _notifier.togglePlayPause();
    }
  }

  @override
  Future<void> skipToNext() => _notifier.next();

  @override
  Future<void> skipToPrevious() => _notifier.previous();

  @override
  Future<void> seek(Duration position) => _notifier.seekTo(position);

  /// Commande « stop » : stoppe la lecture (pause), sans jamais fermer le
  /// service — la notification reste pour une reprise (spec D7).
  @override
  Future<void> stop() async {
    await pause();
  }

  /// Traduit l'état du contrôleur vers la notification (métadonnées +
  /// état de lecture). Jamais de valeur inventée : tout vient du contrôleur.
  void _publish(PlayerState player) {
    final song = player.song;
    mediaItem.add(song == null ? null : _toMediaItem(song));

    final playing = player.status == PlayerStatus.playing;
    playbackState.add(
      PlaybackState(
        playing: playing,
        processingState: _toProcessingState(player.status),
        updatePosition: player.position,
        updateTime: DateTime.now(),
        // Rien n'est ajouté ici : les contrôles du casque viennent du port
        // (`AudioServicePort`, plan T7) — ce handler ne décide d'aucune
        // action système, il exécute celles qu'on lui envoie.
        controls: const [],
      ),
    );
  }

  PlayerNotifier get _notifier =>
      _container.read(playerControllerProvider.notifier);

  PlayerState get state => _container.read(playerControllerProvider);

  static MediaItem _toMediaItem(Song song) => MediaItem(
    id: song.id,
    title: song.title,
    artist: song.artists.join(', '),
    album: song.albumName,
    artUri: song.coverUrl == null ? null : Uri.tryParse(song.coverUrl!),
    duration: song.durationSeconds == null
        ? null
        : Duration(seconds: song.durationSeconds!),
  );

  static AudioProcessingState _toProcessingState(PlayerStatus status) =>
      switch (status) {
        PlayerStatus.idle => AudioProcessingState.idle,
        PlayerStatus.loading => AudioProcessingState.loading,
        PlayerStatus.playing => AudioProcessingState.ready,
        PlayerStatus.paused => AudioProcessingState.ready,
        PlayerStatus.completed => AudioProcessingState.completed,
        PlayerStatus.failed => AudioProcessingState.error,
      };

  /// Résilie l'abonnement au contrôleur (fin de vie du handler).
  void dispose() {
    _subscription.close();
  }
}
