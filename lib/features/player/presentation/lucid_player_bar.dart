/// Barre du lecteur de la coquille Lucid, sur toute la largeur : morceau à
/// gauche, transport et progression au centre, paroles, panneau et son à
/// droite. Absente tant qu'aucun morceau n'est choisi.
library;

import 'package:anymusic/app/window/window_fullscreen.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/devices/device_button.dart';
import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/features/mini_player/mini_player_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_screen.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/player/presentation/music_accent.dart';
import 'package:anymusic/features/player/presentation/playback_options.dart';
import 'package:anymusic/features/player/presentation/volume_control.dart';
import 'package:anymusic/features/player/presentation/song_like_button.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class LucidPlayerBar extends ConsumerWidget {
  const LucidPlayerBar({super.key});

  static const double height = 88;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final song = state.song;
    final look = LucidAppearanceScope.of(context);
    return AnimatedSwitcher(
      duration: AppMotion.of(context, AppMotion.slow),
      switchInCurve: AppMotion.emphasized,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: AlignmentDirectional.bottomStart,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: song == null
          ? const SizedBox.shrink(key: ValueKey('lucid-bar-empty'))
          : Padding(
              key: const ValueKey('lucid-bar'),
              padding: EdgeInsets.only(top: look.panelGap),
              child: LucidPanel(
                opacityScale: 1.3,
                child: SizedBox(
                  height: height,
                  child: MusicAccent(
                    child: _Bar(state: state, song: song),
                  ),
                ),
              ),
            ),
    );
  }
}

class _Bar extends ConsumerWidget {
  const _Bar({required this.state, required this.song});

  final PlayerState state;
  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    final notifier = ref.read(playerControllerProvider.notifier);
    final look = LucidAppearanceScope.of(context);
    final enabled = switch (state.status) {
      PlayerStatus.playing ||
      PlayerStatus.paused ||
      PlayerStatus.completed => true,
      _ => false,
    };
    // Place pour le curseur de volume ; sinon la molette sur l'icône suffit.
    final roomy = MediaQuery.sizeOf(context).width >= 1100;
    final sides = roomy ? 4 : 3;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Row(
        children: [
          Expanded(
            flex: sides,
            child: Row(
              children: [
                Flexible(child: _Track(song: song)),
                const SizedBox(width: AppSpacing.sm),
                SongLikeButton(song: song),
              ],
            ),
          ),
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                PlayerTransportControls(
                  state: state,
                  enabled: enabled,
                  onPlayPause: notifier.togglePlayPause,
                  onPrevious: notifier.previous,
                  onNext: notifier.next,
                  onRepeatToggle: notifier.cycleRepeatMode,
                  onShuffleToggle: notifier.cycleShuffle,
                  tokens: tokens,
                ),
                PlayerProgressSlider(
                  position: state.position,
                  duration: state.duration,
                  enabled: enabled,
                  onSeek: notifier.seekTo,
                  tokens: tokens,
                  zoneHeight: 24,
                  gutter: 0,
                ),
              ],
            ),
          ),
          Expanded(
            flex: sides,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const Key('lucid-bar-lyrics'),
                    tooltip: 'Paroles',
                    onPressed: () => showLyricsScreen(context),
                    icon: const AppIcon(
                      MingCuteIcons.mic2Line,
                      fontSize: 20,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                  const PlaybackOptionsButton(),
                  const DeviceButton(),
                  IconButton(
                    key: const Key('lucid-bar-panel'),
                    tooltip: look.nowPlayingPanel
                        ? "Masquer le panneau À l'écoute"
                        : "Afficher le panneau À l'écoute",
                    isSelected: look.nowPlayingPanel,
                    onPressed: () => ref
                        .read(lucidAppearanceProvider.notifier)
                        .change(
                          (a) =>
                              a.copyWith(nowPlayingPanel: !a.nowPlayingPanel),
                        ),
                    icon: AppIcon(
                      MingCuteIcons.layoutRightLine,
                      fontSize: 20,
                      color: look.nowPlayingPanel
                          ? Theme.of(context).colorScheme.primary
                          : AppPalette.textSecondary,
                    ),
                  ),
                  VolumeControl(enabled: enabled, slider: roomy),
                  if (ref.watch(amDesktopModeProvider))
                    IconButton(
                      key: const Key('lucid-bar-mini'),
                      tooltip: 'Mini-lecteur (Ctrl + M)',
                      onPressed: () =>
                          ref.read(miniPlayerProvider.notifier).open(),
                      icon: const AppIcon(
                        MingCuteIcons.miniplayerLine,
                        fontSize: 20,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                  const WindowFullscreenButton(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Track extends StatelessWidget {
  const _Track({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('mini-player-open'),
      button: true,
      label: 'Ouvrir le lecteur complet',
      child: Pressable(
        onTap: () => context.pushNamed('player'),
        builder: (context, highlighted) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedScale(
              scale: highlighted ? 1.05 : 1,
              duration: AppMotion.of(context, AppMotion.normal),
              curve: Curves.easeOutBack,
              child: AmSwap(
                switchKey: song.id,
                child: SongCover(url: song.coverUrl, size: 60),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Flexible(
              child: AmSwap(
                switchKey: song.id,
                alignment: AlignmentDirectional.centerStart,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      key: const Key('mini-player-title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong,
                    ),
                    ArtistLine(song: song),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
