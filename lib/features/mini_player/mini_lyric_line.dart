/// Ligne de paroles du mini-lecteur : les mots s'éclairent avec la voix, une
/// ligne trop longue glisse pour garder le mot chanté au centre, trois points
/// respirent pendant un silence.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/lyrics/lyrics_motion.dart';
import 'package:anymusic/features/lyrics/lyrics_timing.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class MiniLyricLine extends ConsumerStatefulWidget {
  const MiniLyricLine({required this.lyrics, super.key});

  final SongLyrics lyrics;

  @override
  ConsumerState<MiniLyricLine> createState() => _MiniLyricLineState();
}

class _MiniLyricLineState extends ConsumerState<MiniLyricLine> {
  final LyricClock _clock = LyricClock();
  final MiniLyricPainterState _line = MiniLyricPainterState();
  late List<LyricItem> _items;

  @override
  void initState() {
    super.initState();
    _build();
    final s = ref.read(playerControllerProvider);
    _sync(s);
  }

  @override
  void didUpdateWidget(covariant MiniLyricLine old) {
    super.didUpdateWidget(old);
    if (identical(old.lyrics, widget.lyrics)) return;
    _build();
    _wake();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _line.configure(
      DefaultTextStyle.of(context).style.copyWith(
        fontSize: 13,
        height: 1.2,
        fontWeight: FontWeight.w600,
        fontVariations: const [FontVariation.weight(600)],
        color: Colors.white,
      ),
      reduced: AppMotion.reduced(context),
    );
    _wake();
  }

  void _build() => _items = buildTimedLyrics(
    widget.lyrics,
    songEnd: ref.read(playerControllerProvider).duration,
  );

  void _sync(PlayerState s) {
    _clock
      ..rate = s.rate
      ..sync(
        s.position.inMicroseconds / 1e6,
        playing: s.status == PlayerStatus.playing,
      );
    _wake();
  }

  void _wake() => AmPulse.instance.add(_onPulse);

  void _onPulse(double dt) {
    _clock.advance(dt);
    final now = Duration(microseconds: (_clock.time * 1e6).round());
    final index = activeItemIndex(_items, now);
    final moving = _line.update(index < 0 ? null : _items[index], now, dt);
    // En pause et posée : plus rien à dessiner.
    if (!_clock.playing && !moving) AmPulse.instance.remove(_onPulse);
  }

  @override
  void dispose() {
    AmPulse.instance.remove(_onPulse);
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playerControllerProvider, (_, next) => _sync(next));
    return RepaintBoundary(
      child: CustomPaint(painter: _LinePainter(_line), size: Size.infinite),
    );
  }
}

/// Ce que la ligne montre à l'instant courant.
class MiniLyricPainterState extends ChangeNotifier {
  TextStyle _style = const TextStyle();
  bool _reduced = false;

  LyricItem? _item;
  TextPainter? _text;
  List<(double, double)> _words = const [];
  Duration _now = Duration.zero;

  /// Temps depuis l'arrivée de la ligne, et glissement d'une ligne longue.
  double _age = 1;
  double _offset = 0;
  double _width = 0;

  void configure(TextStyle style, {required bool reduced}) {
    _style = style;
    _reduced = reduced;
    _show(_item);
  }

  /// Vrai tant que la ligne n'est pas posée.
  bool update(LyricItem? item, Duration now, double dt) {
    _now = now;
    if (!identical(item, _item)) {
      _show(item);
      _age = 0;
      _offset = _target;
    }
    _age += dt;
    final gap = _target - _offset;
    _offset = _reduced || gap.abs() < 0.3
        ? _target
        : _offset + gap * (1 - math.exp(-7.5 * dt));
    notifyListeners();
    return _age < 0.3 || _offset != _target;
  }

  void _show(LyricItem? item) {
    _item = item;
    _text?.dispose();
    _text = null;
    _words = const [];
    if (item is! TimedLine) return;
    final joined = [for (final w in item.words) w.text].join(' ');
    final painter = _text = TextPainter(
      text: TextSpan(text: joined, style: _style),
      textDirection: isRtl(joined) ? TextDirection.rtl : TextDirection.ltr,
      maxLines: 1,
    )..layout();
    var at = 0;
    _words = [
      for (final word in item.words)
        () {
          final boxes = painter.getBoxesForSelection(
            TextSelection(baseOffset: at, extentOffset: at += word.text.length),
          );
          at++;
          return boxes.isEmpty
              ? (0.0, 0.0)
              : (
                  boxes.map((b) => b.left).reduce(math.min),
                  boxes.map((b) => b.right).reduce(math.max),
                );
        }(),
    ];
  }

  /// Bord de la partie chantée, depuis la gauche du texte.
  @visibleForTesting
  double get sung {
    final item = _item, text = _text;
    if (item is! TimedLine || text == null) return 0;
    final rtl = text.textDirection == TextDirection.rtl;
    var x = rtl ? text.width : 0.0;
    for (var i = 0; i < _words.length; i++) {
      final word = item.words[i];
      if (_now < word.start) break;
      final (left, right) = _words[i];
      final p = word.progressAt(_now);
      x = rtl ? right - (right - left) * p : left + (right - left) * p;
    }
    return x;
  }

  /// Décalage du texte : centré s'il tient, sinon suit le mot chanté.
  double get _target {
    final text = _text;
    if (text == null) return 0;
    if (text.width <= _width) return (_width - text.width) / 2;
    return (_width / 2 - sung).clamp(_width - text.width, 0.0);
  }

  void paint(Canvas canvas, Size size) {
    if (_width != size.width) {
      _width = size.width;
      _offset = _target;
    }
    final enter = _reduced
        ? 1.0
        : Curves.easeOutCubic.transform((_age / 0.3).clamp(0.0, 1.0));
    final text = _text;
    if (text == null) {
      // Avant la première ligne, ou entre deux : trois points.
      if (_item is TimedLine) return;
      for (var i = 0; i < 3; i++) {
        final beat = _reduced
            ? 0.5
            : 0.5 + 0.5 * math.sin(_now.inMicroseconds / 1e6 * 2.6 - i * 0.7);
        canvas.drawCircle(
          Offset(size.width / 2 + (i - 1) * 11, size.height / 2),
          2 + beat,
          Paint()
            ..color = Colors.white.withValues(
              alpha: (0.35 + 0.5 * beat) * enter,
            ),
        );
      }
      return;
    }
    final at = Offset(
      _offset,
      (size.height - text.height) / 2 + (1 - enter) * 12,
    );
    final area = (at & text.size).inflate(4);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..saveLayer(Offset.zero & size, Paint());
    text.paint(canvas, at);
    // Une lumière passe sur le texte : pleine derrière la voix, sourde devant.
    final edge = at.dx + sung;
    final rtl = text.textDirection == TextDirection.rtl;
    final lit = Colors.white.withValues(alpha: enter);
    final dim = Colors.white.withValues(alpha: 0.42 * enter);
    canvas.drawRect(
      area,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = ui.Gradient.linear(
          Offset(edge - 5, 0),
          Offset(edge + 5, 0),
          rtl ? [dim, lit] : [lit, dim],
        ),
    );
    if (text.width > size.width) {
      const fade = 0.08;
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(size.width, 0),
            const [
              Colors.transparent,
              Colors.white,
              Colors.white,
              Colors.transparent,
            ],
            const [0, fade, 1 - fade, 1],
          ),
      );
    }
    canvas
      ..restore()
      ..restore();
  }

  @override
  void dispose() {
    _text?.dispose();
    super.dispose();
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.line) : super(repaint: line);

  final MiniLyricPainterState line;

  @override
  void paint(Canvas canvas, Size size) => line.paint(canvas, size);

  @override
  bool shouldRepaint(_LinePainter old) => old.line != line;
}
