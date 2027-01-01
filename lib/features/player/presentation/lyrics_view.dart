/// Paroles synchronisées, à la cadence de l'écran.
///
/// Cette vue tient l'horloge, le défilement et les gestes ; [LyricsStage]
/// anime et dessine. La ligne chantée reste au tiers de la hauteur ; un
/// défilement à la main suspend ce suivi 3 s. Toucher une ligne y place la
/// lecture.
///
/// Le minutage mot à mot est estimé ([buildTimedLyrics]) : la source ne donne
/// que le début des lignes. Animations réduites : la lumière avance dans le
/// texte, rien d'autre ne bouge.
library;

import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/lyrics/lyrics_glow.dart';
import 'package:anymusic/features/lyrics/lyrics_motion.dart';
import 'package:anymusic/features/lyrics/lyrics_timing.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_stage.dart';
import 'package:anymusic/shared/widgets/am_frame_clock.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({
    super.key,
    required this.lyrics,
    this.fontSize = 36,
    this.bleed = EdgeInsets.zero,
    this.calm = false,
  });

  final SongLyrics lyrics;

  /// Taille des lignes (la ligne courante garde cette taille, les autres
  /// sont légèrement réduites).
  final double fontSize;

  /// Espace libre à gauche et à droite de la vue, où la lueur peut déborder.
  final EdgeInsets bleed;

  /// Petite vue : pleine cadence d'écran pendant les glissements seulement,
  /// cadence des décors le reste du temps.
  final bool calm;

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  final ScrollController _scroll = ScrollController();
  final LyricClock _clock = LyricClock();
  late LyricsStage _stage;
  bool _visible = true;

  /// Hauteur visible, et marge avant la première ligne.
  double _viewport = 600;
  double get _lead => _viewport * 0.3;

  /// Défilement manuel en cours : suivi automatique suspendu, flou retiré.
  bool _userScrolling = false;
  Timer? _resumeFollow;

  @override
  void initState() {
    super.initState();
    final s = ref.read(playerControllerProvider);
    _stage = _newStage();
    _clock.rate = s.rate;
    _clock.sync(
      _seconds(s.position),
      playing: s.status == PlayerStatus.playing,
    );
    _place();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Muette sous une page qui la recouvre, comme un `Ticker`.
    _visible = TickerMode.valuesOf(context).enabled;
    _wake();
  }

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lyrics, widget.lyrics)) {
      final old = _stage;
      _stage = _newStage();
      // Encore lue par le dessin précédent jusqu'à la fin de cette image.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      _place();
    }
  }

  Color _glow = AppPalette.gold;

  LyricsStage _newStage() => LyricsStage(
    buildTimedLyrics(
      widget.lyrics,
      songEnd: ref.read(playerControllerProvider).duration,
    ),
  )..setGlow(_glow, jump: true);

  static double _seconds(Duration d) => d.inMicroseconds / 1e6;

  int _indexAt(double t) =>
      activeItemIndex(_stage.items, Duration(microseconds: (t * 1e6).round()));

  /// Met la scène à l'instant courant, sans animation.
  void _place() {
    _stage
      ..time = _clock.time
      ..setActive(_indexAt(_clock.time), jump: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow(jump: true);
    });
    _wake();
  }

  /// L'horloge s'arrête seule quand plus rien ne bouge.
  void _wake() {
    if (!_visible || !widget.lyrics.synced) return _sleep();
    if (widget.calm && !_userScrolling && !_stage.gliding) {
      AmFrameClock.instance.remove(_onFrame);
      AmPulse.instance.add(_onFrame);
    } else {
      AmPulse.instance.remove(_onFrame);
      AmFrameClock.instance.add(_onFrame);
    }
  }

  void _sleep() {
    AmFrameClock.instance.remove(_onFrame);
    AmPulse.instance.remove(_onFrame);
  }

  void _onFrame(double dt) {
    _clock.advance(dt);
    _stage.time = _clock.time;
    final active = _indexAt(_clock.time);
    if (active != _stage.active) {
      _stage.setActive(active);
      _follow();
    }
    final moving = _stage.step(dt);
    _stage.redraw();
    !moving && !_clock.playing ? _sleep() : _wake();
  }

  void _follow({bool jump = false}) {
    final active = _stage.active;
    if (_userScrolling || active < 0 || !_scroll.hasClients) return;
    final (top, height) = _stage.extentOf(active);
    // Cette liste seulement : `Scrollable.ensureVisible` ferait aussi défiler
    // les listes parentes (panneau « À l'écoute »).
    final position = _scroll.position;
    final target = (_lead + top - (_viewport - height) * 0.33).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    final delta = target - position.pixels;
    if (delta == 0) return;
    // La liste saute ; les lignes, elles, glissent jusqu'à leur place.
    position.jumpTo(target);
    if (!jump) _stage.glide(delta, _viewport);
  }

  bool _onScroll(ScrollNotification n) {
    if (n is UserScrollNotification ||
        (n is ScrollUpdateNotification && n.dragDetails != null)) {
      _resumeFollow?.cancel();
      if (!_userScrolling) {
        _userScrolling = true;
        _stage.setSharp(true);
        _wake();
      }
      _resumeFollow = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        _userScrolling = false;
        _stage.setSharp(false);
        _follow();
        _wake();
      });
    }
    return false;
  }

  void _seek(int index) {
    if (index < 0) return;
    final start = _stage.items[index].start;
    _resumeFollow?.cancel();
    _userScrolling = false;
    _stage.setSharp(false);
    ref.read(playerControllerProvider.notifier).seekTo(start);
    _clock.jump(_seconds(start));
    _wake();
  }

  void _hover(int index) {
    _stage.setHover(index);
    _wake();
  }

  @override
  void dispose() {
    _sleep();
    _resumeFollow?.cancel();
    _stage.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerControllerProvider, (prev, next) {
      _clock.rate = next.rate;
      if (prev?.position != next.position || prev?.status != next.status) {
        _clock.sync(
          _seconds(next.position),
          playing: next.status == PlayerStatus.playing,
        );
        _wake();
      }
    });
    final cover = ref.watch(
      playerControllerProvider.select((s) => s.song?.coverUrl),
    );
    final glow = cover == null || cover.isEmpty
        ? const AsyncData<Color?>(null)
        : ref.watch(lyricsGlowProvider(cover));
    // Pendant le chargement, la couleur précédente reste.
    final color = glow.isLoading ? _glow : glow.value ?? AppPalette.gold;
    if (color != _glow) {
      _stage.setGlow(_glow = color);
      _wake();
    }

    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight.isFinite ? c.maxHeight : 600.0;
        final resized = h != _viewport;
        _viewport = h;
        final content = widget.lyrics.synced && _stage.items.isNotEmpty
            ? _synced(c.maxWidth - AppSpacing.lg * 2, resized)
            : _plain();
        final view = ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Colors.transparent,
            ],
            stops: [0, 0.12, 0.82, 1],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            // Pas de barre de défilement : elle barrait la vidéo voisine.
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                key: const Key('lyrics-scroll'),
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg + widget.bleed.left,
                  h * 0.3,
                  AppSpacing.lg + widget.bleed.right,
                  h * 0.55,
                ),
                child: content,
              ),
            ),
          ),
        );
        // La vue est coupée à ses bords : élargie, la lueur reste entière.
        return SizedBox(
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -widget.bleed.left,
                right: -widget.bleed.right,
                top: 0,
                bottom: 0,
                child: view,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _synced(double width, bool resized) {
    final before = _stage.height;
    _stage.room =
        widget.bleed + const EdgeInsets.symmetric(horizontal: AppSpacing.lg);
    _stage.configure(
      width: width,
      font: widget.fontSize,
      dpr: MediaQuery.devicePixelRatioOf(context),
      style: DefaultTextStyle.of(context).style.merge(
        _lineStyle(widget.fontSize).copyWith(color: const Color(0xFFFFFFFF)),
      ),
      scaler: MediaQuery.textScalerOf(context),
      reduced: AppMotion.reduced(context),
    );
    if (resized || before != _stage.height) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _follow(jump: true);
      });
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (e) => _hover(_stage.lineAt(e.localPosition.dy)),
      onExit: (_) => _hover(-1),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTapUp: (d) => _seek(_stage.lineAt(d.localPosition.dy)),
        child: RepaintBoundary(
          child: CustomPaint(
            key: const Key('lyrics-stage'),
            size: Size(width, _stage.height),
            painter: LyricsStagePainter(
              stage: _stage,
              scroll: _scroll,
              lead: _lead,
              viewport: _viewport,
              onTap: _seek,
            ),
          ),
        ),
      ),
    );
  }

  Widget _plain() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in widget.lyrics.lines)
          Padding(
            padding: EdgeInsets.symmetric(vertical: widget.fontSize * 0.22),
            child: Text(
              line.text,
              style: _lineStyle(
                widget.fontSize * 0.8,
              ).copyWith(color: AppPalette.textPrimary.withValues(alpha: 0.85)),
            ),
          ),
      ],
    );
  }
}

TextStyle _lineStyle(double size) => AppText.h1.copyWith(
  fontSize: size,
  height: 1.18,
  letterSpacing: -0.4,
  fontWeight: FontWeight.w800,
  fontVariations: const [FontVariation.weight(800)],
);
