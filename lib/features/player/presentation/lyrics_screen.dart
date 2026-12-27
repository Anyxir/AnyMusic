/// Écran plein écran des paroles (bouton « Paroles » du lecteur).
///
/// Fond : les couleurs de la pochette en mouvement ([LyricsBackdrop]). Large (≥ 900 px) : les
/// paroles à gauche ; à droite la petite vidéo en boucle du morceau, fondue
/// dans le fond (la pochette s'il n'en a pas), le titre et les commandes.
/// Étroit : vidéo en fond, en-tête compact, paroles, commandes en bas.
library;

import 'package:anymusic/shared/icons/play_glyph.dart';
import 'package:anymusic/app/window/window_drag_area.dart';
import 'package:anymusic/app/window/window_fullscreen.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/canvas/canvas_controller.dart';
import 'package:anymusic/features/player/canvas/canvas_video.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_backdrop.dart';
import 'package:anymusic/features/player/presentation/lyrics_view.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ouvre l'écran des paroles par-dessus le lecteur (fondu).
Future<void> showLyricsScreen(BuildContext context) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      settings: const RouteSettings(name: 'lyrics'),
      transitionDuration: AppMotion.of(context, AppMotion.slow),
      reverseTransitionDuration: AppMotion.of(context, AppMotion.normal),
      pageBuilder: (_, _, _) => const LyricsScreen(),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: AppMotion.enter),
        child: child,
      ),
    ),
  );
}

class LyricsScreen extends ConsumerWidget {
  const LyricsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(playerControllerProvider.select((s) => s.song));
    final wanted = ref.watch(lucidAppearanceProvider.select((a) => a.canvas));
    final canvas = AppMotion.reduced(context)
        ? null
        : ref.watch(currentCanvasProvider);
    return Scaffold(
      key: const Key('lyrics-screen'),
      backgroundColor: AppPalette.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          LyricsBackdrop(url: song?.coverUrl),
          if (canvas != null) _CanvasBackdrop(url: canvas),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 900;
                final body = song == null
                    ? const SizedBox.shrink()
                    : _LyricsBody(
                        fontSize: wide
                            ? _clampD(c.maxWidth * 0.034, 40, 60)
                            : 28,
                        // À gauche jusqu'au bord de la fenêtre, à droite
                        // jusque derrière la pochette.
                        bleed: wide
                            ? const EdgeInsets.only(
                                left: AppSpacing.xxxl,
                                right: 240,
                              )
                            : EdgeInsets.zero,
                      );
                return Stack(
                  children: [
                    Positioned.fill(
                      child: wide
                          ? Row(
                              children: [
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      left: AppSpacing.xxxl,
                                    ),
                                    child: body,
                                  ),
                                ),
                                SizedBox(
                                  width: _clampD(c.maxWidth * 0.36, 300, 440),
                                  child: song == null
                                      ? null
                                      : _NowPlaying(
                                          song: song,
                                          showCover: canvas == null,
                                        ),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                const SizedBox(height: 56),
                                if (song != null) _CompactHeader(song: song),
                                Expanded(child: body),
                                if (song != null)
                                  const Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      AppSpacing.lg,
                                      0,
                                      AppSpacing.lg,
                                      AppSpacing.md,
                                    ),
                                    child: _Controls(compact: true),
                                  ),
                              ],
                            ),
                    ),
                    // Bande de titre : poignée de la fenêtre sans cadre.
                    const Positioned(
                      top: 0,
                      left: 64,
                      right: 220,
                      height: 52,
                      child: WindowDragArea(child: SizedBox.expand()),
                    ),
                    Positioned(
                      top: AppSpacing.sm,
                      left: AppSpacing.sm,
                      child: Row(
                        children: [
                          IconButton(
                            key: const Key('lyrics-close'),
                            tooltip: 'Fermer les paroles',
                            onPressed: () => Navigator.of(context).maybePop(),
                            icon: const AppIcon(
                              MingCuteIcons.downLine,
                              color: AppPalette.textPrimary,
                            ),
                          ),
                          if (canvas != null || !wanted)
                            IconButton(
                              key: const Key('lyrics-canvas-toggle'),
                              tooltip: wanted
                                  ? 'Masquer la vidéo'
                                  : 'Afficher la vidéo',
                              isSelected: wanted,
                              onPressed: () => ref
                                  .read(lucidAppearanceProvider.notifier)
                                  .change((a) => a.copyWith(canvas: !a.canvas)),
                              icon: AppIcon(
                                MingCuteIcons.videoLine,
                                fontSize: 20,
                                color: wanted
                                    ? AppPalette.gold
                                    : AppPalette.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Positioned(
                      right: AppSpacing.md,
                      bottom: AppSpacing.md,
                      child: WindowFullscreenButton(),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

double _clampD(double v, double lo, double hi) => v.clamp(lo, hi).toDouble();

class _LyricsBody extends ConsumerWidget {
  const _LyricsBody({required this.fontSize, required this.bleed});

  final double fontSize;
  final EdgeInsets bleed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(currentSongLyricsProvider);
    Widget message(String text) => Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: AppText.h3.copyWith(color: AppPalette.textSecondary),
        ),
      ),
    );
    return switch (lyrics) {
      AsyncData(value: final l?) => LyricsView(
        lyrics: l,
        fontSize: fontSize,
        bleed: bleed,
      ),
      AsyncData() ||
      AsyncError() => message('Paroles indisponibles pour ce morceau'),
      _ => message('Chargement des paroles…'),
    };
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({required this.song, required this.showCover});

  final Song song;

  /// Faux quand la vidéo du morceau occupe ce côté : titre et commandes se
  /// posent alors en bas, par-dessus elle.
  final bool showCover;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xxl,
        AppSpacing.xxl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisAlignment: showCover
            ? MainAxisAlignment.center
            : MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showCover) ...[
            LayoutBuilder(
              builder: (context, c) => DecoratedBox(
                decoration: const BoxDecoration(
                  borderRadius: AppRadius.brLg,
                  boxShadow: AppElevation.strong,
                ),
                child: ClipRRect(
                  borderRadius: AppRadius.brLg,
                  child: SongCover(
                    url: song.coverUrl,
                    title: song.title,
                    size: c.maxWidth,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xl),
          ],
          Text(
            song.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.h2,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            song.artists.join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(color: AppPalette.textSecondary),
          ),
          const SizedBox(height: AppSpacing.xl),
          const _Controls(compact: false),
        ],
      ),
    );
  }
}

class _CompactHeader extends StatelessWidget {
  const _CompactHeader({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: AppRadius.brSm,
            child: SongCover(url: song.coverUrl, title: song.title, size: 52),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
                Text(
                  song.artists.join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.secondary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Barre de progression et commandes précédent / lecture / suivant.
class _Controls extends ConsumerWidget {
  const _Controls({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final notifier = ref.read(playerControllerProvider.notifier);
    final total = state.duration ?? Duration.zero;
    final pos = state.position > total ? total : state.position;
    final playing = state.status == PlayerStatus.playing;
    String fmt(Duration d) =>
        '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    final timeStyle = AppText.caption.copyWith(
      color: AppPalette.textSecondary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: SliderComponentShape.noOverlay,
            activeTrackColor: AppPalette.textPrimary,
            inactiveTrackColor: const Color(0x33F5F2EC),
            thumbColor: AppPalette.textPrimary,
          ),
          child: Slider(
            key: const Key('lyrics-seek'),
            value: total.inMilliseconds == 0
                ? 0
                : pos.inMilliseconds / total.inMilliseconds,
            onChanged: total.inMilliseconds == 0
                ? null
                : (v) => notifier.seekTo(total * v),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Text(fmt(pos), style: timeStyle),
            const Spacer(),
            Text(fmt(total), style: timeStyle),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              tooltip: 'Piste précédente',
              onPressed: notifier.previous,
              icon: const AppIcon(
                MingCuteIcons.skipPreviousFill,
                color: AppPalette.textPrimary,
                fontSize: 28,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            GlassPanel(
              borderRadius: AppRadius.brPill,
              child: IconButton(
                key: const Key('lyrics-play-pause'),
                tooltip: playing ? 'Mettre en pause' : 'Lecture',
                iconSize: 32,
                style: IconButton.styleFrom(minimumSize: const Size(64, 64)),
                onPressed: notifier.togglePlayPause,
                icon: PlayGlyph(
                  playing: playing,
                  color: AppPalette.goldBright,
                  size: 32,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            IconButton(
              tooltip: 'Piste suivante',
              onPressed: notifier.next,
              icon: const AppIcon(
                MingCuteIcons.skipForwardFill,
                color: AppPalette.textPrimary,
                fontSize: 28,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Vidéo en boucle du morceau. Large : pleine hauteur à droite, fondue vers
/// les paroles. Étroit : tout le fond, assombrie sous les paroles.
class _CanvasBackdrop extends ConsumerWidget {
  const _CanvasBackdrop({required this.url});

  final String url;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final video = ref.watch(canvasSurfaceProvider)(url);
    return LayoutBuilder(
      key: const Key('lyrics-canvas'),
      builder: (context, c) {
        if (c.maxWidth < 900) {
          return Stack(
            fit: StackFit.expand,
            children: [
              video,
              const ColoredBox(color: Color(0xA60A0A0B)),
            ],
          );
        }
        return Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: _clampD(c.maxHeight * 0.9, 0, c.maxWidth * 0.5),
            height: c.maxHeight,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: const LinearGradient(
                colors: [Color(0x00000000), Colors.black],
                stops: [0.1, 0.5],
              ).createShader,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  video,
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x000A0A0B), Color(0xE60A0A0B)],
                        stops: [0.45, 0.85],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
