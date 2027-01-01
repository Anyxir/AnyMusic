/// Handler `audio_service` (spec D2/D3, plan T3 + T7) : le traducteur entre
/// les commandes du système média Android (notification, boutons casque) et
/// le contrôleur du lecteur.
///
/// **Aucun état de lecture propre.** Le contrôleur `PlayerNotifier` reste la
/// seule source de vérité. Deux modes d'exécution, un seul exécuteur
/// (spec D3) :
///
/// - **pont branché** (app au premier plan : `MediaSessionBridge` écoute
///   [commands] via `AudioServicePort`) : le handler ne fait que **republier**
///   la commande — c'est le pont (déjà muni des gardes) qui délègue au
///   contrôleur. Exécution unique, jamais de double bascule ;
/// - **pont absent** (isolat d'arrière-plan audio_service, ou montage non
///   encore branché) : le handler **délègue directement**, avec les mêmes
///   gardes. Le routage est auto-réparant : dès qu'un consommateur arrive
///   sur [commands], la délégation directe s'éteint (et se rallume s'il
///   disparaît).
///
/// Le handler vit **hors du widget tree** : il reçoit un [ProviderContainer]
/// (l'application fournit celui du scope, l'isolat d'arrière-plan un
/// container monté à la main dans `main()`). Il publie aussi [mediaItem] et
/// [playbackState] pour que la notification et le verrouillage restent à
/// jour — les canaux de publication sont ceux que consomme `AudioServicePort`
/// (spec D3).
library;

import 'dart:async';

import 'package:anymusic/data/media/audio_service_port.dart';
import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/media_session_bridge.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Handler audio_service branché sur le contrôleur du lecteur.
class AnyAudioHandler extends BaseAudioHandler implements AudioHandlerTarget {
  /// Un handler qui délègue au contrôleur lu dans le container fourni.
  ///
  /// [loadCheckpoint] donne au réveil casque (spec D5-1) son accès au point
  /// de reprise persisté : injecté à la composition, jamais un appel plugin
  /// direct dans le handler (testable sans plateforme). Absent : le handler
  /// ne restaure rien et garde le comportement délégué pur.
  AnyAudioHandler(this._container, {this.loadCheckpoint}) {
    // Chaque publication du contrôleur devient la notification système.
    // `fireImmediately` : au montage, l'état courant (souvent vide) est déjà
    // publié — jamais d'état factice, le contrôleur décide.
    _subscription = _container.listen(
      playerControllerProvider,
      (previous, next) => _publish(next),
      fireImmediately: true,
    );
  }

  /// Accès au checkpoint persisté, pour la reconstruction au réveil (D5-1).
  final Future<PlaybackCheckpoint?> Function()? loadCheckpoint;

  final ProviderContainer _container;
  late final ProviderSubscription<PlayerState> _subscription;

  /// Commandes système à republier vers le pont (spec D3). Broadcast : le
  /// pont du widget tree s'y abonne ; l'isolat d'arrière-plan, non.
  final _commands = StreamController<MediaSessionCommand>.broadcast();

  /// Dernier traitement publié par le contrôleur — conservé tel quel quand
  /// le port republie un état (il ne connaît que lecture/pause + position).
  AudioProcessingState _processing = AudioProcessingState.idle;

  /// Lecture demandée par le système, pas encore audible. Le chargement est
  /// alors annoncé « en lecture » : sinon Android relâche son verrou d'éveil
  /// et le téléphone, écran éteint, se rendort avant le premier son.
  bool _playRequested = false;

  /// Abonnements `audio_session` (spec D8), résiliés à la fin de vie.
  StreamSubscription<AudioInterruptionEvent>? _interruptionSubscription;
  StreamSubscription<void>? _noisySubscription;

  @override
  Stream<MediaSessionCommand> get commands => _commands.stream;

  /// Vrai dès qu'un consommateur écoute [commands] : le pont du widget tree
  /// est branché et c'est lui qui exécute (exécution unique, spec D3).
  bool get _pontBranche => _commands.hasListener;

  /// Commande « lecture » : reprend si et seulement si la lecture est en
  /// pause. Déjà en lecture → neutre (le système peut répéter son intention).
  ///
  /// **Réveil casque (spec D5-1)** : le service peut naître dans un processus
  /// mort — file vide, aucun morceau. La commande « play » du bouton casque
  /// est alors l'intention de l'utilisateur : reconstruction depuis le
  /// checkpoint (même logique que le montage, gate mono-instance côté
  /// contrôleur), puis application de l'intention. Sans checkpoint, neutre —
  /// jamais d'état fabriqué.
  ///
  /// Le pont n'exécute que sur un morceau prêt : file pas encore restaurée,
  /// chargement en cours ou en échec (pas de réseau au démarrage) se règlent
  /// ici, même écran monté — sinon l'appui serait perdu.
  @override
  Future<void> play() async {
    final status = state.status;
    final ready =
        status == PlayerStatus.playing ||
        status == PlayerStatus.paused ||
        status == PlayerStatus.completed;
    _playRequested = status != PlayerStatus.playing;
    if (_pontBranche && ready) {
      _commands.add(const MediaSessionCommand(MediaSessionCommandType.play));
      return;
    }
    if (!ready) {
      // Android n'accorde que 10 s après l'appui pour passer au premier plan :
      // le service se déclare tout de suite, sans attendre le réseau.
      playbackState.add(
        PlaybackState(
          playing: true,
          processingState: AudioProcessingState.loading,
          updatePosition: state.position,
          speed: state.rate,
        ),
      );
    }
    if (status == PlayerStatus.failed) {
      await _notifier.retry();
    } else if (state.queue.isEmpty) {
      await _notifier.restoreFromCheckpointIfIdle(await _loadCheckpoint());
    }
    // Reconstruction déjà en vol (le montage de l'app lit le même
    // checkpoint) : l'intention play attend la fin avant d'être jugée.
    await _notifier.checkpointRestoration;
    // Et survit au chargement engagé par la reconstruction.
    await _whenSettled();
    if (state.status == PlayerStatus.paused ||
        state.status == PlayerStatus.completed) {
      await _notifier.togglePlayPause();
    }
    // Rien à jouer : l'annonce ci-dessus est retirée, le service s'arrête.
    if (state.status == PlayerStatus.idle) _publish(state);
  }

  /// Dernier morceau écouté, demandé par Android pour son lecteur de reprise
  /// (réglages rapides), y compris après un redémarrage du téléphone.
  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    if (parentMediaId != AudioService.recentRootId) return const [];
    final checkpoint = await _loadCheckpoint();
    final song =
        state.song ??
        (checkpoint == null || checkpoint.queue.isEmpty
            ? null
            : checkpoint.queue[checkpoint.currentIndex]);
    return [if (song != null) _toMediaItem(song)];
  }

  /// Attente la fin d'un chargement en cours : l'intention `play` livrée
  /// pendant la reconstruction s'applique dès que le statut quitte `loading`
  /// (en lecture → neutre, en pause → reprise, échec → rien à jouer).
  Future<void> _whenSettled() async {
    while (state.status == PlayerStatus.loading) {
      final completer = Completer<void>();
      // Aucun intervalle asynchrone entre le test du statut et l'abonnement :
      // l'événement ne peut pas être manqué entre les deux.
      final subscription = _container.listen(playerControllerProvider, (
        previous,
        next,
      ) {
        if (next.status != PlayerStatus.loading && !completer.isCompleted) {
          completer.complete();
        }
      });
      await completer.future.whenComplete(subscription.close);
    }
  }

  /// Lit le checkpoint via [loadCheckpoint] (injecté à la composition) —
  /// best-effort : une lecture impossible vaut « rien à reconstruire ».
  Future<PlaybackCheckpoint?> _loadCheckpoint() async {
    final load = loadCheckpoint;
    if (load == null) return null;
    try {
      return await load();
    } catch (_) {
      return null;
    }
  }

  /// Commande « pause » : met en pause si et seulement si la lecture joue.
  @override
  Future<void> pause() async {
    if (_pontBranche) {
      _commands.add(const MediaSessionCommand(MediaSessionCommandType.pause));
      return;
    }
    if (state.status == PlayerStatus.playing) {
      await _notifier.togglePlayPause();
    }
  }

  @override
  Future<void> skipToNext() {
    if (_pontBranche) {
      _commands.add(const MediaSessionCommand(MediaSessionCommandType.next));
      return Future.value();
    }
    return _notifier.next();
  }

  @override
  Future<void> skipToPrevious() {
    if (_pontBranche) {
      _commands.add(
        const MediaSessionCommand(MediaSessionCommandType.previous),
      );
      return Future.value();
    }
    return _notifier.previous();
  }

  @override
  Future<void> seek(Duration position) {
    if (_pontBranche) {
      _commands.add(
        MediaSessionCommand(MediaSessionCommandType.seekTo, position: position),
      );
      return Future.value();
    }
    return _notifier.seekTo(position);
  }

  /// Commande « stop » : stoppe la lecture (pause), sans jamais fermer le
  /// service — la notification reste pour une reprise (spec D7). La pause
  /// suit le routage de [pause].
  @override
  Future<void> stop() => pause();

  /// Interruption audio (spec D8) : une interruption qui **commence** met en
  /// pause — sauf ducking, hors périmètre. La **fin** d'interruption ne
  /// relance jamais : la reprise reste manuelle.
  Future<void> onAudioInterruption(AudioInterruptionEvent event) async {
    if (!event.begin) return;
    if (event.type == AudioInterruptionType.duck) return;
    // La musique sort d'un autre appareil : un appel ici ne la coupe pas.
    if (state.remote != null) return;
    await pause();
  }

  /// Déconnexion du périphérique (AirPods retirées, spec D8) : pause
  /// immédiate — jamais de lecture qui se poursuit sur le haut-parleur.
  Future<void> onBecomingNoisy() async {
    if (state.remote == null) await pause();
  }

  /// Crans des boutons de volume du téléphone pour l'appareil commandé.
  static const int _volumeSteps = 20;

  /// Cran annoncé à Android ; `null` : le téléphone règle son propre son.
  int? _remoteVolume;

  @override
  Future<void> androidSetRemoteVolume(int volumeIndex) async {
    if (state.remote == null) return;
    await _notifier.setVolume(volumeIndex / _volumeSteps);
  }

  @override
  Future<void> androidAdjustRemoteVolume(
    AndroidVolumeDirection direction,
  ) async {
    if (state.remote == null) return;
    await _notifier.setVolume(state.volume + direction.index / _volumeSteps);
  }

  /// Configuration de la session audio (spec D8, best-effort) : session
  /// « musique », interruptions et `becomingNoisy` branchés sur les méthodes
  /// du handler. Un refus de la plateforme est avalé — la session système
  /// n'est jamais une condition de lecture.
  Future<void> startAudioSession() async {
    try {
      final session = await AudioSession.instance;
      // Abonnements avant configuration : aucun événement ne doit pouvoir
      // se glisser entre les deux.
      _interruptionSubscription = session.interruptionEventStream.listen(
        onAudioInterruption,
      );
      _noisySubscription = session.becomingNoisyEventStream.listen(
        (_) => onBecomingNoisy(),
      );
      await session.configure(const AudioSessionConfiguration.music());
    } catch (error) {
      debugPrint('AudioSession indisponible — $error');
    }
  }

  /// Publie la piste de la notification (spec D3, appelé par le port). La
  /// clé vient du contrôleur — le contrat `setTrack` n'en porte pas, jamais
  /// d'identifiant fabriqué. Sans morceau courant : rien à publier, la
  /// notification reste sans piste.
  @override
  void publishTrack({
    required String title,
    required String artist,
    String? album,
    String? artworkUrl,
    Duration? duration,
  }) {
    final song = state.song;
    mediaItem.add(
      song == null
          ? null
          : MediaItem(
              id: song.id,
              title: title,
              artist: artist,
              album: album,
              artUri: _artUri(artworkUrl),
              duration: duration,
            ),
    );
  }

  /// Publie l'état de lecture de la notification (spec D3, appelé par le
  /// port) : le port ne connaît que lecture/pause + position ; le
  /// traitement (loading/ready/completed…) est le miroir du contrôleur,
  /// jamais réinventé.
  @override
  void publishPlaybackState({
    required bool playing,
    required Duration position,
  }) {
    playbackState.add(
      PlaybackState(
        playing:
            playing ||
            (_playRequested && _processing == AudioProcessingState.loading),
        processingState: _processing,
        updatePosition: position,
        speed: state.rate,
        updateTime: DateTime.now(),
        controls: const [],
      ),
    );
  }

  /// Retire la piste de la notification (file vidée, fin de lecture).
  @override
  void clearTrack() {
    mediaItem.add(null);
  }

  /// Traduit l'état du contrôleur vers la notification (métadonnées +
  /// état de lecture). Jamais de valeur inventée : tout vient du contrôleur.
  void _publish(PlayerState player) {
    final song = player.song;
    mediaItem.add(song == null ? null : _toMediaItem(song));

    // Télécommande : les boutons de volume règlent l'autre appareil.
    final volume = player.remote == null
        ? null
        : player.muted
        ? 0
        : (player.volume * _volumeSteps).round();
    if (volume != _remoteVolume) {
      _remoteVolume = volume;
      androidPlaybackInfo.add(
        volume == null
            ? LocalAndroidPlaybackInfo()
            : RemoteAndroidPlaybackInfo(
                volumeControlType: AndroidVolumeControlType.absolute,
                maxVolume: _volumeSteps,
                volume: volume,
              ),
      );
    }

    _processing = _toProcessingState(player.status);
    final loading = player.status == PlayerStatus.loading;
    if (!loading) _playRequested = false;
    final playing =
        player.status == PlayerStatus.playing || (loading && _playRequested);
    playbackState.add(
      PlaybackState(
        playing: playing,
        processingState: _processing,
        updatePosition: player.position,
        speed: player.rate,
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

  /// Pochette de la notification : copie locale d'abord (hors ligne).
  static Uri? _artUri(String? url) {
    if (url == null) return null;
    final path = OfflineCovers.current?.pathOf(url);
    return path == null ? Uri.tryParse(url) : Uri.file(path);
  }

  static MediaItem _toMediaItem(Song song) => MediaItem(
    id: song.id,
    title: song.title,
    artist: song.artists.join(', '),
    album: song.albumName,
    artUri: _artUri(song.coverUrl),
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

  /// Résilie les abonnements (contrôleur + session audio) et ferme le flux
  /// des commandes (fin de vie du handler).
  void dispose() {
    _subscription.close();
    _interruptionSubscription?.cancel();
    _noisySubscription?.cancel();
    _commands.close();
  }
}
