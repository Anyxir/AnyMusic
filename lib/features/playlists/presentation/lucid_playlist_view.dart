/// Page playlist de la coquille Lucid : bannière de pochette, grand bouton
/// de lecture, puis les morceaux en tableau dense.
library;

import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlist_playback.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/lucid_song_table.dart';
import 'package:anymusic/shared/widgets/playlist_mosaic.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LucidPlaylistView extends ConsumerStatefulWidget {
  const LucidPlaylistView({
    required this.playlist,
    required this.title,
    required this.meta,
    required this.onRename,
    required this.onDelete,
    super.key,
    this.notices = const [],
  });

  final Playlist playlist;

  /// Nom, éventuellement modifiable sur place.
  final Widget title;

  /// Nombre de morceaux et durée.
  final String meta;

  /// `null` pour les titres aimés : ni renommables ni supprimables.
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  /// Bandeau d'échec, avancement de la file de téléchargement.
  final List<Widget> notices;

  @override
  ConsumerState<LucidPlaylistView> createState() => _LucidPlaylistViewState();
}

class _LucidPlaylistViewState extends ConsumerState<LucidPlaylistView> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playlist = widget.playlist;
    final songs = playlist.songs;
    final notifier = ref.read(playlistsControllerProvider.notifier);
    final player = ref.read(playerControllerProvider.notifier);
    final (current, playing) = ref.watch(
      playerControllerProvider.select(
        (s) =>
            (isPlaylistCurrent(s, playlist), s.status == PlayerStatus.playing),
      ),
    );
    final downloading = ref.watch(
      downloadsControllerProvider.select((s) => s.queue != null),
    );

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: LucidPageBanner(
            imageUrl: playlistCoverUrl(playlist),
            artwork: PlaylistMosaic(
              playlist: playlist,
              size: LucidPageBanner.artworkSide,
              borderRadius: AppRadius.brMd,
            ),
            overline: playlist.isLikedSongs ? 'Vos favoris' : 'Playlist',
            title: widget.title,
            meta: Text(
              widget.meta,
              key: const Key('playlist-detail-count'),
              style: AppText.bodyStrong.copyWith(
                color: AppPalette.textSecondary,
              ),
            ),
            scroll: _scroll,
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverList.list(
            children: [
              for (final notice in widget.notices)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: notice,
                ),
              Row(
                children: [
                  if (songs.isNotEmpty) ...[
                    LucidPlayButton(
                      key: const Key('playlist-play'),
                      size: 56,
                      playing: current && playing,
                      label: current && playing
                          ? 'Mettre en pause'
                          : 'Lire la playlist ${playlist.name}',
                      onPressed: () => unawaited(
                        current
                            ? player.togglePlayPause()
                            : notifier.playPlaylist(playlist.id),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.lg),
                    LucidAction(
                      key: const Key('playlist-download'),
                      icon: MingCuteIcons.downloadLine,
                      tooltip: 'Télécharger la playlist',
                      onPressed: downloading
                          ? null
                          : () => ref
                                .read(downloadsControllerProvider.notifier)
                                .downloadAll(songs),
                    ),
                  ],
                  LucidAction(
                    key: const Key('playlist-add-from-player'),
                    icon: MingCuteIcons.addCircleLine,
                    tooltip: 'Ajouter des morceaux depuis le lecteur',
                    onPressed: () => showAddFromPlayerSheet(
                      context,
                      playlistId: playlist.id,
                    ),
                  ),
                  if (widget.onRename != null)
                    LucidAction(
                      key: const Key('playlist-detail-rename'),
                      icon: MingCuteIcons.pencilLine,
                      tooltip: 'Renommer la playlist',
                      onPressed: widget.onRename,
                    ),
                  if (widget.onDelete != null)
                    LucidAction(
                      key: const Key('playlist-detail-delete'),
                      icon: MingCuteIcons.deleteLine,
                      tooltip: 'Supprimer la playlist',
                      onPressed: widget.onDelete,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              if (songs.isEmpty)
                const StateView.empty(
                  key: Key('playlist-empty'),
                  title: 'Aucun morceau',
                  message:
                      'Ajoutez des morceaux depuis le lecteur pour remplir '
                      'cette playlist.',
                ),
            ],
          ),
        ),
        if (songs.isNotEmpty)
          LucidSongTable(
            sliver: SliverReorderableList(
              itemCount: songs.length,
              itemExtent: LucidSongRow.height,
              onReorderItem: (from, to) =>
                  notifier.reorder(playlist.id, from, to),
              proxyDecorator: (child, _, _) => Material(
                color: AppPalette.surfaceHighest,
                borderRadius: AppRadius.brSm,
                child: child,
              ),
              itemBuilder: (context, i) => LucidSongRow(
                key: ValueKey(songs[i].id),
                song: songs[i],
                index: i,
                entranceId: 'playlist-${playlist.id}-${songs[i].id}',
                onPlay: () => unawaited(
                  notifier.playPlaylist(playlist.id, startIndex: i),
                ),
                hoverActions: [
                  LucidAction(
                    icon: MingCuteIcons.closeLine,
                    size: 18,
                    tooltip: 'Retirer de la playlist',
                    onPressed: () => unawaited(
                      notifier.removeSong(playlist.id, songs[i].id),
                    ),
                  ),
                  ReorderableDragStartListener(
                    index: i,
                    child: Semantics(
                      label: 'Déplacer ${songs[i].title}',
                      child: const MouseRegion(
                        cursor: SystemMouseCursors.grab,
                        child: SizedBox.square(
                          dimension: 36,
                          child: Center(
                            child: AppIcon(
                              ControlIcons.dragHandle,
                              fontSize: 18,
                              color: AppPalette.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
      ],
    );
  }
}
