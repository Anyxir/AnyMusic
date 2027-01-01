/// Page Playlists du bureau : accès rapides, playlists en cartes, derniers
/// titres aimés et artistes. Le mobile garde sa liste.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:anymusic/features/artist/liked_artists_controller.dart';
import 'package:anymusic/features/artist/presentation/artist_screen.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlist_playback.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlist_failure_banner.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/playlist_mosaic.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const double _gap = AppSpacing.md;
const int _maxQuickTiles = 8;

class PlaylistsGrid extends ConsumerWidget {
  const PlaylistsGrid({
    required this.playlists,
    required this.onCreate,
    required this.onImport,
    super.key,
    this.failure,
  });

  final List<Playlist> playlists;
  final VoidCallback onCreate;
  final VoidCallback onImport;
  final Failure? failure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liked = playlists.where((p) => p.isLikedSongs).firstOrNull;
    final others = playlists.where((p) => !p.isLikedSongs).toList();
    final artists = ref.watch(likedArtistsControllerProvider);
    final quick = [?liked, ...others].take(_maxQuickTiles).toList();

    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth - 2 * AppSpacing.lg;
        final tileColumns = (width / 230).floor().clamp(1, 4);
        // Cartes d'environ 190 px : une rangée remplit toujours la largeur.
        final columns = math.max(2, (width / 190).floor());
        final cardWidth = (width - (columns - 1) * _gap) / columns;
        final cardGrid = SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisExtent: cardWidth + LucidMediaCard.textHeight,
          crossAxisSpacing: _gap,
          mainAxisSpacing: _gap,
        );

        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverList.list(
                    children: [
                      if (failure != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: PlaylistFailureBanner(failure: failure!),
                        ),
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.sm,
                        children: [
                          _Chip(
                            key: const Key('playlists-create'),
                            icon: MingCuteIcons.addLine,
                            label: 'Créer une playlist',
                            onTap: onCreate,
                          ),
                          _Chip(
                            key: const Key('playlists-import'),
                            icon: MingCuteIcons.downloadLine,
                            label: 'Importer une playlist',
                            onTap: onImport,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                  ),
                  SliverGrid.builder(
                    itemCount: quick.length,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: tileColumns,
                      mainAxisExtent: LucidQuickTile.height,
                      crossAxisSpacing: AppSpacing.sm,
                      mainAxisSpacing: AppSpacing.sm,
                    ),
                    itemBuilder: (context, i) => AmEntrance(
                      key: ValueKey('quick-${quick[i].id}'),
                      index: i,
                      id: 'quick-${quick[i].id}',
                      child: _QuickPlaylist(quick[i]),
                    ),
                  ),
                  if (others.isNotEmpty) ...[
                    const _Heading('Vos playlists'),
                    SliverGrid.builder(
                      itemCount: others.length,
                      gridDelegate: cardGrid,
                      itemBuilder: (context, i) => AmEntrance(
                        key: ValueKey('card-${others[i].id}'),
                        index: i + 2,
                        id: 'playlists-${others[i].id}',
                        child: _PlaylistCard(others[i]),
                      ),
                    ),
                  ],
                  if (liked != null && liked.songs.isNotEmpty) ...[
                    _Heading(
                      'Vos titres aimés',
                      onShowAll: () => _openPlaylist(context, liked),
                    ),
                    SliverGrid.builder(
                      itemCount: math.min(columns, liked.songs.length),
                      gridDelegate: cardGrid,
                      itemBuilder: (context, i) => AmEntrance(
                        key: ValueKey('liked-${liked.songs[i].id}'),
                        index: i + 3,
                        id: 'liked-song-${liked.songs[i].id}',
                        child: _SongCard(playlist: liked, index: i),
                      ),
                    ),
                  ],
                  if (artists.isNotEmpty) ...[
                    const _Heading('Vos artistes'),
                    SliverGrid.builder(
                      itemCount: artists.length,
                      gridDelegate: cardGrid,
                      itemBuilder: (context, i) => AmEntrance(
                        key: ValueKey('artist-${artists[i].id}'),
                        index: i + 4,
                        id: 'liked-artist-${artists[i].id}',
                        child: LucidMediaCard(
                          key: Key('artist-card-${artists[i].id}'),
                          artwork: (side) =>
                              _ArtistImage(artist: artists[i], side: side),
                          title: artists[i].name,
                          subtitle: 'Artiste',
                          onTap: () => _openArtist(context, artists[i]),
                        ),
                      ),
                    ),
                  ],
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.xxl),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

String _countLabel(int count) =>
    count <= 1 ? '$count morceau' : '$count morceaux';

/// Lit [playlist], ou bascule lecture / pause si elle est déjà en cours.
void _togglePlaylist(
  WidgetRef ref,
  Playlist playlist, {
  required bool current,
}) {
  unawaited(
    current
        ? ref.read(playerControllerProvider.notifier).togglePlayPause()
        : ref
              .read(playlistsControllerProvider.notifier)
              .playPlaylist(playlist.id),
  );
}

(bool current, bool playing) _watchPlayback(WidgetRef ref, Playlist playlist) =>
    ref.watch(
      playerControllerProvider.select(
        (s) =>
            (isPlaylistCurrent(s, playlist), s.status == PlayerStatus.playing),
      ),
    );

class _QuickPlaylist extends ConsumerWidget {
  const _QuickPlaylist(this.playlist);

  final Playlist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (current, playing) = _watchPlayback(ref, playlist);
    return LucidQuickTile(
      key: playlist.isLikedSongs ? const Key('liked-card') : null,
      artwork: PlaylistMosaic(
        playlist: playlist,
        size: LucidQuickTile.height,
        borderRadius: BorderRadius.zero,
      ),
      title: playlist.name,
      current: current,
      playing: playing,
      onTap: () => _openPlaylist(context, playlist),
      onPlay: playlist.songs.isEmpty
          ? null
          : () => _togglePlaylist(ref, playlist, current: current),
    );
  }
}

class _PlaylistCard extends ConsumerWidget {
  const _PlaylistCard(this.playlist);

  final Playlist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (current, playing) = _watchPlayback(ref, playlist);
    return LucidMediaCard(
      key: Key('playlist-card-${playlist.id}'),
      artwork: (side) => PlaylistMosaic(playlist: playlist, size: side),
      title: playlist.name,
      subtitle: _countLabel(playlist.songs.length),
      current: current,
      playing: playing,
      onTap: () => _openPlaylist(context, playlist),
      onPlay: playlist.songs.isEmpty
          ? null
          : () => _togglePlaylist(ref, playlist, current: current),
    );
  }
}

/// Morceau aimé : le lancer lit les titres aimés à partir de lui.
class _SongCard extends ConsumerWidget {
  const _SongCard({required this.playlist, required this.index});

  final Playlist playlist;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = playlist.songs[index];
    final (current, playing) = ref.watch(
      playerControllerProvider.select(
        (s) => (s.song?.id == song.id, s.status == PlayerStatus.playing),
      ),
    );
    void play() => unawaited(
      current
          ? ref.read(playerControllerProvider.notifier).togglePlayPause()
          : ref
                .read(playlistsControllerProvider.notifier)
                .playPlaylist(playlist.id, startIndex: index),
    );
    return LucidMediaCard(
      artwork: (side) => SongCover(url: song.coverUrl, size: side),
      title: song.title,
      subtitle: song.artists.join(', '),
      current: current,
      playing: playing,
      onTap: play,
      onPlay: play,
    );
  }
}

class _ArtistImage extends StatelessWidget {
  const _ArtistImage({required this.artist, required this.side});

  final LikedArtist artist;
  final double side;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: SongCover(url: artist.imageUrl, size: side, radius: side / 2),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.onShowAll});

  final String title;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl, bottom: AppSpacing.md),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: AppText.h2),
            ),
          ),
          if (onShowAll != null)
            TextButton(
              onPressed: onShowAll,
              child: const Text('Tout afficher'),
            ),
        ],
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Pressable(
      onTap: onTap,
      builder: (context, highlighted) => AnimatedContainer(
        duration: AppMotion.of(context, AppMotion.normal),
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        decoration: BoxDecoration(
          color: highlighted ? AppPalette.goldSubtle : const Color(0x17F5F2EC),
          borderRadius: AppRadius.brSm,
          border: Border.all(
            color: highlighted ? AppGlass.rimHighlighted : AppGlass.rim,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              icon,
              fontSize: 18,
              color: highlighted ? AppPalette.gold : AppPalette.textPrimary,
            ),
            const SizedBox(width: AppSpacing.sm),
            Text(label, style: AppText.label),
          ],
        ),
      ),
    ),
  );
}

/// Ouvre une playlist, avec ou sans routeur (montage isolé).
void _openPlaylist(BuildContext context, Playlist playlist) {
  final router = GoRouter.maybeOf(context);
  if (router != null) {
    unawaited(
      router.pushNamed('playlist', pathParameters: {'id': playlist.id}),
    );
    return;
  }
  unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailScreen(playlistId: playlist.id),
      ),
    ),
  );
}

void _openArtist(BuildContext context, LikedArtist artist) {
  final router = GoRouter.maybeOf(context);
  if (router != null) {
    unawaited(router.pushNamed('artist', pathParameters: {'id': artist.id}));
    return;
  }
  unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArtistScreen(artistId: artist.id),
      ),
    ),
  );
}
