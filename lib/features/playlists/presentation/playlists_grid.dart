/// Grille de cartes playlists (design refonte 2026-11-16) :
/// Carte "Titres aimes" + cartes playlists (collage 2x2) + section Artistes.
/// Desktop uniquement ; mobile garde la liste existante.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:anymusic/features/artist/liked_artists_controller.dart';

import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Grille de playlists : Liked + playlists + section Artistes.
class PlaylistsGrid extends ConsumerWidget {
  const PlaylistsGrid({
    super.key,
    required this.playlists,
    this.failure,
  });

  final List<Playlist> playlists;
  final Failure? failure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.linerTokens;

    final likedPlaylist = playlists.where((p) => p.isLikedSongs).firstOrNull;
    final otherPlaylists = playlists.where((p) => !p.isLikedSongs).toList();
    final likedArtists = ref.watch(likedArtistsControllerProvider);

    final slivers = <Widget>[];

    if (failure != null) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(tokens.spaceMd),
            child: _FailureBanner(failure: failure!),
          ),
        ),
      );
      slivers.add(SliverToBoxAdapter(child: SizedBox(height: tokens.spaceMd)));
    }

    slivers.add(
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceXl * 4,
        ),
        sliver: _buildContentSliver(
          tokens: tokens,
          likedPlaylist: likedPlaylist,
          otherPlaylists: otherPlaylists,
          likedArtists: likedArtists,
        ),
      ),
    );

    return CustomScrollView(slivers: slivers);
  }

  Widget _buildContentSliver({
    required LinerTokens tokens,
    required Playlist? likedPlaylist,
    required List<Playlist> otherPlaylists,
    required List<LikedArtist> likedArtists,
  }) {
    final hasPlaylists = likedPlaylist != null || otherPlaylists.isNotEmpty;
    final hasArtists = likedArtists.isNotEmpty;

    if (!hasPlaylists && !hasArtists) {
      return SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 100),
            _SectionHeader(title: 'Artistes', count: 0),
            const SizedBox(height: 8),
            const Center(
              child: Text('Aucun artiste aime pour l\'instant.'),
            ),
          ],
        ),
      );
    }

    if (hasPlaylists && hasArtists) {
      return SliverList(
        delegate: SliverChildListDelegate([
          _buildPlaylistsGrid(likedPlaylist, otherPlaylists),
          const SizedBox(height: 32),
          _buildArtistsSection(likedArtists),
        ]),
      );
    }

    if (hasPlaylists) {
      return _buildPlaylistsGrid(likedPlaylist, otherPlaylists);
    }

    return SliverToBoxAdapter(child: _buildArtistsSection(likedArtists));
  }

  Widget _buildPlaylistsGrid(Playlist? likedPlaylist, List<Playlist> otherPlaylists) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            if (index == 0 && likedPlaylist != null) {
              return _LikedCard(playlist: likedPlaylist, key: const Key('liked-card'));
            }
            final playlistIndex = likedPlaylist != null ? index - 1 : index;
            if (playlistIndex < otherPlaylists.length) {
              return _PlaylistCard(
                playlist: otherPlaylists[playlistIndex],
                key: Key('playlist-card-${otherPlaylists[playlistIndex].id}'),
              );
            }
            return const SizedBox.shrink();
          },
          childCount: (likedPlaylist != null ? 1 : 0) + otherPlaylists.length,
        ),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 260,
          mainAxisExtent: 300,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
        ),
      ),
    );
  }

  Widget _buildArtistsSection(List<LikedArtist> likedArtists) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 32),
          _SectionHeader(title: 'Artistes', count: likedArtists.length),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (int i = 0; i < likedArtists.length; i++)
                _ArtistCard(
                  artist: likedArtists[i],
                  key: Key('artist-card-${likedArtists[i].id}'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Carte "Titres aimes" -- coeur sur degrade.
class _LikedCard extends StatelessWidget {
  const _LikedCard({super.key, required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return _HoverCard(
      onTap: () => _openPlaylist(context, playlist),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(tokens.radiusLg),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [tokens.bgCanvas, tokens.bgPanel],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(
                    MingCuteIcons.heartFill,
                    fontSize: 48,
                    color: tokens.accentPrimary,
                  ),
                  SizedBox(height: tokens.spaceSm),
                  Text(
                    playlist.name,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontFamily: tokens.fontHeading,
                      fontSize: tokens.textSizeLg,
                      fontWeight: tokens.weightSemiBold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  SizedBox(height: tokens.spaceXs),
                  Text(
                    _countLabel(playlist.songs.length),
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontFamily: tokens.fontDefault,
                      fontSize: tokens.textSizeSm,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: tokens.spaceSm,
              right: tokens.spaceSm,
              child: AppIcon(
                MingCuteIcons.heartFill,
                fontSize: 20,
                color: tokens.accentPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _countLabel(int count) {
    return count == 1 ? '1 morceau' : '$count morceaux';
  }
}

/// Carte playlist -- collage 2x2 de pochettes.
class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({super.key, required this.playlist});

  final Playlist playlist;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return _HoverCard(
      onTap: () => _openPlaylist(context, playlist),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(tokens.radiusLg),
              child: GridView.count(
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                children: _buildCollage(context),
              ),
            ),
          ),
          SizedBox(height: tokens.spaceSm),
          Text(
            playlist.name,
            style: TextStyle(
              color: tokens.textPrimary,
              fontFamily: tokens.fontHeading,
              fontSize: tokens.textSizeMd,
              fontWeight: tokens.weightSemiBold,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          SizedBox(height: tokens.spaceXs),
          Text(
            _countLabel(playlist.songs.length),
            style: TextStyle(
              color: tokens.textSecondary,
              fontFamily: tokens.fontDefault,
              fontSize: tokens.textSizeSm,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildCollage(BuildContext context) {
    final songs = playlist.songs.take(4).toList();

    if (songs.isEmpty) {
      return List.generate(4, (_) => _MonogramPlaceholder());
    }

    return List.generate(4, (i) {
      if (i < songs.length && songs[i].coverUrl != null) {
        return SongCover(
          url: songs[i].coverUrl!,
          size: double.infinity,
        );
      }
      return _MonogramPlaceholder(playlist.name);
    });
  }

  String _countLabel(int count) {
    return count == 1 ? '1 morceau' : '$count morceaux';
  }
}

/// Placeholder monogramme quand pas de pochette.
class _MonogramPlaceholder extends StatelessWidget {
  const _MonogramPlaceholder([this.text]);

  final String? text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final letter = (text?.isNotEmpty == true)
        ? text!.trim().substring(0, 1).toUpperCase()
        : 'L';

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tokens.bgCanvas, tokens.bgPanel],
        ),
      ),
      child: Center(
        child: Text(
          letter,
          style: TextStyle(
            color: tokens.textSecondary,
            fontFamily: tokens.fontHeading,
            fontSize: tokens.textSize3xl,
            fontWeight: FontWeight.w300,
          ),
        ),
      ),
    );
  }
}

/// Carte artiste -- photo ronde + nom.
class _ArtistCard extends StatelessWidget {
  const _ArtistCard({super.key, required this.artist});

  final LikedArtist artist;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return _HoverCard(
      onTap: () => _openArtist(context, artist),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Hero(
            tag: 'artist-cover-${artist.id}',
            child: ClipOval(
              child: artist.imageUrl != null
                  ? Image.network(
                      artist.imageUrl!,
                      width: 100,
                      height: 100,
                      fit: BoxFit.cover,
                      cacheWidth: 100,
                      cacheHeight: 100,
                      errorBuilder: (_, __, ___) => _ArtistFallback(),
                    )
                  : _ArtistFallback(),
            ),
          ),
          SizedBox(height: tokens.spaceSm),
          Text(
            artist.name,
            style: TextStyle(
              color: tokens.textPrimary,
              fontFamily: tokens.fontDefault,
              fontSize: tokens.textSizeBase,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          SizedBox(height: tokens.spaceXs),
          Text(
            'Artiste',
            style: TextStyle(
              color: tokens.textSecondary,
              fontFamily: tokens.fontDefault,
              fontSize: tokens.textSizeSm,
            ),
          ),
        ],
      ),
    );
  }
}

class _ArtistFallback extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    return Container(
      width: 100,
      height: 100,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [tokens.bgCanvas, tokens.bgPanel],
        ),
      ),
      child: Center(
        child: AppIcon(MingCuteIcons.musicFill, color: tokens.textSecondary, fontSize: 32),
      ),
    );
  }
}

/// Wrapper hover + scale animation.
class _HoverCard extends StatefulWidget {
  const _HoverCard({
    super.key,
    required this.child,
    this.onTap,
  });

  final Widget child;
  final VoidCallback? onTap;

  @override
  State<_HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<_HoverCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => reduce ? null : setState(() => _hovered = true),
      onExit: (_) => reduce ? null : setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          child: AnimatedScale(
            scale: _hovered ? 1.03 : 1.0,
            duration: reduce ? Duration.zero : tokens.durationDefault,
            curve: Curves.easeOutCubic,
            child: AnimatedContainer(
              duration: reduce ? Duration.zero : tokens.durationDefault,
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: tokens.bgGlass,
                borderRadius: BorderRadius.circular(tokens.radiusLg),
                boxShadow: _hovered
                    ? [
                        BoxShadow(
                          color: tokens.bgOverlay.withValues(alpha: 0.3),
                          blurRadius: 16,
                          offset: const Offset(0, 8),
                        ),
                      ]
                    : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// En-tete de section.
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    super.key,
    required this.title,
    required this.count,
  });

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            color: tokens.textPrimary,
            fontFamily: tokens.fontHeading,
            fontSize: tokens.textSizeLg,
            fontWeight: tokens.weightSemiBold,
          ),
        ),
        if (count > 0) ...[
          SizedBox(width: tokens.spaceSm),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spaceSm,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: tokens.accentPrimary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(tokens.radiusFull),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                color: tokens.accentPrimary,
                fontFamily: tokens.fontDefault,
                fontSize: tokens.textSizeSm,
                fontWeight: tokens.weightSemiBold,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Banniere d'echec.
class _FailureBanner extends StatelessWidget {
  const _FailureBanner({super.key, required this.failure});

  final Failure failure;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    return Container(
      padding: EdgeInsets.all(tokens.spaceMd),
      decoration: BoxDecoration(
        color: tokens.bgOverlay,
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        border: Border.all(color: tokens.borderPrimary),
      ),
      child: Row(
        children: [
          AppIcon(MingCuteIcons.alertFill, color: tokens.accentWarning),
          SizedBox(width: tokens.spaceSm),
          Expanded(
            child: Text(
              failure.toString(),
              style: TextStyle(
                color: tokens.textPrimary,
                fontFamily: tokens.fontDefault,
                fontSize: tokens.textSizeBase,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ouvre le detail de playlist (avec ou sans routeur).
void _openPlaylist(BuildContext context, Playlist playlist) {
  final router = GoRouter.maybeOf(context);
  if (router != null) {
    router.pushNamed('playlist', pathParameters: {'id': playlist.id});
  } else {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistDetailScreen(playlistId: playlist.id),
      ),
    );
  }
}

/// Ouvre la fiche artiste (avec ou sans routeur).
void _openArtist(BuildContext context, LikedArtist artist) {
  final router = GoRouter.maybeOf(context);
  if (router != null) {
    router.pushNamed('artist', pathParameters: {'id': artist.id});
  } else {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const Placeholder(),
      ),
    );
  }
}