/// État du lecteur tel qu'il voyage de l'appareil qui joue à celui qui le
/// commande.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';

/// [withQueue] : file et ordre d'écoute joints. Ils pèsent lourd et changent
/// rarement.
Map<String, Object?> encodeRemoteState(
  PlayerState state, {
  required bool withQueue,
}) => {
  'status': state.status.name,
  'song': state.song == null
      ? null
      : PlaybackCheckpoint.songToJson(state.song!),
  'positionMs': state.position.inMilliseconds,
  'durationMs': state.duration?.inMilliseconds,
  'index': state.currentIndex,
  'repeat': state.repeatMode.name,
  'shuffle': state.shuffle,
  'smartShuffle': state.smartShuffle,
  'muted': state.muted,
  'volume': state.volume,
  'rate': state.rate,
  'stopAtTrackEnd': state.stopAtTrackEnd,
  if (withQueue) ...{
    'queue': [for (final s in state.queue) PlaybackCheckpoint.songToJson(s)],
    'playOrder': state.playOrder,
    'suggestedIds': [...state.suggestedIds],
  },
};

/// Morceaux de [raw], ou `null` si un seul est illisible.
List<Song>? decodeSongs(Object? raw) {
  if (raw is! List) return null;
  final songs = [
    for (final item in raw)
      if (item is Map) ?PlaybackCheckpoint.songFromJson(item),
  ];
  return songs.length == raw.length ? List.unmodifiable(songs) : null;
}

/// Relit [json], reçu de l'appareil [device] ; `null` s'il est incohérent.
/// Sans file jointe, celle de [known] vaut toujours.
PlayerState? decodeRemoteState(
  Map<String, Object?> json,
  PlayerState known,
  String device,
) {
  var queue = known.queue;
  var order = known.playOrder;
  var suggested = known.suggestedIds;
  if (json.containsKey('queue')) {
    final songs = decodeSongs(json['queue']);
    if (songs == null) return null;
    queue = songs;
    final rawOrder = json['playOrder'], rawIds = json['suggestedIds'];
    order = rawOrder is List
        ? List.unmodifiable(rawOrder.whereType<int>())
        : null;
    suggested = {if (rawIds is List) ...rawIds.whereType<String>()};
  }
  bool inQueue(int i) => i >= 0 && i < queue.length;
  if (order != null &&
      (order.length != queue.length || !order.every(inQueue))) {
    return null;
  }
  final index = json['index'];
  if (index != null && (index is! int || !inQueue(index))) return null;
  final status = PlayerStatus.values.asNameMap()[json['status']];
  final repeat = RepeatMode.values.asNameMap()[json['repeat']];
  final position = json['positionMs'], duration = json['durationMs'];
  final volume = json['volume'], rate = json['rate'];
  if (status == null ||
      repeat == null ||
      position is! int ||
      volume is! num ||
      rate is! num ||
      rate <= 0) {
    return null;
  }
  final song = json['song'];
  return PlayerState(
    song: song is Map ? PlaybackCheckpoint.songFromJson(song) : null,
    status: status,
    position: Duration(milliseconds: position),
    duration: duration is int ? Duration(milliseconds: duration) : null,
    failure: status == PlayerStatus.failed
        ? const PlaybackFailure(PlaybackFailureReason.unknown)
        : null,
    queue: queue,
    currentIndex: index as int?,
    repeatMode: repeat,
    shuffle: json['shuffle'] == true,
    smartShuffle: json['smartShuffle'] == true,
    playOrder: order,
    suggestedIds: suggested,
    muted: json['muted'] == true,
    volume: volume.clamp(0, 1).toDouble(),
    rate: rate.toDouble(),
    stopAtTrackEnd: json['stopAtTrackEnd'] == true,
    remote: device,
  );
}
