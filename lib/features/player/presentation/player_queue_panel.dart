/// File d'attente : les morceaux à venir dans leur ordre réel de lecture, y
/// compris en aléatoire. Partagée par le panneau « À l'écoute » et le lecteur
/// complet.
library;

import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Hauteur fixe d'une ligne de file.
const double kQueueRowHeight = 56;

/// Liste paresseuse des morceaux à venir : appui pour lire, glisser pour
/// déplacer (appui long au doigt), croix pour retirer.
class PlayerQueueSliver extends ConsumerWidget {
  const PlayerQueueSliver({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (queue, _, _, suggested) = ref.watch(
      playerControllerProvider.select(
        (s) => (s.queue, s.currentIndex, s.playOrder, s.suggestedIds),
      ),
    );
    final upcoming = ref.read(playerControllerProvider).upcoming;
    final notifier = ref.read(playerControllerProvider.notifier);
    if (upcoming.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: Text('Rien à suivre pour le moment.', style: AppText.meta),
        ),
      );
    }
    // Un même morceau peut être deux fois dans la file : la clé porte son
    // rang d'apparition, stable pendant un déplacement.
    final seen = <String, int>{};
    final keys = [
      for (final i in upcoming)
        ValueKey(
          'queue-row-${queue[i].id}-'
          '${seen.update(queue[i].id, (n) => n + 1, ifAbsent: () => 0)}',
        ),
    ];
    return SliverReorderableList(
      itemCount: upcoming.length,
      itemExtent: kQueueRowHeight,
      onReorderItem: (from, to) => unawaited(notifier.moveUpcoming(from, to)),
      proxyDecorator: (child, _, _) => Material(
        color: AppPalette.surfaceHigh,
        borderRadius: AppRadius.brSm,
        elevation: 8,
        child: child,
      ),
      itemBuilder: (context, row) {
        final index = upcoming[row];
        final song = queue[index];
        final child = PlayerQueueRow(
          song: song,
          suggested: suggested.contains(song.id),
          onPlay: () => unawaited(notifier.playAt(index)),
          onRemove: () => unawaited(notifier.removeFromQueue(index)),
        );
        return _touch(context)
            ? ReorderableDelayedDragStartListener(
                key: keys[row],
                index: row,
                child: child,
              )
            : ReorderableDragStartListener(
                key: keys[row],
                index: row,
                child: child,
              );
      },
    );
  }
}

bool _touch(BuildContext context) => switch (Theme.of(context).platform) {
  TargetPlatform.android || TargetPlatform.iOS => true,
  _ => false,
};

/// Ligne de la file. À la souris, la croix n'apparaît qu'au survol.
class PlayerQueueRow extends StatelessWidget {
  const PlayerQueueRow({
    required this.song,
    required this.suggested,
    required this.onPlay,
    required this.onRemove,
    super.key,
  });

  final Song song;

  /// Morceau ajouté par l'aléatoire intelligent.
  final bool suggested;
  final VoidCallback onPlay;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onPlay,
      builder: (context, highlighted) => AnimatedContainer(
        duration: AppMotion.of(context, AppMotion.fast),
        height: kQueueRowHeight,
        color: Color(highlighted ? 0x1AF5F2EC : 0x00F5F2EC),
        padding: const EdgeInsets.only(left: AppSpacing.lg),
        child: Row(
          children: [
            SongCover(url: song.coverUrl, size: 40),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Semantics(
                button: true,
                label: suggested
                    ? 'Lire ${song.title}, suggestion'
                    : 'Lire ${song.title}',
                excludeSemantics: true,
                onTap: onPlay,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.cardTitle,
                    ),
                    Row(
                      children: [
                        if (suggested) ...[
                          AppIcon(
                            ControlIcons.sparkle,
                            key: const Key('queue-row-suggested'),
                            fontSize: 12,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Expanded(
                          child: Text(
                            song.artists.isEmpty
                                ? 'Artiste inconnu'
                                : song.artists.join(', '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.meta,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            AnimatedOpacity(
              duration: AppMotion.of(context, AppMotion.fast),
              opacity: highlighted || _touch(context) ? 1 : 0,
              child: IconButton(
                key: const Key('queue-row-remove'),
                tooltip: 'Retirer ${song.title} de la file',
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                onPressed: onRemove,
                icon: const AppIcon(
                  MingCuteIcons.closeLine,
                  fontSize: 16,
                  color: AppPalette.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
