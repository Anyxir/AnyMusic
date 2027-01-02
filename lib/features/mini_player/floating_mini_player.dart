/// Mini-lecteur flottant : ce que montre la fenêtre quand elle est devenue
/// une pastille. Glisser la déplace, double-cliquer rouvre l'app, la molette
/// avance ou recule, le clic droit la range.
library;

import 'dart:async';
import 'dart:ui';

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/mini_player/mini_lyric_line.dart';
import 'package:anymusic/features/mini_player/mini_player_controller.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/music_accent.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Montre [child], ou la pastille par-dessus. [child] reste monté, à sa
/// taille d'avant et en sommeil : l'app se retrouve telle qu'on l'a laissée.
class MiniPlayerHost extends ConsumerStatefulWidget {
  const MiniPlayerHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<MiniPlayerHost> createState() => _MiniPlayerHostState();
}

class _MiniPlayerHostState extends ConsumerState<MiniPlayerHost> {
  /// Plus étroite, la fenêtre est réduite ou change de forme.
  static const double _smallest = 400;

  MediaQueryData? _full;

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(amDesktopModeProvider)) return widget.child;
    final open = ref.watch(miniPlayerProvider.select((s) => s.open));
    final media = MediaQuery.of(context);
    final frozen = open || media.size.width < _smallest;
    if (!frozen) _full = media;
    final size = frozen ? _full?.size : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: open,
          child: TickerMode(
            enabled: !open,
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: size?.width,
              maxWidth: size?.width,
              minHeight: size?.height,
              maxHeight: size?.height,
              child: MediaQuery(
                data: (frozen ? _full : null) ?? media,
                child: widget.child,
              ),
            ),
          ),
        ),
        if (open) const MusicAccent(child: FloatingMiniPlayer()),
      ],
    );
  }
}

class FloatingMiniPlayer extends ConsumerStatefulWidget {
  const FloatingMiniPlayer({super.key});

  @override
  ConsumerState<FloatingMiniPlayer> createState() => _FloatingMiniPlayerState();
}

class _FloatingMiniPlayerState extends ConsumerState<FloatingMiniPlayer>
    with SingleTickerProviderStateMixin {
  /// Ouverture des paroles : la fenêtre grandit avec elles.
  late final AnimationController _tray =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 300),
      )..addListener(
        () => unawaited(
          _mini.setExtraHeight(
            (AppMotion.emphasized.transform(_tray.value) * miniLyricsHeight)
                .roundToDouble(),
          ),
        ),
      );
  late final MiniPlayer _mini = ref.read(miniPlayerProvider.notifier);
  SongLyrics? _lyrics;
  bool _hovered = false;

  /// Crans de molette en attente : un seul saut, une fois la molette posée.
  int _notches = 0;
  Timer? _seek;

  @override
  void dispose() {
    _seek?.cancel();
    _tray.dispose();
    super.dispose();
  }

  void _showTray(bool value) {
    if (AppMotion.reduced(context)) {
      _tray.value = value ? 1 : 0;
    } else {
      unawaited(value ? _tray.forward() : _tray.reverse());
    }
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    _notches += event.scrollDelta.dy < 0 ? 1 : -1;
    _seek?.cancel();
    _seek = Timer(const Duration(milliseconds: 220), () {
      final delta = Duration(seconds: 5 * _notches);
      _notches = 0;
      unawaited(ref.read(playerControllerProvider.notifier).skip(delta));
    });
  }

  @override
  Widget build(BuildContext context) {
    final song = ref.watch(playerControllerProvider.select((s) => s.song));
    final wanted = ref.watch(miniPlayerProvider.select((s) => s.lyrics));
    final lyrics = ref.watch(currentSongLyricsProvider);
    final found = switch (lyrics) {
      AsyncData(:final value?) when wanted && value.synced => value,
      _ => null,
    };
    if (found != null) _lyrics = found;
    final show = found != null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showTray(show);
    });
    if (song == null) return const ColoredBox(color: Colors.black);

    return Material(
      color: Colors.black,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: Listener(
          onPointerSignal: _onWheel,
          child: Stack(
            children: [
              // Sous les boutons, pour que leur clic n'attende pas le second.
              Positioned.fill(
                child: Semantics(
                  button: true,
                  label: 'Rouvrir AnyMusic',
                  onTap: () => unawaited(_mini.restore()),
                  child: GestureDetector(
                    key: const Key('mini-player-surface'),
                    behavior: HitTestBehavior.opaque,
                    onDoubleTap: () => unawaited(_mini.restore()),
                    onSecondaryTap: () => unawaited(_mini.dismiss()),
                    onPanStart: (_) => unawaited(_mini.startDrag()),
                    onPanUpdate: (_) => unawaited(_mini.drag()),
                    onPanEnd: (_) => unawaited(_mini.endDrag()),
                  ),
                ),
              ),
              if (_lyrics case final lines?)
                Positioned(
                  left: 14,
                  right: 14,
                  top: miniPlayerSize.height,
                  height: miniLyricsHeight,
                  child: IgnorePointer(
                    child: FadeTransition(
                      opacity: _tray,
                      child: show
                          ? MiniLyricLine(lyrics: lines)
                          : const SizedBox.expand(),
                    ),
                  ),
                ),
              SizedBox.fromSize(
                size: miniPlayerSize,
                child: _Card(song: song, hovered: _hovered),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card({required this.song, required this.hovered});

  final Song song;
  final bool hovered;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playerControllerProvider.notifier);
    final playing = ref.watch(
      playerControllerProvider.select((s) => s.status == PlayerStatus.playing),
    );
    ref.watch(playlistsControllerProvider.select((s) => s.playlists));
    final playlists = ref.read(playlistsControllerProvider.notifier);
    final liked = playlists.isLiked(song);
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(child: _Backdrop(url: song.coverUrl)),
          const IgnorePointer(child: _Progress()),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 7),
            child: Row(
              children: [
                IgnorePointer(
                  child: AmSwap(
                    switchKey: song.id,
                    child: SongCover(url: song.coverUrl, size: 38, radius: 6),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: IgnorePointer(
                    child: AmSwap(
                      switchKey: song.id,
                      alignment: Alignment.centerLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SlidingText(
                            song.title,
                            style: AppText.cardTitle.copyWith(fontSize: 13),
                            slide: hovered,
                          ),
                          _SlidingText(
                            song.artists.join(', '),
                            style: AppText.secondary.copyWith(
                              fontSize: 11,
                              color: const Color(0x99FFFFFF),
                            ),
                            slide: hovered,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _MiniButton(
                  key: const Key('mini-like'),
                  label: liked ? 'Retirer des favoris' : 'Ajouter aux favoris',
                  icon: liked
                      ? MingCuteIcons.heartFill
                      : MingCuteIcons.heartLine,
                  color: liked ? Theme.of(context).colorScheme.primary : null,
                  onTap: () => playlists.toggleLike(song),
                ),
                _MiniButton(
                  key: const Key('mini-previous'),
                  label: 'Titre précédent',
                  icon: ControlIcons.previous,
                  onTap: player.previous,
                ),
                _MiniButton(
                  key: const Key('mini-play-pause'),
                  label: playing ? 'Mettre en pause' : 'Lire',
                  icon: playing ? ControlIcons.pause : ControlIcons.play,
                  size: 20,
                  onTap: player.togglePlayPause,
                ),
                _MiniButton(
                  key: const Key('mini-next'),
                  label: 'Titre suivant',
                  icon: ControlIcons.next,
                  onTap: player.next,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pochette floutée et assombrie.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: AppMotion.of(context, AppMotion.slow),
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        child: url == null || url.isEmpty
            ? const ColoredBox(color: AppPalette.surfaceElevated)
            : ImageFiltered(
                key: ValueKey(url),
                imageFilter: ImageFilter.blur(
                  sigmaX: 22,
                  sigmaY: 22,
                  tileMode: TileMode.mirror,
                ),
                child: Image(
                  image: coverImage(url, cacheWidth: 64),
                  fit: BoxFit.cover,
                  color: const Color(0x73000000),
                  colorBlendMode: BlendMode.srcOver,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) =>
                      const ColoredBox(color: AppPalette.surfaceElevated),
                ),
              ),
      ),
    );
  }
}

/// Avancée du morceau : un voile clair qui traverse la pastille.
class _Progress extends ConsumerWidget {
  const _Progress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (second, total) = ref.watch(
      playerControllerProvider.select(
        (s) => (s.position.inSeconds, s.duration?.inSeconds ?? 0),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: total <= 0 ? 0 : (second / total).clamp(0.0, 1.0)),
      duration: AppMotion.of(context, const Duration(milliseconds: 600)),
      curve: Curves.easeOut,
      builder: (context, value, _) => FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: value,
        child: const ColoredBox(color: Color(0x1AFFFFFF)),
      ),
    );
  }
}

/// Texte sur une ligne ; trop long, il défile tant que [slide] est vrai.
class _SlidingText extends StatefulWidget {
  const _SlidingText(this.text, {required this.style, required this.slide});

  final String text;
  final TextStyle style;
  final bool slide;

  @override
  State<_SlidingText> createState() => _SlidingTextState();
}

class _SlidingTextState extends State<_SlidingText> {
  final ScrollController _scroll = ScrollController();

  @override
  void didUpdateWidget(covariant _SlidingText old) {
    super.didUpdateWidget(old);
    if (old.slide == widget.slide || !_scroll.hasClients) return;
    final end = _scroll.position.maxScrollExtent;
    if (end <= 0) return;
    unawaited(
      _scroll.animateTo(
        widget.slide ? end : 0,
        duration: widget.slide
            ? Duration(milliseconds: 400 + (end * 28).round())
            : AppMotion.normal,
        curve: widget.slide ? Curves.easeInOut : AppMotion.enter,
      ),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (bounds) => const LinearGradient(
      colors: [Colors.white, Colors.white, Colors.transparent],
      stops: [0, 0.9, 1],
    ).createShader(bounds),
    child: SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      child: Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Text(widget.text, maxLines: 1, style: widget.style),
      ),
    ),
  );
}

/// Bouton sans bulle d'aide : la pastille vit au-dessus du routeur, là où
/// aucune bulle ne peut s'afficher.
class _MiniButton extends StatefulWidget {
  const _MiniButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.color,
    this.size = 18,
    super.key,
  });

  final String label;
  final IconData icon;
  final Future<void> Function() onTap;
  final Color? color;
  final double size;

  @override
  State<_MiniButton> createState() => _MiniButtonState();
}

class _MiniButtonState extends State<_MiniButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => unawaited(widget.onTap()),
        child: AmPressScale(
          scale: 0.9,
          child: AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.fast),
            width: 32,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hovered
                  ? const Color(0x24FFFFFF)
                  : const Color(0x00FFFFFF),
              borderRadius: AppRadius.brSm,
            ),
            child: AmIconSwap(
              switchKey: widget.icon,
              child: AppIcon(
                widget.icon,
                fontSize: widget.size,
                color: widget.color ?? Colors.white,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
