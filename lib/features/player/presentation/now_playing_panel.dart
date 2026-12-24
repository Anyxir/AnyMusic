/// Panneau « À l'écoute » de la coquille Lucid : grande pochette, titre,
/// paroles qui défilent et morceaux suivants.
library;

import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_screen.dart';
import 'package:anymusic/features/player/presentation/lyrics_view.dart';
import 'package:anymusic/features/player/presentation/song_like_button.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const double _lyricsHeight = 300;
const int _upNextCount = 5;

class NowPlayingPanel extends ConsumerWidget {
  const NowPlayingPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (song, playing, queue, index, shuffle) = ref.watch(
      playerControllerProvider.select(
        (s) => (
          s.song,
          s.status == PlayerStatus.playing,
          s.queue,
          s.currentIndex ?? 0,
          s.shuffle,
        ),
      ),
    );
    if (song == null) return const SizedBox.shrink();
    // En aléatoire, l'ordre réel n'est pas exposé par le lecteur : ne rien
    // annoncer plutôt qu'une suite fausse.
    final next = [
      if (!shuffle)
        for (var i = index + 1; i < queue.length; i++) i,
    ].take(_upNextCount).toList();
    return LayoutBuilder(
      builder: (context, c) {
        final side = c.maxWidth - 2 * AppSpacing.lg;
        return ListView(
          key: const Key('now-playing-panel'),
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: [
            Row(
              children: [
                Expanded(child: Text("À l'écoute", style: AppText.section)),
                AmEqualizer(playing: playing),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            AnimatedScale(
              scale: playing ? 1 : 0.95,
              duration: AppMotion.of(context, AppMotion.slow),
              curve: Curves.easeOutBack,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  borderRadius: AppRadius.brMd,
                  boxShadow: AppElevation.strong,
                ),
                child: ClipRRect(
                  borderRadius: AppRadius.brMd,
                  child: AmSwap(
                    switchKey: song.id,
                    child: SongCover(url: song.coverUrl, size: side),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: AmSwap(
                    switchKey: song.id,
                    alignment: AlignmentDirectional.centerStart,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _TitleLink(title: song.title),
                        const SizedBox(height: AppSpacing.xxs),
                        ArtistLine(
                          key: const Key('now-playing-artists'),
                          song: song,
                        ),
                      ],
                    ),
                  ),
                ),
                SongLikeButton(song: song),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            const _LyricsCard(),
            if (next.isNotEmpty)
              _Card(
                title: 'À suivre',
                child: Column(
                  children: [
                    for (final i in next) _NextRow(song: queue[i], index: i),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Titre du morceau : ouvre le lecteur complet.
class _TitleLink extends StatefulWidget {
  const _TitleLink({required this.title});

  final String title;

  @override
  State<_TitleLink> createState() => _TitleLinkState();
}

class _TitleLinkState extends State<_TitleLink> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    void open() => context.pushNamed('player');
    return Semantics(
      button: true,
      label: '${widget.title}, ouvrir le lecteur complet',
      excludeSemantics: true,
      onTap: open,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          key: const Key('now-playing-title'),
          onTap: open,
          child: Text(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _hover
                ? AppText.h2.copyWith(decoration: TextDecoration.underline)
                : AppText.h2,
          ),
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.action});

  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: AppRadius.brMd,
        border: Border.all(color: AppGlass.rim),
        color: const Color(0x14F5F2EC),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.lg,
                right: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(child: Text(title, style: AppText.section)),
                  ?action,
                ],
              ),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

/// Paroles en direct. Morceau sans paroles : la carte se replie.
class _LyricsCard extends ConsumerWidget {
  const _LyricsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(currentSongLyricsProvider).value;
    return AnimatedSize(
      duration: AppMotion.of(context, AppMotion.slow),
      curve: AppMotion.emphasized,
      alignment: Alignment.topCenter,
      child: lyrics == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.lg),
              child: _Card(
                title: 'Paroles',
                action: IconButton(
                  tooltip: 'Paroles en plein écran',
                  onPressed: () => showLyricsScreen(context),
                  icon: const AppIcon(
                    MingCuteIcons.fullscreenLine,
                    fontSize: 18,
                    color: AppPalette.textSecondary,
                  ),
                ),
                child: SizedBox(
                  height: _lyricsHeight,
                  child: LyricsView(
                    key: ObjectKey(lyrics),
                    lyrics: lyrics,
                    fontSize: 24,
                  ),
                ),
              ),
            ),
    );
  }
}

class _NextRow extends ConsumerWidget {
  const _NextRow({required this.song, required this.index});

  final Song song;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void play() =>
        unawaited(ref.read(playerControllerProvider.notifier).playAt(index));
    return Semantics(
      button: true,
      label: 'Lire ${song.title}',
      excludeSemantics: true,
      onTap: play,
      child: Pressable(
        onTap: play,
        builder: (context, highlighted) => AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.fast),
          color: Color(highlighted ? 0x1AF5F2EC : 0x00F5F2EC),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.xs + 2,
          ),
          child: Row(
            children: [
              SongCover(url: song.coverUrl, size: 40),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.cardTitle,
                    ),
                    Text(
                      song.artists.join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.meta,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
