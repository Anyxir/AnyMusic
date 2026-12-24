import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';

/// Vrai si la file du lecteur est exactement [songs], dans cet ordre.
///
/// Le lecteur ne retient pas d'où vient sa file : c'est le contenu qui fait
/// foi. Une file modifiée à la main n'est donc plus « la playlist ».
bool isQueueCurrent(PlayerState state, List<Song> songs) {
  final queue = state.queue;
  if (queue.isEmpty || queue.length != songs.length) return false;
  for (var i = 0; i < queue.length; i++) {
    if (queue[i].id != songs[i].id) return false;
  }
  return true;
}

/// Vrai si la playlist [playlist] est la file en cours du lecteur.
bool isPlaylistCurrent(PlayerState state, Playlist playlist) =>
    isQueueCurrent(state, playlist.songs);
