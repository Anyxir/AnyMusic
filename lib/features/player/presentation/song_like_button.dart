import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Cœur compact d'un morceau : bascule son appartenance aux titres aimés.
class SongLikeButton extends ConsumerWidget {
  const SongLikeButton({required this.song, super.key});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Suit les playlists : le cœur reflète aussi un « j'aime » fait ailleurs.
    ref.watch(playlistsControllerProvider.select((s) => s.playlists));
    final notifier = ref.read(playlistsControllerProvider.notifier);
    final liked = notifier.isLiked(song);
    return IconButton(
      tooltip: liked ? 'Retirer des favoris' : 'Ajouter aux favoris',
      onPressed: () => unawaited(notifier.toggleLike(song)),
      icon: AmIconSwap(
        switchKey: liked,
        child: AppIcon(
          liked ? MingCuteIcons.heartFill : MingCuteIcons.heartLine,
          fontSize: 20,
          color: liked
              ? Theme.of(context).colorScheme.primary
              : AppPalette.textSecondary,
        ),
      ),
    );
  }
}
