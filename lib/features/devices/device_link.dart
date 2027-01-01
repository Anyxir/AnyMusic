/// Lien avec l'appareil associé : passer la lecture de l'un à l'autre et
/// recevoir ses fichiers ajoutés à la main.
///
/// Chaque appareil garde son propre lecteur : lancer un titre ici ne touche
/// pas à l'autre. Un geste explicite déplace la lecture ; l'appareil quitté
/// devient alors la télécommande de celui qui joue, comme Spotify Connect :
/// un seul sort le son, les deux affichent la même chose et le commandent.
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
import 'package:anymusic/features/devices/remote_state.dart';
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

  // ------------------------------------------------------- télécommande

  /// Un suivi plus ancien s'arrête dès que ce numéro change.
  int _session = 0;

  /// Dernier état reçu de l'autre, et la file qu'il portait.
  int _since = 0;
  int _queueRev = 0;

  /// Commandes à envoyer, une à la fois et dans l'ordre.
  final List<Map<String, Object?>> _outbox = [];
  bool _sending = false;

  /// Commande l'autre appareil sans rien changer à ce qu'il joue. `null` si
  /// c'est fait, sinon le code de l'échec.
  Future<String?> controlPeer() async {
    final client = _client;
    if (client == null) return 'sync_not_paired';
    final session = ++_session;
    _outbox.clear();
    _since = _queueRev = 0;
    final answer = await client.watchPlayback(since: 0, rev: 0);
    if (session != _session) return null;
    switch (answer) {
      case Err(:final failure):
        return failure.code;
      case Ok(:final value):
        if (value['song'] == null || !_show(value)) return 'nothing_playing';
    }
    unawaited(_follow(session));
    return null;
  }

  /// Redevient indépendant ; l'autre appareil continue.
  Future<void> release() async {
    _session++;
    _outbox.clear();
    await _player.leaveRemote();
  }

  bool _show(Map<String, Object?> answer) {
    final next = decodeRemoteState(
      answer,
      _state,
      deviceLabel('${answer['deviceName']}', '${answer['platform']}'),
    );
    final since = answer['v'], rev = answer['rev'];
    if (next == null || since is! int || rev is! int) return false;
    _since = since;
    _queueRev = rev;
    _player.mirror(next, _send);
    return true;
  }

  /// Suit l'autre appareil jusqu'à ce que la lecture revienne ici.
  Future<void> _follow(int session) async {
    bool over() =>
        !_ref.mounted || session != _session || _state.remote == null;
    var misses = 0;
    while (!over()) {
      final client = _client;
      final answer = await client?.watchPlayback(since: _since, rev: _queueRev);
      if (over()) return;
      if (answer case Ok(:final value)) {
        if (value['remote'] == true) {
          // Il s'est mis à commander un autre lecteur : plus rien à suivre.
          await release();
          return;
        }
        // Une commande est en route : cet état ne la connaît pas encore.
        if (!_sending && _show(value)) {
          misses = 0;
          continue;
        }
        if (_sending) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          continue;
        }
      }
      misses++;
      if (misses == 2) await locate();
      if (over()) return;
      if (misses > 3) {
        final device = _state.remote;
        await release();
        _ref
            .read(amToastBusProvider)
            .emit(
              AmToastEvent(
                id: 'device',
                message: '$device ne répond plus.',
                description: 'Appuie sur lecture pour continuer ici.',
                variant: AmToastVariant.error,
              ),
            );
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  void _send(Map<String, Object?> command) {
    final action = command['do'];
    // Un curseur glissé : seule la dernière valeur compte.
    if (_outbox.isNotEmpty &&
        _outbox.last['do'] == action &&
        (action == 'volume' || action == 'seek')) {
      _outbox.removeLast();
    }
    _outbox.add({...command, 'rev': _queueRev});
    if (!_sending) unawaited(_flush());
  }

  Future<void> _flush() async {
    _sending = true;
    try {
      while (_outbox.isNotEmpty) {
        await _client?.command(_outbox.removeAt(0));
      }
    } finally {
      _sending = false;
    }
  }

  // --------------------------------------------------- demandé à l'autre

  /// Passe la lecture à l'autre appareil et le commande. `null` si elle y
  /// joue, sinon le code de l'échec — la musique reprend alors ici.
  Future<String?> sendToPeer() async {
    final client = _client;
    if (client == null) return 'sync_not_paired';
    if (_state.remote != null) return null;
    if (_state.status == PlayerStatus.loading) return 'player_loading';
    final wasPlaying = _state.status == PlayerStatus.playing;
    await pause();
    final checkpoint = _player.handoff();
    if (checkpoint == null) return 'nothing_playing';
    final code = switch (await client.sendPlayback(checkpoint.toJson())) {
      Ok(:final value) => value['playing'] == true ? null : 'peer_cannot_play',
      Err(:final failure) => failure.code,
    };
    if (code == null) {
      // Une ancienne version ne se laisse pas commander : elle joue, c'est tout.
      await controlPeer();
    } else if (wasPlaying &&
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
    // Déjà commandé et en pause : il revient en pause.
    final autoPlay = switch (_state) {
      PlayerState(remote: _?, :final status) =>
        status == PlayerStatus.playing || status == PlayerStatus.loading,
      _ => true,
    };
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
    return await _open(checkpoint, autoPlay: autoPlay) ? null : 'cannot_play';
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
  Future<bool> _open(
    PlaybackCheckpoint checkpoint, {
    bool autoPlay = true,
  }) async {
    await _fetch(checkpoint.queue[checkpoint.currentIndex]);
    await _player
        .restoreFromCheckpoint(
          checkpoint,
          autoPlay: autoPlay,
          queueIsPlayOrder: true,
        )
        .timeout(const Duration(seconds: 10), onTimeout: () {});
    return _state.status != PlayerStatus.failed;
  }

  /// Fichier ajouté à la main, pas encore copié ici : on le prend d'abord.
  Future<void> _fetch(Song song) async {
    final client = _client, files = _ref.read(localFileSyncProvider);
    if (song.id.startsWith('local_') && client != null && files != null) {
      await _onReceived(await files.pull(client, only: song.id));
    }
  }

  // ------------------------------------------------- demandé par l'autre

  @override
  Map<String, Object?> playback() => {
    // En télécommande, rien ne joue ici.
    'playing': _state.remote == null && _state.status == PlayerStatus.playing,
    'checkpoint': _state.remote == null ? _player.handoff()?.toJson() : null,
  };

  /// Numéro de l'état d'ici : change à chaque nouvelle à transmettre. Part de
  /// l'heure pour ne jamais retomber sur celui d'une session passée.
  int _version = DateTime.now().millisecondsSinceEpoch;
  int _rev = DateTime.now().millisecondsSinceEpoch;
  Completer<void> _changed = Completer<void>();
  ProviderSubscription<PlayerState>? _watched;

  /// Dernière position transmise et temps écoulé depuis : la télécommande
  /// avance seule, seul un écart (saut, coupure) lui est signalé.
  Duration _told = Duration.zero;
  final Stopwatch _sinceTold = Stopwatch();

  void _onPlayer(PlayerState? before, PlayerState now) {
    if (before == null) return;
    final expected = now.status == PlayerStatus.playing
        ? _told + _sinceTold.elapsed * now.rate
        : _told;
    final jumped = (now.position - expected).abs() > const Duration(seconds: 1);
    if (!jumped && now.copyWith(position: before.position) == before) return;
    if (!identical(now.queue, before.queue) ||
        !identical(now.playOrder, before.playOrder) ||
        !identical(now.suggestedIds, before.suggestedIds)) {
      _rev++;
    }
    _tell(now);
    _version++;
    _changed.complete();
    _changed = Completer<void>();
  }

  void _tell(PlayerState state) {
    _told = state.position;
    _sinceTold
      ..reset()
      ..start();
  }

  @override
  Future<Map<String, Object?>> watch({
    required int since,
    required int rev,
  }) async {
    _watched ??= _ref.listen(playerControllerProvider, _onPlayer);
    if (since == _version) {
      await _changed.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      );
    }
    final state = _state;
    if (state.remote != null) return const {'remote': true};
    _tell(state);
    return {
      'v': _version,
      'rev': _rev,
      ...encodeRemoteState(state, withQueue: rev != _rev),
    };
  }

  @override
  Future<void> command(Map<String, Object?> command) async {
    // Ce lecteur commande lui-même l'autre : l'ordre tournerait en rond.
    if (_state.remote != null) return;
    // Lancer un titre attend le réseau : l'état suivant dira s'il joue.
    await _run(command)
        .timeout(const Duration(milliseconds: 300), onTimeout: () {});
  }

  Future<void> _run(Map<String, Object?> command) async {
    // Un rang ne vaut que pour la file que la télécommande a sous les yeux.
    final sameQueue = command['rev'] == _rev;
    final song = switch (command['song']) {
      final Map<Object?, Object?> raw => PlaybackCheckpoint.songFromJson(raw),
      _ => null,
    };
    switch (command) {
      case {'do': 'setQueue', 'start': final int start}:
        final songs = decodeSongs(command['songs']);
        if (songs == null) return;
        if (start >= 0 && start < songs.length) await _fetch(songs[start]);
        await _player.setQueue(songs, startIndex: start);
      case {'do': 'playAt', 'index': final int index} when sameQueue:
        if (index < 0 || index >= _state.queue.length) return;
        await _fetch(_state.queue[index]);
        await _player.playAt(index);
      case {'do': 'playNext'} when song != null:
        _player.playNext(song);
      case {'do': 'addToQueue'} when song != null:
        _player.addToQueue(song);
      case {'do': 'remove', 'index': final int index} when sameQueue:
        await _player.removeFromQueue(index);
      case {'do': 'reorder', 'from': final int from, 'to': final int to}
          when sameQueue:
        await _player.reorderQueue(from, to);
      case {'do': 'move', 'from': final int from, 'to': final int to}
          when sameQueue:
        await _player.moveUpcoming(from, to);
      case {'do': 'playing', 'value': final bool play}:
        if (play != (_state.status == PlayerStatus.playing)) {
          await _player.togglePlayPause();
        }
      case {'do': 'seek', 'ms': final int ms}:
        await _player.seekTo(Duration(milliseconds: ms));
      case {'do': 'next'}:
        await _player.next();
      case {'do': 'previous'}:
        await _player.previous();
      case {'do': 'retry'}:
        await _player.retry();
      case {'do': 'repeat', 'mode': final String name}:
        final mode = RepeatMode.values.asNameMap()[name];
        if (mode != null) _player.setRepeatMode(mode);
      case {'do': 'shuffle', 'value': final bool value}:
        _player.setShuffle(value);
      case {'do': 'smartShuffle', 'value': final bool value}:
        _player.setSmartShuffle(value);
      case {'do': 'muted', 'value': final bool value}:
        if (value != _state.muted) await _player.toggleMute();
      case {'do': 'volume', 'value': final num value}:
        await _player.setVolume(value.toDouble());
      case {'do': 'rate', 'value': final num value}:
        await _player.setRate(value.toDouble());
      case {'do': 'stopAtTrackEnd', 'value': final bool value}:
        _player.setStopAtTrackEnd(value);
    }
  }

  @override
  Future<bool> play(Map<String, Object?> checkpoint) async {
    final received = PlaybackCheckpoint.fromJson(checkpoint);
    return received != null && await _open(received);
  }

  @override
  Future<void> pause() async {
    if (_state.remote == null && _state.status == PlayerStatus.playing) {
      await _player.togglePlayPause();
    }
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
