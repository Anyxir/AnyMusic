/// Fiche artiste de la coquille Lucid : bannière, actions, puis les titres
/// populaires en tableau (cinq, puis tous à la demande).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:anymusic/features/artist/liked_artists_controller.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlist_playback.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart'
    show showAddSongsToPlaylistSheet;
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/lucid_song_table.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const int _collapsedCount = 5;

class LucidArtistView extends ConsumerStatefulWidget {
  const LucidArtistView({
    required this.detail,
    required this.avatar,
    super.key,
    this.notices = const [],
  });

  final ArtistDetail detail;
  final Widget avatar;
  final List<Widget> notices;

  @override
  ConsumerState<LucidArtistView> createState() => _LucidArtistViewState();
}

class _LucidArtistViewState extends ConsumerState<LucidArtistView> {
  final ScrollController _scroll = ScrollController();
  bool _expanded = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final songs = detail.topSongs;
    final player = ref.read(playerControllerProvider.notifier);
    final (current, playing) = ref.watch(
      playerControllerProvider.select(
        (s) => (isQueueCurrent(s, songs), s.status == PlayerStatus.playing),
      ),
    );
    final downloading = ref.watch(
      downloadsControllerProvider.select((s) => s.queue != null),
    );
    final liked = ref
        .watch(likedArtistsControllerProvider)
        .any((a) => a.id == detail.id);
    final shown = _expanded
        ? songs.length
        : math.min(songs.length, _collapsedCount);

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: LucidPageBanner(
            imageUrl: detail.imageUrl,
            artwork: ClipOval(child: widget.avatar),
            overline: 'Artiste',
            title: Text(
              detail.name,
              key: const Key('artist-name'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: LucidPageBanner.titleStyle(detail.name),
            ),
            meta: Text(
              songs.length <= 1
                  ? '${songs.length} morceau'
                  : '${songs.length} morceaux',
              key: const Key('artist-count'),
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
                  LucidPlayButton(
                    key: const Key('artist-play'),
                    size: 56,
                    playing: current && playing,
                    label: current && playing
                        ? 'Mettre en pause'
                        : 'Lire ${detail.name}',
                    onPressed: () => unawaited(
                      current
                          ? player.togglePlayPause()
                          : player.setQueue(songs),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.lg),
                  LucidAction(
                    key: const Key('artist-shuffle'),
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
                    key: const Key('artist-like'),
                    icon: liked
                        ? MingCuteIcons.heartFill
                        : MingCuteIcons.heartLine,
                    color: liked ? AppPalette.gold : null,
                    tooltip: liked
                        ? 'Retirer des artistes aimés'
                        : 'Ajouter aux artistes aimés',
                    onPressed: () => ref
                        .read(likedArtistsControllerProvider.notifier)
                        .toggle(
                          LikedArtist(
                            id: detail.id,
                            name: detail.name,
                            imageUrl: detail.imageUrl,
                          ),
                        ),
                  ),
                  LucidAction(
                    key: const Key('artist-add'),
                    icon: MingCuteIcons.addCircleLine,
                    tooltip: 'Ajouter à une playlist',
                    onPressed: () =>
                        showAddSongsToPlaylistSheet(context, songs: songs),
                  ),
                  LucidAction(
                    key: const Key('artist-download'),
                    icon: MingCuteIcons.downloadLine,
                    tooltip: 'Télécharger les morceaux',
                    onPressed: downloading
                        ? null
                        : () => ref
                              .read(downloadsControllerProvider.notifier)
                              .downloadAll(songs),
                  ),
                ],
              ),
              if (detail.bio case final bio? when bio.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                Text(
                  bio,
                  key: const Key('artist-bio'),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.secondary,
                ),
              ],
              const SizedBox(height: AppSpacing.xl),
              Row(
                children: [
                  Expanded(child: Text('Titres populaires', style: AppText.h2)),
                  if (songs.length > _collapsedCount)
                    TextButton(
                      key: const Key('artist-show-all'),
                      onPressed: () => setState(() => _expanded = !_expanded),
                      child: Text(_expanded ? 'Réduire' : 'Tout afficher'),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
          ),
        ),
        LucidSongTable(
          sliver: SliverFixedExtentList.builder(
            itemExtent: LucidSongRow.height,
            itemCount: shown,
            itemBuilder: (context, i) => LucidSongRow(
              key: ValueKey(songs[i].id),
              song: songs[i],
              index: i,
              entranceId: 'artist-${detail.id}-${songs[i].id}',
              onPlay: () => unawaited(player.setQueue(songs, startIndex: i)),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
      ],
    );
  }
}
