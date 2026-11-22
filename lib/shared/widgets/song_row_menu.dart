/// Helper d'ouverture du menu de rangee (E-24, Lot I).
///
/// Branche les 4 actions REELLES d'AnyMusic sur les providers :
/// - « Lire ensuite » / « Ajouter a la file » → [PlayerNotifier]
///   (`playNext` / `addToQueue`) ;
/// - « J'aime » → `PlaylistsNotifier.toggleLike` ;
/// - « Ajouter a la playlist » → [showAddToPlaylistSheet].
///
/// Aucun ref a threader : le container se lit via `ProviderScope.containerOf`
/// au moment du clic. `preferBelow: true` → menu dropdown (bouton ⋮),
/// `false` → menu contextuel (clic droit).
library;

import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:anymusic/shared/widgets/song_context_menu.dart';
import 'package:anymusic/shared/widgets/song_dropdown_menu.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<bool> openSongRowMenu(
  BuildContext context, {
  required Song song,
  required Offset position,
  required bool preferBelow,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  final player = container.read(playerControllerProvider.notifier);
  final playlists = container.read(playlistsControllerProvider.notifier);

  final onPlayNext = () => player.playNext(song);
  final onAddToQueue = () => player.addToQueue(song);
  final onToggleLike = () => playlists.toggleLike(song);
  final onAddToPlaylist = () => showAddToPlaylistSheet(
    context,
    song: song,
  );

  return preferBelow
      ? showSongDropdownMenu(
          context: context,
          song: song,
          position: position,
          preferBelow: true,
          onPlayNext: onPlayNext,
          onAddToQueue: onAddToQueue,
          onToggleLike: onToggleLike,
          onAddToPlaylist: onAddToPlaylist,
        )
      : showSongContextMenu(
          context: context,
          song: song,
          position: position,
          onPlayNext: onPlayNext,
          onAddToQueue: onAddToQueue,
          onToggleLike: onToggleLike,
          onAddToPlaylist: onAddToPlaylist,
        );
}
