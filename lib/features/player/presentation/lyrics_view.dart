/// Rendu immersif des paroles — inspiré de Spicy Lyrics, réimplémenté en
/// Flutter pour AnyMusic (aucun code repris).
///
/// - La ligne chantée se remplit mot à mot (dégradé ivoire), chaque mot
///   s'élève légèrement et rayonne d'un halo doré pendant qu'il est chanté.
/// - Les autres lignes sont estompées et floutées selon leur distance à la
///   ligne courante ; le survol (bureau) ou le défilement manuel les rend
///   nettes.
/// - Le défilement suit la ligne courante (au tiers de la hauteur) ; un
///   défilement manuel le suspend 3 s.
/// - Toucher une ligne y place la lecture.
/// - Un long silence affiche un intermède : trois points qui se remplissent.
///
/// Le minutage mot à mot est estimé ([buildTimedLyrics]) : LRCLIB ne donne
/// que le début des lignes. Animations réduites : ni flou animé, ni
/// élévation, défilement instantané.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/lyrics/lyrics_timing.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ivoire des mots non chantés.
const Color _unsung = Color(0x52F5F2EC);

class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({super.key, required this.lyrics, this.fontSize = 36});

  final SongLyrics lyrics;

  /// Taille des lignes (la ligne courante garde cette taille, les autres
  /// sont légèrement réduites).
  final double fontSize;

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  final ScrollController _scroll = ScrollController();

  /// Horloge lissée : position du lecteur extrapolée image par image.
  final ValueNotifier<Duration> _clock = ValueNotifier(Duration.zero);
  Duration _basePosition = Duration.zero;
  DateTime _baseAt = DateTime.now();
  bool _playing = false;
  bool _visible = true;

  List<LyricItem> _items = const [];
  List<GlobalKey> _keys = const [];
  int _active = -1;

  /// Défilement manuel en cours : suivi automatique suspendu, flou retiré.
  bool _userScrolling = false;
  Timer? _resumeFollow;

  @override
  void initState() {
    super.initState();
    _rebuildItems();
    final s = ref.read(playerControllerProvider);
    _sync(s.position, s.status == PlayerStatus.playing);
    _clock.value = _basePosition;
    _active = activeItemIndex(_items, _clock.value);
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(jump: true));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Muette sous une page qui la recouvre, comme un `Ticker`.
    _visible = TickerMode.valuesOf(context).enabled;
    _syncPulse();
  }

  /// L'horloge ne bat que pendant la lecture d'un texte synchronisé.
  void _syncPulse() => _playing && _visible && widget.lyrics.synced
      ? AmPulse.instance.add(_onPulse)
      : AmPulse.instance.remove(_onPulse);

  void _onPulse(double _) => _advance();

  @override
  void didUpdateWidget(covariant LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lyrics, widget.lyrics)) {
      _rebuildItems();
      _active = -1;
      _syncPulse();
      _advanceSoon();
    }
  }

  void _rebuildItems() {
    final duration = ref.read(playerControllerProvider).duration;
    _items = buildTimedLyrics(widget.lyrics, songEnd: duration);
    _keys = [for (final _ in _items) GlobalKey()];
  }

  void _sync(Duration position, bool playing) {
    _basePosition = position;
    _baseAt = DateTime.now();
    _playing = playing;
  }

  /// En pause, l'horloge est arrêtée : un seul rattrapage après un saut,
  /// hors de la phase de construction.
  void _advanceSoon() => scheduleMicrotask(() {
    if (mounted) _advance();
  });

  void _advance() {
    var t = _basePosition;
    if (_playing) {
      final elapsed = DateTime.now().difference(_baseAt);
      // Extrapolation bornée : jamais plus d'1,5 s d'avance sur le lecteur.
      t += elapsed > const Duration(milliseconds: 1500)
          ? const Duration(milliseconds: 1500)
          : elapsed;
    }
    if (t == _clock.value) return;
    _clock.value = t;
    final active = activeItemIndex(_items, t);
    if (active != _active) {
      setState(() => _active = active);
      _follow();
    }
  }

  void _follow({bool jump = false}) {
    if (_userScrolling || _active < 0 || _active >= _keys.length) return;
    final ctx = _keys[_active].currentContext;
    final line = ctx?.findRenderObject();
    if (ctx == null || line == null || !_scroll.hasClients) return;
    final reduced = AppMotion.reduced(context);
    // Cette liste seulement : `Scrollable.ensureVisible` ferait aussi défiler
    // les listes parentes (panneau « À l'écoute »).
    _scroll.position.ensureVisible(
      line,
      alignment: 0.33,
      duration: jump || reduced
          ? Duration.zero
          : const Duration(milliseconds: 700),
      curve: Curves.easeOutCubic,
    );
  }

  bool _onScroll(ScrollNotification n) {
    if (n is UserScrollNotification ||
        (n is ScrollUpdateNotification && n.dragDetails != null)) {
      _resumeFollow?.cancel();
      if (!_userScrolling) setState(() => _userScrolling = true);
      _resumeFollow = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        setState(() => _userScrolling = false);
        _follow();
      });
    }
    return false;
  }

  void _seek(LyricItem item) {
    _resumeFollow?.cancel();
    _userScrolling = false;
    ref.read(playerControllerProvider.notifier).seekTo(item.start);
    _sync(item.start, _playing);
    _advanceSoon();
  }

  @override
  void dispose() {
    AmPulse.instance.remove(_onPulse);
    _resumeFollow?.cancel();
    _clock.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerControllerProvider, (prev, next) {
      final playing = next.status == PlayerStatus.playing;
      if (prev?.position != next.position || prev?.status != next.status) {
        _sync(next.position, playing);
        _syncPulse();
        _advanceSoon();
      }
    });

    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight.isFinite ? c.maxHeight : 600.0;
        final content = widget.lyrics.synced && _items.isNotEmpty
            ? _synced()
            : _plain();
        return ShaderMask(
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
            child: SingleChildScrollView(
              key: const Key('lyrics-scroll'),
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                h * 0.3,
                AppSpacing.lg,
                h * 0.55,
              ),
              child: content,
            ),
          ),
        );
      },
    );
  }

  Widget _synced() {
    final reduced = AppMotion.reduced(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < _items.length; i++)
          KeyedSubtree(
            key: _keys[i],
            child: switch (_items[i]) {
              final TimedLine line => _LineView(
                line: line,
                clock: _clock,
                active: i == _active,
                past: i < _active,
                distance: _active < 0 ? i + 1 : (i - _active).abs(),
                sharp: _userScrolling,
                reduced: reduced,
                fontSize: widget.fontSize,
                onTap: () => _seek(line),
              ),
              final Interlude gap => _InterludeView(
                gap: gap,
                clock: _clock,
                active: i == _active,
                size: widget.fontSize,
                reduced: reduced,
              ),
            },
          ),
      ],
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

class _LineView extends StatefulWidget {
  const _LineView({
    required this.line,
    required this.clock,
    required this.active,
    required this.past,
    required this.distance,
    required this.sharp,
    required this.reduced,
    required this.fontSize,
    required this.onTap,
  });

  final TimedLine line;
  final ValueListenable<Duration> clock;
  final bool active;
  final bool past;
  final int distance;
  final bool sharp;
  final bool reduced;
  final double fontSize;
  final VoidCallback onTap;

  @override
  State<_LineView> createState() => _LineViewState();
}

class _LineViewState extends State<_LineView> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    final clear = active || _hover || widget.sharp;
    final blur = clear ? 0.0 : math.min(widget.distance, 3) * 0.9;
    final opacity = active
        ? 1.0
        : _hover
        ? 0.85
        : widget.past
        ? 0.5
        : math.max(0.32, 0.62 - widget.distance * 0.07);
    final d = AppMotion.of(context, AppMotion.slow);

    final words = Wrap(
      spacing: widget.fontSize * 0.26,
      runSpacing: widget.fontSize * 0.08,
      children: [
        for (final w in widget.line.words)
          active
              ? _SungWord(
                  word: w,
                  clock: widget.clock,
                  size: widget.fontSize,
                  reduced: widget.reduced,
                )
              : Text(
                  w.text,
                  style: _lineStyle(widget.fontSize).copyWith(
                    color: widget.past
                        ? AppPalette.textPrimary
                        : AppPalette.textPrimary.withValues(alpha: 0.75),
                  ),
                ),
      ],
    );

    return Semantics(
      button: true,
      label: widget.line.text,
      hint: 'Lire à partir de cette ligne',
      excludeSemantics: true,
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: widget.fontSize * 0.28),
            child: AnimatedScale(
              scale: active ? 1 : 0.94,
              alignment: Alignment.centerLeft,
              duration: d,
              curve: AppMotion.enter,
              child: AnimatedOpacity(
                opacity: opacity,
                duration: d,
                curve: AppMotion.enter,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: widget.reduced ? 0 : blur),
                  duration: d,
                  curve: AppMotion.enter,
                  builder: (context, sigma, child) => sigma < 0.05
                      ? child!
                      : ImageFiltered(
                          imageFilter: ImageFilter.blur(
                            sigmaX: sigma,
                            sigmaY: sigma,
                            tileMode: TileMode.decal,
                          ),
                          child: child,
                        ),
                  child: words,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mot de la ligne courante : remplissage, élévation et halo doré.
class _SungWord extends StatelessWidget {
  const _SungWord({
    required this.word,
    required this.clock,
    required this.size,
    required this.reduced,
  });

  final TimedWord word;
  final ValueListenable<Duration> clock;
  final double size;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    final style = _lineStyle(size);
    return ValueListenableBuilder<Duration>(
      valueListenable: clock,
      builder: (context, t, _) {
        final p = word.progressAt(t);
        // Halo : pendant le chant, puis s'éteint en 600 ms.
        final after = (t - word.end).inMilliseconds;
        final glow = p <= 0
            ? 0.0
            : p < 1
            ? Curves.easeOut.transform(p)
            : (1 - after / 600).clamp(0.0, 1.0);
        final lift = reduced ? 0.0 : -size * 0.05 * Curves.easeOut.transform(p);
        // Front de remplissage adouci : avant le mot, tout est éteint ; à
        // la fin, tout est allumé (jamais une lettre allumée d'avance).
        final front = p * 1.2 - 0.1;
        final lo = (front - 0.08).clamp(0.0, 1.0);
        final hi = (front + 0.08).clamp(0.0, 1.0);
        return Transform.translate(
          offset: Offset(0, lift),
          child: Stack(
            children: [
              if (glow > 0.02)
                Text(
                  word.text,
                  style: style.copyWith(
                    foreground: Paint()
                      ..color = AppPalette.goldBright.withValues(
                        alpha: 0.55 * glow,
                      )
                      ..maskFilter = MaskFilter.blur(
                        BlurStyle.normal,
                        size * 0.28,
                      ),
                  ),
                ),
              ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (bounds) => LinearGradient(
                  colors: const [
                    AppPalette.textPrimary,
                    AppPalette.textPrimary,
                    _unsung,
                    _unsung,
                  ],
                  stops: [0, lo, hi, 1],
                ).createShader(bounds),
                child: Text(word.text, style: style),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Intermède : trois points qui se remplissent et respirent.
class _InterludeView extends StatelessWidget {
  const _InterludeView({
    required this.gap,
    required this.clock,
    required this.active,
    required this.size,
    required this.reduced,
  });

  final Interlude gap;
  final ValueListenable<Duration> clock;
  final bool active;
  final double size;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    final dot = size * 0.32;
    return AnimatedSize(
      duration: AppMotion.of(context, AppMotion.slow),
      curve: AppMotion.enter,
      alignment: Alignment.topLeft,
      child: !active
          ? const SizedBox(width: double.infinity)
          : Semantics(
              label: 'Intermède instrumental',
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: size * 0.4),
                child: ValueListenableBuilder<Duration>(
                  valueListenable: clock,
                  builder: (context, t, _) {
                    final p = gap.progressAt(t);
                    final breath = reduced
                        ? 1.0
                        : 1 + 0.08 * math.sin(t.inMilliseconds / 380);
                    // Fin de l'intermède : les points se resserrent.
                    final out = p > 0.92 ? 1 - (p - 0.92) / 0.08 : 1.0;
                    return Transform.scale(
                      scale: breath * (0.6 + 0.4 * out),
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < 3; i++) ...[
                            Container(
                              width: dot,
                              height: dot,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color.lerp(
                                  _unsung,
                                  AppPalette.textPrimary,
                                  ((p * 3) - i).clamp(0.0, 1.0),
                                ),
                              ),
                            ),
                            if (i < 2) SizedBox(width: dot * 0.7),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
    );
  }
}
