/// Panneau « À l'écoute » de la coquille Lucid : petite vidéo en boucle du
/// morceau s'il en a une, grande pochette sinon, titre,
/// paroles qui défilent et file d'attente.
library;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/canvas/canvas_controller.dart';
import 'package:anymusic/features/player/canvas/canvas_video.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/downloads/presentation/song_download_action.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_screen.dart';
import 'package:anymusic/features/player/presentation/lyrics_view.dart';
import 'package:anymusic/features/player/presentation/player_queue_panel.dart';
import 'package:anymusic/features/player/presentation/song_like_button.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const double _lyricsHeight = 300;

class NowPlayingPanel extends ConsumerWidget {
  const NowPlayingPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (song, playing) = ref.watch(
      playerControllerProvider.select(
        (s) => (s.song, s.status == PlayerStatus.playing),
      ),
    );
    if (song == null) return const SizedBox.shrink();
    final canvas = AppMotion.reduced(context)
        ? null
        : ref.watch(currentCanvasProvider);
    return CustomScrollView(
      key: const Key('now-playing-panel'),
      slivers: [
        SliverToBoxAdapter(
          child: _Resize(
            child: canvas == null
                ? _CoverHeader(song: song, playing: playing)
                : _CanvasHeader(song: song, playing: playing, canvas: canvas),
          ),
        ),
        const SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverToBoxAdapter(child: _LyricsCard()),
        ),
        const _QueueCard(),
      ],
    );
  }
}

/// Changement de hauteur animé. Flutter refuse une durée nulle ici : avec les
/// animations réduites, la hauteur change simplement d'un coup.
class _Resize extends StatelessWidget {
  const _Resize({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AppMotion.reduced(context)
      ? child
      : AnimatedSize(
          duration: AppMotion.slow,
          curve: AppMotion.emphasized,
          alignment: Alignment.topCenter,
          child: child,
        );
}

/// Pochette encadrée, puis titre.
class _CoverHeader extends StatelessWidget {
  const _CoverHeader({required this.song, required this.playing});

  final Song song;
  final bool playing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.lg),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PanelTitle(playing: playing),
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
              child: LayoutBuilder(
                builder: (context, c) => AmSwap(
                  switchKey: song.id,
                  child: SongCover(
                    url: song.coverUrl,
                    size: c.maxWidth,
                    radius: AppRadius.md,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _SongLine(song: song),
      ],
    ),
  );
}

/// Vidéo en boucle bord à bord, fondue dans le panneau, titre par-dessus.
class _CanvasHeader extends ConsumerWidget {
  const _CanvasHeader({
    required this.song,
    required this.playing,
    required this.canvas,
  });

  final Song song;
  final bool playing;
  final String canvas;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AspectRatio(
    key: const Key('now-playing-canvas'),
    aspectRatio: 3 / 4,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black, Colors.black, Color(0x00000000)],
            stops: [0, 0.62, 1],
          ).createShader,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (song.coverUrl case final url? when url.isNotEmpty)
                Image(
                  image: coverImage(url, cacheWidth: 600),
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ref.watch(canvasSurfaceProvider)(canvas),
              // Voile haut et bas : titres lisibles sur une image claire.
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x990A0A0B),
                      Color(0x000A0A0B),
                      Color(0x000A0A0B),
                      Color(0xD90A0A0B),
                    ],
                    stops: [0, 0.2, 0.5, 0.85],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PanelTitle(playing: playing),
              const Spacer(),
              _SongLine(song: song),
            ],
          ),
        ),
      ],
    ),
  );
}

class _PanelTitle extends StatelessWidget {
  const _PanelTitle({required this.playing});

  final bool playing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text("À l'écoute", style: AppText.section)),
      AmEqualizer(playing: playing),
    ],
  );
}

/// Titre, artistes et cœur.
class _SongLine extends StatelessWidget {
  const _SongLine({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) => Row(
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
              ArtistLine(key: const Key('now-playing-artists'), song: song),
            ],
          ),
        ),
      ),
      SongDownloadAction(song: song),
      SongLikeButton(song: song),
    ],
  );
}

/// File d'attente : même carte que les paroles, lignes construites au
/// défilement (une file peut compter des centaines de titres).
class _QueueCard extends ConsumerWidget {
  const _QueueCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      playerControllerProvider.select((s) => s.upcoming.length),
    );
    return SliverPadding(
      key: const Key('now-playing-queue'),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg,
      ),
      sliver: DecoratedSliver(
        decoration: _cardDecoration,
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text("File d'attente", style: AppText.section),
                      ),
                      if (count > 0)
                        Text(
                          count == 1 ? '1 titre' : '$count titres',
                          style: AppText.meta,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const PlayerQueueSliver(),
            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.sm)),
          ],
        ),
      ),
    );
  }
}

final BoxDecoration _cardDecoration = BoxDecoration(
  borderRadius: AppRadius.brMd,
  border: Border.all(color: AppGlass.rim),
  color: const Color(0x14F5F2EC),
);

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
      decoration: _cardDecoration,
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
    return _Resize(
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
                    calm: true,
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
