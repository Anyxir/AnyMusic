/// Lien avec l'appareil associé : passer la lecture de l'un à l'autre et
/// recevoir ses fichiers ajoutés à la main.
///
/// Chaque appareil garde son propre lecteur : lancer un titre ici ne touche
/// jamais à l'autre. Seul un geste explicite déplace la lecture.
library;

import 'dart:async';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/toast/am_toast.dart';
import 'package:anymusic/data/downloads/local_file_sync.dart';
import 'package:anymusic/data/lyrics/lyrics_repository.dart';
import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/sync/sync_feature.dart';
import 'package:anymusic/sync/transport/peer_finder.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:anymusic/sync/transport/sync_server.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Échange des fichiers ajoutés à la main ; `null` hors montage réel.
final localFileSyncProvider = Provider<LocalFileSync?>((ref) => null);

final deviceLinkProvider = Provider<DeviceLink>(DeviceLink.new);

/// L'autre appareil, tel qu'il vient de répondre. [pairIp] : son adresse s'il
/// reste à associer.
typedef PeerDevice = ({
  String name,
  bool isPhone,
  Song? song,
  bool playing,
  String? pairIp,
});

/// Interroge l'autre appareil tant que la liste est affichée : il apparaît
/// dès qu'AnyMusic y est ouvert. Erreur ([Failure]) : injoignable.
final peerDeviceProvider = FutureProvider.autoDispose<PeerDevice>((ref) async {
  final config = await ref.watch(syncConfigProvider.future);
  if (!config.enabled) throw const SyncFailure(SyncFailureReason.disabled);
  final client = ref.watch(syncClientProvider);
  Timer? again;
  ref.onDispose(() => again?.cancel());
  void retry() {
    if (ref.mounted) {
      again = Timer(const Duration(seconds: 3), ref.invalidateSelf);
    }
  }

  final answer =
      await client?.playback() ??
      const Err<Map<String, Object?>, Failure>(
        SyncFailure(SyncFailureReason.deviceUnreachable),
      );
  final Map<String, Object?> state;
  switch (answer) {
    case Ok(:final value):
      retry();
      state = value;
    case Err(:final failure):
      // Adresse changée, ou jamais associé : on le cherche sur le Wi-Fi.
      final stranger = failure.code.endsWith('peer_outdated')
          ? null
          : await ref.read(deviceLinkProvider).locate();
      retry();
      if (stranger == null) throw failure;
      return (
        name: deviceLabel(stranger.info.deviceName, stranger.info.platform),
        isPhone: stranger.info.platform == 'android',
        song: null,
        playing: false,
        pairIp: stranger.ip,
      );
  }
  final checkpoint = _checkpointOf(state);
  final platform = state['platform'];
  return (
    name: deviceLabel('${state['deviceName']}', '$platform'),
    isPhone: platform == 'android',
    song: checkpoint?.queue[checkpoint.currentIndex],
    playing: state['playing'] == true,
    pairIp: null,
  );
}, retry: (_, _) => null);

/// Nom affiché : celui choisi dans les réglages, sinon le type d'appareil.
String deviceLabel(String name, String platform) =>
    name.isNotEmpty && name != 'AnyMusic $platform'
    ? name
    : platform == 'android'
    ? 'Téléphone'
    : 'PC';

PlaybackCheckpoint? _checkpointOf(Map<String, Object?> state) {
  final raw = state['checkpoint'];
  return raw is Map ? PlaybackCheckpoint.fromJson(raw) : null;
}

class DeviceLink implements PeerServices {
  DeviceLink(this._ref);

  final Ref _ref;

  PlayerNotifier get _player => _ref.read(playerControllerProvider.notifier);
  PlayerState get _state => _ref.read(playerControllerProvider);
  SyncClient? get _client => _ref.read(syncClientProvider);

  // --------------------------------------------------- demandé à l'autre

  /// Passe la lecture à l'autre appareil. `null` si elle y joue, sinon le code
  /// de l'échec — la musique reprend alors ici.
  Future<String?> sendToPeer() async {
    final client = _client;
    if (client == null) return 'sync_not_paired';
    if (_state.status == PlayerStatus.loading) return 'player_loading';
    final wasPlaying = _state.status == PlayerStatus.playing;
    await pause();
    final checkpoint = _player.handoff();
    if (checkpoint == null) return 'nothing_playing';
    final code = switch (await client.sendPlayback(checkpoint.toJson())) {
      Ok(:final value) => value['playing'] == true ? null : 'peer_cannot_play',
      Err(:final failure) => failure.code,
    };
    if (code != null &&
        wasPlaying &&
        _state.status == PlayerStatus.paused &&
        _state.song?.id == checkpoint.queue[checkpoint.currentIndex].id) {
      await _player.togglePlayPause();
    }
    return code;
  }

  /// Reprend ici ce que joue l'autre appareil, qui se met en pause.
  Future<String?> takeFromPeer() async {
    final client = _client;
    if (client == null) return 'sync_not_paired';
    final PlaybackCheckpoint? checkpoint;
    switch (await client.playback()) {
      case Ok(:final value):
        checkpoint = _checkpointOf(value);
      case Err(:final failure):
        return failure.code;
    }
    if (checkpoint == null) return 'nothing_playing';
    if (await client.pausePlayback() case Err(:final failure)) {
      return failure.code;
    }
    return await _open(checkpoint) ? null : 'cannot_play';
  }

  /// Cherche l'autre appareil sur le réseau. Celui déjà associé est repris à
  /// sa nouvelle adresse ; sinon, rend un appareil à associer.
  Future<FoundPeer?> locate() async {
    final config = await _ref.read(syncConfigProvider.future);
    final found = await _ref.read(peerFinderProvider)(config.deviceId);
    for (final peer in found) {
      if (peer.info.deviceId != config.pairedDeviceId) continue;
      // Même adresse : il répond, mais ne nous reconnaît plus.
      if (peer.ip == config.pairedDeviceIp) return peer;
      await config.pairWithDevice(peer.ip, peer.info.deviceId);
      _ref.invalidate(syncClientProvider);
      return null;
    }
    return found.firstOrNull;
  }

  /// Récupère les fichiers de l'autre appareil. [notify] : il vient ensuite
  /// chercher les nôtres.
  Future<void> syncFiles({bool notify = false}) async {
    final config = await _ref.read(syncConfigProvider.future);
    if (!config.enabled) return;
    if (await _client?.health() is Err) await locate();
    final client = _client, files = _ref.read(localFileSyncProvider);
    if (client == null || files == null) return;
    await _onReceived(await files.pull(client, notify: notify));
  }

  Future<void> _onReceived(List<Song> songs) async {
    if (songs.isEmpty) return;
    await _ref.read(downloadsControllerProvider.notifier).load();
    final lyrics = _ref.read(lyricsRepositoryProvider);
    for (final song in songs) {
      if (song.artists.isNotEmpty) unawaited(lyrics.saveForDownload(song));
    }
    _ref
        .read(amToastBusProvider)
        .emit(
          AmToastEvent(
            id: 'wifi-files',
            message: songs.length == 1
                ? '1 fichier reçu en Wi-Fi.'
                : '${songs.length} fichiers reçus en Wi-Fi.',
            description: songs.length == 1 ? songs.single.title : null,
            variant: AmToastVariant.success,
          ),
        );
  }

  /// Ouvre et joue [checkpoint] ; `false` si le morceau est illisible ici.
  Future<bool> _open(PlaybackCheckpoint checkpoint) async {
    final id = checkpoint.queue[checkpoint.currentIndex].id;
    final client = _client, files = _ref.read(localFileSyncProvider);
    // Fichier ajouté à la main, pas encore copié ici : on le prend d'abord.
    if (id.startsWith('local_') && client != null && files != null) {
      await _onReceived(await files.pull(client, only: id));
    }
    await _player
        .restoreFromCheckpoint(
          checkpoint,
          autoPlay: true,
          queueIsPlayOrder: true,
        )
        .timeout(const Duration(seconds: 10), onTimeout: () {});
    return _state.status != PlayerStatus.failed;
  }

  // ------------------------------------------------- demandé par l'autre

  @override
  Map<String, Object?> playback() => {
    'playing': _state.status == PlayerStatus.playing,
    'checkpoint': _player.handoff()?.toJson(),
  };

  @override
  Future<bool> play(Map<String, Object?> checkpoint) async {
    final received = PlaybackCheckpoint.fromJson(checkpoint);
    return received != null && await _open(received);
  }

  @override
  Future<void> pause() async {
    if (_state.status == PlayerStatus.playing) await _player.togglePlayPause();
  }

  @override
  Future<List<Map<String, Object?>>> localFiles() async =>
      await _ref.read(localFileSyncProvider)?.describe() ?? const [];

  @override
  void onPeerFiles() => syncFiles().ignore();

  @override
  Future<File?> localFile(String id, {required bool cover}) async =>
      _ref.read(localFileSyncProvider)?.fileOf(id, cover: cover);
}
