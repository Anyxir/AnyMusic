/// Écran plein écran des paroles (bouton « Paroles » du lecteur).
///
/// Fond : la pochette du morceau, très floutée et en lente rotation (fond
/// d'ambiance si aucune pochette), voilée d'encre. Large (≥ 900 px) : la
/// pochette, le titre et les commandes à gauche, les paroles à droite.
/// Étroit : en-tête compact, paroles, commandes en bas.
library;

import 'dart:ui';

import 'package:anymusic/app/window/window_drag_area.dart';
import 'package:anymusic/app/window/window_fullscreen.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_view.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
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
    return Scaffold(
      key: const Key('lyrics-screen'),
      backgroundColor: AppPalette.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          _CoverBackdrop(url: song?.coverUrl),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 900;
                final body = song == null
                    ? const SizedBox.shrink()
                    : _LyricsBody(fontSize: wide ? 40 : 28);
                return Stack(
                  children: [
                    Positioned.fill(
                      child: wide
                          ? Row(
                              children: [
                                SizedBox(
                                  width: _clampD(c.maxWidth * 0.36, 300, 440),
                                  child: song == null
                                      ? null
                                      : _NowPlaying(song: song),
                                ),
                                Expanded(child: body),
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
                      child: IconButton(
                        key: const Key('lyrics-close'),
                        tooltip: 'Fermer les paroles',
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const AppIcon(
                          MingCuteIcons.downLine,
                          color: AppPalette.textPrimary,
                        ),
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
  const _LyricsBody({required this.fontSize});

  final double fontSize;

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
      AsyncData(value: final l?) => Column(
        children: [
          Expanded(
            child: LyricsView(lyrics: l, fontSize: fontSize),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              l.synced
                  ? 'Paroles : LRCLIB · défilement mot à mot estimé'
                  : 'Paroles : LRCLIB · non synchronisées',
              style: AppText.meta,
            ),
          ),
        ],
      ),
      AsyncData() ||
      AsyncError() => message('Paroles indisponibles pour ce morceau'),
      _ => message('Chargement des paroles…'),
    };
  }
}

class _NowPlaying extends StatelessWidget {
  const _NowPlaying({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxl,
        AppSpacing.xxl,
        AppSpacing.lg,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
                icon: AppIcon(
                  playing ? MingCuteIcons.pauseFill : MingCuteIcons.playFill,
                  color: AppPalette.goldBright,
                  fontSize: 32,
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

/// Pochette floutée en lente rotation, voilée d'encre (fond d'ambiance
/// sans pochette). Statique avec les animations réduites.
class _CoverBackdrop extends StatefulWidget {
  const _CoverBackdrop({required this.url});

  final String? url;

  @override
  State<_CoverBackdrop> createState() => _CoverBackdropState();
}

class _CoverBackdropState extends State<_CoverBackdrop> {
  /// Durée d'un tour (s) et part du tour accomplie (0 → 1).
  static const double _turn = 90;
  final ValueNotifier<double> _spin = ValueNotifier(0);

  void _onPulse(double dt) => _spin.value = (_spin.value + dt / _turn) % 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still =
        AppMotion.reduced(context) || !TickerMode.valuesOf(context).enabled;
    still ? AmPulse.instance.remove(_onPulse) : AmPulse.instance.add(_onPulse);
  }

  @override
  void dispose() {
    AmPulse.instance.remove(_onPulse);
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    if (url == null || url.isEmpty) return const AmbientBackdrop();
    Widget layer(double scale, Alignment align, bool reverse) =>
        AnimatedBuilder(
          animation: _spin,
          builder: (context, child) => Transform.rotate(
            angle: (reverse ? -1 : 1) * _spin.value * 6.283185307,
            child: child,
          ),
          child: Transform.scale(
            scale: scale,
            alignment: align,
            child: Image(
              image: coverImage(url, cacheWidth: 256),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: AppPalette.bg),
            ClipRect(
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 80, sigmaY: 80),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    layer(1.9, Alignment.topLeft, false),
                    Opacity(
                      opacity: 0.7,
                      child: layer(1.6, Alignment.bottomRight, true),
                    ),
                  ],
                ),
              ),
            ),
            // Voile d'encre : contraste des paroles garanti.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x8C0A0A0B), Color(0xB30A0A0B)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
