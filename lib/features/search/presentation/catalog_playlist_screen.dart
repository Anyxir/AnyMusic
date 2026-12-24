/// Playlist publique du catalogue, ouverte depuis la recherche : lecture,
/// téléchargement et ajout à ses propres playlists. Rien n'y est modifiable.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/playlists/playlist_playback.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart'
    show showAddSongsToPlaylistSheet;
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/features/search/search_view.dart'
    show searchErrorMessage;
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/am_page_background.dart';
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:anymusic/shared/widgets/lucid_song_table.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

class CatalogPlaylistScreen extends ConsumerWidget {
  const CatalogPlaylistScreen({required this.playlistId, super.key});

  final String playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlist = ref.watch(catalogPlaylistProvider(playlistId));
    final body = playlist.when(
      data: (value) => value.songs.isEmpty
          ? const Center(child: StateView.empty(title: 'Aucun morceau'))
          : _Content(playlist: value),
      loading: () => const Center(
        child: StateView.loading(label: 'Chargement de la playlist…'),
      ),
      error: (error, _) => Center(
        child: StateView.error(
          message: searchErrorMessage(error),
          onRetry: () => ref.invalidate(catalogPlaylistProvider(playlistId)),
        ),
      ),
    );

    // Bureau : la coquille porte déjà fond, retour et lecteur.
    if (LucidShellScope.isActive(context)) {
      return Material(
        key: const Key('catalog-playlist-screen'),
        type: MaterialType.transparency,
        child: body,
      );
    }
    final hasMini = ref.watch(
      playerControllerProvider.select((s) => s.song != null),
    );
    return Material(
      key: const Key('catalog-playlist-screen'),
      type: MaterialType.transparency,
      child: GlassScaffold(
        extendBody: false,
        background: AmPageBackground(coverUrl: playlist.value?.coverUrl),
        appBar: GlassAppBar(
          leading: Material(
            type: MaterialType.transparency,
            child: IconButton(
              key: const Key('catalog-playlist-back'),
              tooltip: 'Retour',
              onPressed: () =>
                  context.canPop() ? context.pop() : context.goNamed('search'),
              icon: const AppIcon(MingCuteIcons.arrowLeftLine),
            ),
          ),
          title: Text(playlist.value?.name ?? 'Playlist', style: AppText.h3),
        ),
        body: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: Column(
            children: [
              Expanded(
                child: SafeArea(bottom: !hasMini, child: body),
              ),
              if (hasMini) const SafeArea(top: false, child: MiniPlayer()),
            ],
          ),
        ),
      ),
    );
  }
}

class _Content extends ConsumerStatefulWidget {
  const _Content({required this.playlist});

  final Playlist playlist;

  @override
  ConsumerState<_Content> createState() => _ContentState();
}

class _ContentState extends ConsumerState<_Content> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lucid = LucidShellScope.isActive(context);
    final playlist = widget.playlist;
    final songs = playlist.songs;
    final player = ref.read(playerControllerProvider.notifier);
    final (current, playing) = ref.watch(
      playerControllerProvider.select(
        (s) => (isQueueCurrent(s, songs), s.status == PlayerStatus.playing),
      ),
    );
    final downloading = ref.watch(
      downloadsControllerProvider.select((s) => s.queue != null),
    );
    final count = Text(
      songs.length == 1 ? '1 morceau' : '${songs.length} morceaux',
      style: AppText.bodyStrong.copyWith(color: AppPalette.textSecondary),
    );

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: lucid
              ? LucidPageBanner(
                  imageUrl: playlist.coverUrl,
                  artwork: SongCover(
                    url: playlist.coverUrl,
                    size: LucidPageBanner.artworkSide,
                  ),
                  overline: 'Playlist',
                  title: Text(
                    playlist.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: LucidPageBanner.titleStyle(playlist.name),
                  ),
                  meta: count,
                  scroll: _scroll,
                )
              : Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Row(
                    children: [
                      SongCover(url: playlist.coverUrl, size: 104),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              playlist.name,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.h2,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            count,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                LucidPlayButton(
                  key: const Key('catalog-playlist-play'),
                  size: 56,
                  playing: current && playing,
                  label: current && playing
                      ? 'Mettre en pause'
                      : 'Lire la playlist ${playlist.name}',
                  onPressed: () => unawaited(
                    current ? player.togglePlayPause() : player.setQueue(songs),
                  ),
                ),
                const SizedBox(width: AppSpacing.lg),
                LucidAction(
                  icon: MingCuteIcons.shuffleLine,
                  tooltip: 'Lecture aléatoire',
                  onPressed: () {
                    player.setShuffle(true);
                    unawaited(
                      player.setQueue(
                        List<Song>.of(songs)..shuffle(math.Random()),
                      ),
                    );
                  },
                ),
                LucidAction(
                  key: const Key('catalog-playlist-add'),
                  icon: MingCuteIcons.addCircleLine,
                  tooltip: 'Ajouter à une de vos playlists',
                  onPressed: () =>
                      showAddSongsToPlaylistSheet(context, songs: songs),
                ),
                LucidAction(
                  icon: MingCuteIcons.downloadLine,
                  tooltip: 'Télécharger la playlist',
                  onPressed: downloading
                      ? null
                      : () => ref
                            .read(downloadsControllerProvider.notifier)
                            .downloadAll(songs),
                ),
              ],
            ),
          ),
        ),
        if (lucid)
          LucidSongTable(
            sliver: SliverFixedExtentList.builder(
              itemExtent: LucidSongRow.height,
              itemCount: songs.length,
              itemBuilder: (context, i) => LucidSongRow(
                song: songs[i],
                index: i,
                entranceId: 'catalog-${playlist.id}-$i',
                onPlay: () => unawaited(player.setQueue(songs, startIndex: i)),
              ),
            ),
          )
        else
          SliverList.builder(
            itemCount: songs.length,
            itemBuilder: (context, i) => AmEntrance(
              index: i,
              id: 'catalog-${playlist.id}-$i',
              child: SongTile(
                song: songs[i],
                showDownload: true,
                onPlay: () {
                  unawaited(player.setQueue(songs, startIndex: i));
                  unawaited(context.pushNamed('player'));
                },
                onOpenMenu: (position, preferBelow) => openSongRowMenu(
                  context,
                  song: songs[i],
                  position: position,
                  preferBelow: preferBelow,
                ),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
      ],
    );
  }
}
