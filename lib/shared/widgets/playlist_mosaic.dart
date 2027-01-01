import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';

/// Première pochette disponible d'une playlist, `null` si aucune.
String? playlistCoverUrl(Playlist playlist) => [
  playlist.coverUrl,
  for (final s in playlist.songs) s.coverUrl,
].where((u) => u != null && u.isNotEmpty).firstOrNull;

/// Vignette carrée d'une playlist : cœur sur dégradé doré pour les titres
/// aimés, sinon mosaïque 2 × 2 de pochettes distinctes, une seule pochette
/// s'il n'y en a pas quatre, ou l'initiale.
class PlaylistMosaic extends StatelessWidget {
  const PlaylistMosaic({
    required this.playlist,
    required this.size,
    super.key,
    this.borderRadius = AppRadius.brSm,
  });

  final Playlist playlist;
  final double size;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final covers = {
      for (final s in playlist.songs)
        if (s.coverUrl case final u? when u.isNotEmpty) u,
    }.take(4).toList();

    final Widget content;
    if (playlist.isLikedSongs) {
      content = DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppPalette.goldBright,
              AppPalette.goldDeep,
              Color(0xFF3A2A0C),
            ],
          ),
        ),
        child: Center(
          child: AppIcon(
            MingCuteIcons.heartFill,
            fontSize: size * 0.42,
            color: AppPalette.textPrimary,
          ),
        ),
      );
    } else if ((playlist.coverUrl ?? '').isEmpty && covers.length == 4) {
      Widget cell(int i) => SongCover(url: covers[i], size: size / 2, radius: 0);
      content = Column(
        children: [
          Row(children: [cell(0), cell(1)]),
          Row(children: [cell(2), cell(3)]),
        ],
      );
    } else if (playlistCoverUrl(playlist) case final url?) {
      content = SongCover(url: url, size: size, radius: 0);
    } else {
      final name = playlist.name.trim();
      content = DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppPalette.surfaceHighest, AppPalette.surface],
          ),
        ),
        child: Center(
          child: Text(
            name.isEmpty ? '♪' : name.characters.first.toUpperCase(),
            style: AppText.h1.copyWith(
              fontSize: size * 0.4,
              color: AppPalette.gold,
            ),
          ),
        ),
      );
    }
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: borderRadius,
        child: SizedBox.square(dimension: size, child: content),
      ),
    );
  }
}
