/// Scène des paroles : tout le texte d'un morceau, animé lettre par lettre et
/// dessiné en quelques appels par image.
///
/// Chaque lettre du morceau est dessinée une seule fois, dans une planche.
/// Ensuite la carte graphique ne fait que placer, agrandir et teinter des
/// morceaux de cette planche : aucun texte ni flou n'est recalculé pendant
/// l'animation, d'où la cadence de l'écran, 240 Hz compris.
///
/// Ce qui bouge :
/// - la lettre chantée bondit, s'incline et s'embrase, puis se pose en
///   ivoire ; le mot entier grandit avec elle, un mot tenu ondule ;
/// - des poussières s'en échappent ; une lueur suit la voix, à la couleur de
///   la pochette ;
/// - au changement de ligne, les lignes glissent l'une après l'autre sur des
///   ressorts, la nouvelle se déploie, les autres se floutent ;
/// - un silence fait respirer trois points, qui éclatent à la reprise.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/features/lyrics/lyrics_motion.dart';
import 'package:anymusic/features/lyrics/lyrics_timing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// Couleurs, en composantes 0..255.
const _ivory = (245.0, 242.0, 236.0);

/// Taille d'une ligne au repos ; celle qu'on chante est à 1.
const double _restScale = 0.88;

/// Lumière d'un mot pas encore chanté, dans la ligne courante.
const double _unsung = 0.3;

int _argb((double, double, double) c, double alpha) {
  final a = alpha <= 0 ? 0 : (alpha >= 1 ? 255 : (alpha * 255).round());
  return (a << 24) | (c.$1.round() << 16) | (c.$2.round() << 8) | c.$3.round();
}

(double, double, double) _mix(
  (double, double, double) a,
  (double, double, double) b,
  double t,
) => (
  a.$1 + (b.$1 - a.$1) * t,
  a.$2 + (b.$2 - a.$2) * t,
  a.$3 + (b.$3 - a.$3) * t,
);

(double, double, double) _rgb(Color c) => (c.r * 255, c.g * 255, c.b * 255);

double _sec(Duration d) => d.inMicroseconds / 1e6;

class LyricsStage extends ChangeNotifier {
  LyricsStage(this.items) : _motions = [for (final _ in items) _Motion()];

  final List<LyricItem> items;
  final List<_Motion> _motions;

  /// Temps chanté, en secondes.
  double time = 0;

  /// Lueur : couleur affichée, couleur visée (celle de la pochette), et le
  /// ton plus clair des lettres et des poussières.
  (double, double, double) _ember = _rgb(AppPalette.gold);
  late (double, double, double) _emberTarget = _ember;
  (double, double, double) get _flash => _mix(_ember, _ivory, 0.45);

  /// Espace libre autour du texte, avant le bord où le dessin est coupé.
  EdgeInsets room = EdgeInsets.zero;

  int _active = -1;
  int _hover = -1;
  bool _sharp = false;
  bool _reduced = false;

  double _width = 0;
  double _font = 0;
  double _dpr = 0;
  TextStyle _style = const TextStyle();
  TextScaler _scaler = TextScaler.noScaling;
  List<_Block> _blocks = const [];
  double _height = 0;
  int _revision = 0;

  _Sheet? _ink, _haze, _glow;

  /// Case de chaque lettre dans les planches.
  Map<String, int> _glyphs = const {};
  _Plate? _dot;
  final _Batch _light = _Batch();
  final _Batch _halos = _Batch();
  final _Batch _soft = _Batch();
  final _Batch _crisp = _Batch();
  final _Batch _dust = _Batch();

  /// La lueur ambiante suit la voix : position et force.
  final Spring _lightX = Spring(speed: 9, damping: 0.9);
  final Spring _lightY = Spring(speed: 9, damping: 0.9);

  double get height => _height;
  int get active => _active;

  /// Haut et hauteur d'un élément, dans la scène.
  (double, double) extentOf(int i) {
    final open = items[i] is Interlude ? _font * 1.5 : _blocks[i].height;
    return (_blocks[i].top, open);
  }

  /// Met le texte en page ; sans effet si rien n'a changé.
  void configure({
    required double width,
    required double font,
    required double dpr,
    required TextStyle style,
    required TextScaler scaler,
    required bool reduced,
  }) {
    if (_reduced != reduced) {
      _reduced = reduced;
      _retarget(jump: true);
    }
    if (width == _width &&
        font == _font &&
        dpr == _dpr &&
        style == _style &&
        scaler == _scaler) {
      return;
    }
    final sameInk =
        font == _font && dpr == _dpr && scaler == _scaler && style == _style;
    _width = width;
    _font = font;
    _dpr = dpr;
    _style = style;
    _scaler = scaler;
    _revision++;
    if (!sameInk) _disposeSheets();
    for (final b in _blocks) {
      b.dispose();
    }
    var top = 0.0;
    _blocks = [
      for (final item in items)
        () {
          final b = _Block(item, top, width, font, style, scaler);
          top += b.height;
          return b;
        }(),
    ];
    _height = top;
    // Planches gardées (largeur seule changée) : les lignes neuves doivent y
    // retrouver leurs lettres.
    if (_ink != null) {
      for (final b in _blocks) {
        b.bind(_glyphs);
      }
    }
    _retarget(jump: true);
  }

  // --- Mouvement --------------------------------------------------------

  void setActive(int index, {bool jump = false}) {
    if (index == _active && !jump) return;
    _active = index;
    _retarget(jump: jump);
  }

  /// Change la couleur de la lueur, en fondu sauf si [jump].
  void setGlow(Color color, {bool jump = false}) {
    _emberTarget = _rgb(color);
    if (jump || _reduced) _ember = _emberTarget;
  }

  void setHover(int index) {
    if (index == _hover) return;
    _hover = index;
    _retarget();
  }

  /// Lignes nettes pendant un défilement à la main.
  void setSharp(bool value) {
    if (value == _sharp) return;
    _sharp = value;
    _retarget();
  }

  /// Le défilement vient de sauter de [delta] : chaque ligne repart d'où elle
  /// était et rejoint sa place à son tour, de haut en bas.
  void glide(double delta, double viewport) {
    if (_reduced || delta == 0) return;
    final bounded = delta.clamp(-viewport, viewport);
    for (var i = 0; i < _motions.length; i++) {
      final m = _motions[i];
      final idle = m.shift.atRest;
      m.shift.value += bounded;
      final rank = delta > 0 ? i - _active + 1 : _active - i + 1;
      m.wait = idle ? (rank * 0.032).clamp(0.0, 0.32) : 0;
    }
  }

  void _retarget({bool jump = false}) {
    if (_blocks.isEmpty) return;
    for (var i = 0; i < _motions.length; i++) {
      final m = _motions[i];
      final active = i == _active;
      final distance = _active < 0 ? i + 1 : (i - _active).abs();
      final clear = active || i == _hover || _sharp;
      m.focus.target = active ? 1 : 0;
      m.blurTarget = clear || _reduced ? 0 : math.min(1, distance * 0.42);
      m.alphaTarget = active
          ? 1
          : i == _hover
          ? 0.85
          : i < _active
          ? math.max(0.2, 0.44 - distance * 0.05)
          : math.max(0.18, 0.5 - distance * 0.06);
      if (jump || _reduced) m.settle(keepShift: !jump);
    }
  }

  /// Avance les ressorts de [dt] secondes. Vrai tant que quelque chose bouge.
  bool step(double dt) {
    var moving = false;
    for (final m in _motions) {
      if (m.atRest) continue;
      m.step(dt);
      moving = true;
    }
    if (_ember != _emberTarget) {
      final next = _mix(_ember, _emberTarget, 1 - math.exp(-5 * dt));
      final gap =
          (next.$1 - _emberTarget.$1).abs() +
          (next.$2 - _emberTarget.$2).abs() +
          (next.$3 - _emberTarget.$3).abs();
      _ember = gap < 1 ? _emberTarget : next;
      moving = true;
    }
    _lightX.step(dt);
    _lightY.step(dt);
    return moving || !_lightX.atRest || !_lightY.atRest;
  }

  /// Lignes en train de glisser vers leur place, à plus d'un pixel.
  bool get gliding => _motions.any((m) => m.shift.value.abs() > 1);

  void redraw() => notifyListeners();

  /// Place qu'ouvrent les intermèdes au-dessus de l'élément [i].
  double _pushBefore(int i) {
    var push = 0.0;
    for (var k = 0; k < i; k++) {
      if (items[k] is Interlude) {
        push += _motions[k].focus.value.clamp(0.0, 1.0) * _font * 1.5;
      }
    }
    return push;
  }

  /// Ligne sous [y] (coordonnée de la scène), ou -1.
  int lineAt(double y) {
    for (var i = 0; i < _blocks.length; i++) {
      if (items[i] is! TimedLine) continue;
      final top = _blocks[i].top + _motions[i].shift.value + _pushBefore(i);
      if (y >= top && y < top + _blocks[i].height) return i;
    }
    return -1;
  }

  // --- Dessin -----------------------------------------------------------

  /// Dessine ce qui tombe entre [from] et [to].
  void _paint(Canvas canvas, double from, double to) {
    if (_blocks.isEmpty) return;
    _prepareSheets();
    final dot = _dot?.image, ink = _ink?.plate.image;
    final haze = _haze?.plate.image, glow = _glow?.plate.image;
    // Planches encore en préparation : la scène se redessine à leur arrivée.
    if (dot == null || ink == null || haze == null || glow == null) return;
    _light.clear();
    _halos.clear();
    _soft.clear();
    _crisp.clear();
    _dust.clear();
    var push = 0.0;
    for (var i = 0; i < _blocks.length; i++) {
      final block = _blocks[i], m = _motions[i];
      final y = m.shift.value + push;
      if (items[i] is Interlude) {
        final open = m.focus.value.clamp(0.0, 1.0);
        if (open > 0.01 && block.top + y < to && block.top + y > from - 200) {
          _paintInterlude(items[i] as Interlude, i, block.top + y, open);
        }
        push += open * _font * 1.5;
        continue;
      }
      if (block.top + y > to + _font || block.top + y + block.height < from) {
        continue;
      }
      _paintLine(i, block, m, y);
    }
    _light.draw(canvas, dot, BlendMode.plus);
    _halos.draw(canvas, glow, BlendMode.plus);
    _soft.draw(canvas, haze, BlendMode.srcOver);
    _crisp.draw(canvas, ink, BlendMode.srcOver);
    _dust.draw(canvas, dot, BlendMode.plus);
  }

  void _paintLine(int index, _Block block, _Motion m, double dy) {
    final focus = m.focus.value;
    final scale =
        _restScale + (1 - _restScale) * (_reduced ? smooth(focus) : focus);
    final ox = block.rtl ? _width : 0.0;
    final oy = block.top + block.height / 2;
    // La ligne vit encore un instant après la voix : ses lettres se posent.
    final alive =
        !_reduced && (focus > 0.01 && time > _sec(block.item.start) - 0.2);
    final lit = focus.clamp(0.0, 1.0);
    final blur = m.blur;
    final pieces = block.pieces;
    final ink = _ink!, haze = _haze!, glow = _glow!;

    if (alive) _spread(block, lit);
    final arrival = time - _sec(block.item.start);
    for (var w = 0; w < block.words.length; w++) {
      final word = block.words[w];
      final strength = alive ? word.strength : 0.0;
      final swell = alive ? word.swell : 1.0;
      final aside = alive ? word.aside : 0.0;
      for (var p = word.first; p < word.last; p++) {
        final piece = pieces[p];
        final since = time - piece.start;
        final pop = alive ? letterPop(since) * lit : 0.0;
        final wave = alive && word.held
            ? math.sin(time * 7 - (p - word.first) * 0.75) * strength
            : 0.0;

        // À son tour de chant, une vague parcourt la ligne.
        final ripple = alive ? letterPop(arrival - p * 0.013) * lit : 0.0;

        // Place de la lettre : le mot grandit depuis sa ligne de base, la
        // lettre bondit dans le mot.
        final grow = swell * (1 + 0.17 * pop + 0.03 * wave);
        final tilt = pop * 0.2 * (piece.hash - 0.5);
        final landed = alive ? smooth(since / 0.25) : 0.0;
        final hop =
            -_font * (0.16 * pop + 0.045 * wave + 0.07 * ripple) +
            // Pas encore chantée : posée un rien plus bas.
            (alive ? _font * 0.045 * (1 - landed) * lit : 0);
        final cx = word.cx + aside + (piece.cx - word.cx) * swell;
        final x = ox + (cx - ox) * scale;
        final y = oy + (piece.baseline + hop - oy) * scale + dy;
        final s = scale * grow;

        // Lumière : elle traverse la lettre dans le sens de lecture.
        double shade(double at) {
          final fill = smooth((time - at) / 0.11 + 0.5);
          return _unsung + (1 - _unsung) * fill;
        }

        final a0 = m.alpha + (shade(piece.start) - m.alpha) * lit;
        final a1 = m.alpha + (shade(piece.end) - m.alpha) * lit;
        final heat = (pop * 0.8 + strength * 0.12).clamp(0.0, 1.0);
        final color = heat > 0.01 ? _mix(_ivory, _flash, heat) : _ivory;
        final left = block.rtl ? a1 : a0, right = block.rtl ? a0 : a1;

        if (blur > 0.01) {
          haze.add(
            _soft,
            piece.glyph,
            x,
            y,
            s,
            tilt,
            _argb(color, left * blur),
            _argb(color, right * blur),
          );
        }
        if (blur < 0.99) {
          final k = 1 - blur;
          ink.add(
            _crisp,
            piece.glyph,
            x,
            y,
            s,
            tilt,
            _argb(color, left * k),
            _argb(color, right * k),
          );
        }
        final halo = pop * 0.95 + strength * 0.38 * landed;
        if (halo > 0.02) {
          final c = _argb(_ember, halo);
          glow.add(_halos, piece.glyph, x, y, s * 1.03, tilt, c, c);
        }
        if (alive && since > 0) {
          _paintDust(index, p, piece, word, since, x, y, scale, lit);
        }
      }
    }
    if (alive && index == _active) _paintLight(block, dy, lit);
  }

  /// Le mot qui grandit pousse la suite de sa rangée. Le début de la rangée ne
  /// bouge pas, et sa fin s'arrête au bord : le mot grandit alors moins.
  void _spread(_Block block, double lit) {
    final t = Duration(microseconds: (time * 1e6).round());
    final words = block.words;
    // Une rangée se suit dans [words], dans le sens de lecture.
    for (var first = 0, last = 0; first < words.length; first = last) {
      var gain = 0.0;
      var left = double.infinity, right = double.negativeInfinity;
      last = first;
      while (last < words.length && words[last].row == words[first].row) {
        final w = words[last++];
        w.strength = w.timing.strengthAt(t) * lit;
        gain += w.growth * w.strength * w.width;
        left = math.min(left, w.cx - w.width / 2);
        right = math.max(right, w.cx + w.width / 2);
      }
      final free = math.max(0.0, block.rtl ? left : _width - right);
      final fit = gain > free ? free / gain : 1.0;
      var pushed = 0.0;
      for (var i = first; i < last; i++) {
        final w = words[i];
        final grown = w.growth * w.strength * fit;
        final wider = grown * w.width;
        w
          ..swell = 1 + grown
          ..aside = (pushed + wider / 2) * (block.rtl ? -1 : 1);
        pushed += wider;
      }
    }
  }

  /// Lueur ambiante, derrière la lettre qu'on chante.
  void _paintLight(_Block block, double dy, double lit) {
    final pieces = block.pieces;
    if (pieces.isEmpty) return;
    var k = 0;
    while (k < pieces.length - 1 && pieces[k + 1].start <= time) {
      k++;
    }
    final fresh = _lightX.target == 0 && _lightY.target == 0;
    final y = pieces[k].baseline - _font * 0.3 + dy;
    // Toujours entière : près d'un bord, la lueur s'arrête avant lui.
    final from = -room.left, to = _width + room.right;
    final double rx = math.min(_font * 4.2, (to - from) / 2);
    final double x = math.max(from + rx, math.min(to - rx, pieces[k].cx));
    if (fresh) {
      _lightX.snap(x);
      _lightY.snap(y);
    }
    _lightX.target = x;
    _lightY.target = y;
    // S'éteint après le dernier mot.
    final out = 1 - smooth((time - pieces.last.end) / 0.8);
    final breath = 0.85 + 0.15 * math.sin(time * 2.6);
    _spot(
      _light,
      _lightX.value,
      _lightY.value,
      rx,
      _font * 2.1,
      _argb(_ember, 0.17 * lit * out * breath),
    );
  }

  /// Poussières nées avec la lettre ; un mot tenu en sème sans arrêt.
  void _paintDust(
    int line,
    int p,
    _Piece piece,
    _Word word,
    double since,
    double x,
    double y,
    double scale,
    double lit,
  ) {
    final count = word.held
        ? 3 + ((word.end - piece.start) / 0.14).floor().clamp(0, 12)
        : 3;
    for (var k = 0; k < count; k++) {
      final r1 = scatter(line, p, k * 3);
      final r2 = scatter(line, p, k * 3 + 1);
      final r3 = scatter(line, p, k * 3 + 2);
      final age = since - (k < 3 ? 0 : (k - 2) * 0.14);
      final life = 0.7 + r1 * 0.9;
      if (age <= 0 || age >= life) continue;
      final q = age / life;
      final rise = _font * (0.6 + 1.3 * r2) * (1 - (1 - q) * (1 - q));
      final drift =
          _font * ((r3 - 0.5) * 1.3 * q + 0.09 * math.sin(age * 6 + r1 * 6.3));
      final twinkle = 0.65 + 0.35 * math.sin(age * 17 + r2 * 6.3);
      final size = _font * (0.06 + 0.11 * r3 * r3) * (1 - 0.45 * q);
      _spot(
        _dust,
        x + piece.width * (r1 - 0.5) + drift,
        y - _font * 0.35 * scale - rise,
        size,
        size,
        _argb(
          _mix(_flash, _ivory, r2 * 0.6),
          lit * twinkle * smooth(age / 0.06) * (1 - q) * 0.95,
        ),
      );
    }
  }

  void _paintInterlude(Interlude gap, int index, double top, double open) {
    final p = gap.progressAt(Duration(microseconds: (time * 1e6).round()));
    final left = _sec(gap.end) - time;
    // Avant la reprise, les points se rassemblent puis éclatent.
    final gather = _reduced ? 0.0 : smooth(1 - (left - 0.25) / 0.6);
    final burst = _reduced ? 0.0 : (1 - left / 0.25).clamp(0.0, 1.0);
    final cy = top + _font * 0.75;
    final r = _font * 0.17;
    for (var i = 0; i < 3; i++) {
      final fill = smooth(p * 3 - i);
      final wave = _reduced ? 0.0 : math.sin(time * 3 - i * 0.9);
      final x0 = r * 1.4 + i * r * 3.4;
      final x = x0 + (r * 4.8 - x0) * gather;
      final y = cy - wave * r * (0.25 + 0.35 * fill) * (1 - gather);
      final s = r * (0.8 + 0.35 * fill + 0.1 * wave) * (1 + burst * 1.5);
      final a = open * (0.28 + 0.72 * fill) * (1 - burst);
      if (!_reduced) {
        _spot(_light, x, y, s * 4.5, s * 4.5, _argb(_ember, a * 0.4 * fill));
      }
      // Trois taches superposées donnent un disque net au bord doux.
      for (var n = 0; n < 3; n++) {
        _spot(_dust, x, y, s * 1.25, s * 1.25, _argb(_ivory, a * 0.75));
      }
      if (burst > 0) {
        for (var k = 0; k < 14; k++) {
          final angle = scatter(index, i, k) * 2 * math.pi;
          final far =
              _font * (0.5 + 1.8 * scatter(index, k, i)) * smooth(burst);
          _spot(
            _dust,
            x + math.cos(angle) * far,
            cy + math.sin(angle) * far * 0.6,
            r * 0.4,
            r * 0.4,
            _argb(_flash, open * (1 - burst)),
          );
        }
      }
    }
  }

  void _spot(_Batch b, double x, double y, double rx, double ry, int color) {
    b.quad(
      x - rx,
      y - ry,
      x + rx,
      y - ry,
      x + rx,
      y + ry,
      x - rx,
      y + ry,
      0,
      0,
      64,
      64,
      color,
      color,
    );
  }

  // --- Planches ---------------------------------------------------------

  void _prepareSheets() {
    if (_ink != null) return;
    final glyphs = _glyphs = <String, int>{};
    for (final b in _blocks) {
      for (final p in b.texts) {
        glyphs.putIfAbsent(p, () => glyphs.length);
      }
    }
    for (final b in _blocks) {
      b.bind(glyphs);
    }
    final texts = [
      for (final g in glyphs.keys)
        TextPainter(
          text: TextSpan(text: g, style: _style),
          textDirection: isRtl(g) ? TextDirection.rtl : TextDirection.ltr,
          textScaler: _scaler,
          maxLines: 1,
        )..layout(),
    ];
    // Deux fois la finesse de l'écran : une lettre agrandie reste nette.
    final fine = _dpr < 1.75 ? _dpr * 2 : _dpr * 1.25;
    _ink = _Sheet.draw(
      texts,
      _font,
      ratio: fine,
      pad: 0.14,
      sigma: 0,
      ready: redraw,
    );
    _haze = _Sheet.draw(
      texts,
      _font,
      ratio: _dpr,
      pad: 0.24,
      sigma: 0.05,
      ready: redraw,
    );
    _glow = _Sheet.draw(
      texts,
      _font,
      ratio: _dpr * 0.6,
      pad: 0.6,
      sigma: 0.16,
      ready: redraw,
    );
    for (final t in texts) {
      t.dispose();
    }
    _dot ??= _drawDot(redraw);
  }

  static _Plate _drawDot(VoidCallback ready) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawCircle(
      const Offset(32, 32),
      32,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(32, 32),
          32,
          const [
            Color(0xFFFFFFFF),
            Color(0x9EFFFFFF),
            Color(0x38FFFFFF),
            Color(0x0AFFFFFF),
            Color(0x00FFFFFF),
          ],
          const [0, 0.25, 0.5, 0.78, 1],
        ),
    );
    return _Plate(recorder.endRecording(), 64, 64, ready);
  }

  void _disposeSheets() {
    _ink?.dispose();
    _haze?.dispose();
    _glow?.dispose();
    _ink = _haze = _glow = null;
  }

  @override
  void dispose() {
    _disposeSheets();
    _dot?.dispose();
    for (final b in _blocks) {
      b.dispose();
    }
    for (final b in [_light, _halos, _soft, _crisp, _dust]) {
      b.dispose();
    }
    super.dispose();
  }
}

/// Peint la partie visible de la scène.
class LyricsStagePainter extends CustomPainter {
  LyricsStagePainter({
    required this.stage,
    required this.scroll,
    required this.lead,
    required this.viewport,
    required this.onTap,
  }) : _revision = stage._revision,
       super(repaint: Listenable.merge([stage, scroll]));

  final LyricsStage stage;
  final ScrollController scroll;

  /// Marge au-dessus de la scène, dans la liste défilante.
  final double lead;
  final double viewport;
  final void Function(int index) onTap;
  final int _revision;

  @override
  void paint(Canvas canvas, Size size) {
    final from = (scroll.hasClients ? scroll.offset : 0) - lead;
    stage._paint(canvas, from, from + viewport);
  }

  /// Le texte est dessiné : chaque ligne reste annoncée et activable.
  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (size) => [
        for (var i = 0; i < stage.items.length; i++)
          if (stage.items[i] case final TimedLine line)
            CustomPainterSemantics(
              rect: Rect.fromLTWH(
                0,
                stage._blocks[i].top,
                size.width,
                stage._blocks[i].height,
              ),
              properties: SemanticsProperties(
                button: true,
                label: line.text,
                hint: 'Lire à partir de cette ligne',
                textDirection: isRtl(line.text)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                onTap: () => onTap(i),
              ),
            ),
      ];

  @override
  bool shouldRepaint(LyricsStagePainter oldDelegate) =>
      oldDelegate.stage != stage ||
      oldDelegate._revision != _revision ||
      oldDelegate.lead != lead ||
      oldDelegate.viewport != viewport;

  @override
  bool shouldRebuildSemantics(LyricsStagePainter oldDelegate) =>
      oldDelegate.stage != stage || oldDelegate._revision != _revision;
}

/// Ce qui bouge dans une ligne.
class _Motion {
  final Spring shift = Spring(speed: 10.5, damping: 0.8);
  final Spring focus = Spring(speed: 13, damping: 0.68);
  double wait = 0;
  double blur = 1, blurTarget = 1;
  double alpha = 0.3, alphaTarget = 0.3;

  bool get atRest =>
      shift.atRest &&
      focus.atRest &&
      blur == blurTarget &&
      alpha == alphaTarget;

  void settle({required bool keepShift}) {
    if (!keepShift) shift.snap(0);
    focus.snap(focus.target);
    blur = blurTarget;
    alpha = alphaTarget;
  }

  void step(double dt) {
    if (wait > 0) {
      wait -= dt;
    } else {
      shift.step(dt);
    }
    focus.step(dt);
    final k = 1 - math.exp(-7 * dt);
    blur += (blurTarget - blur) * k;
    alpha += (alphaTarget - alpha) * k;
    if ((blur - blurTarget).abs() < 0.004) blur = blurTarget;
    if ((alpha - alphaTarget).abs() < 0.004) alpha = alphaTarget;
  }
}

/// Une lettre (ou un mot entier, dans les écritures liées).
class _Piece {
  _Piece({
    required this.text,
    required this.cx,
    required this.baseline,
    required this.width,
    required this.start,
    required this.end,
    required this.hash,
  });

  final String text;
  final double cx, baseline, width;
  final double start, end;
  final double hash;
  int glyph = 0;
}

class _Word {
  _Word(this.timing, this.first, this.last, this.cx, this.width, this.row)
    : held = timing.held,
      growth = timing.held ? 0.17 : wordGrowth(timing.text),
      end = _sec(timing.end);

  final TimedWord timing;
  final int first, last;
  final double cx, width;

  /// Ligne de base : deux mots de même valeur sont côte à côte.
  final double row;
  final double growth;

  /// Recalculés à chaque image.
  double strength = 0, swell = 1, aside = 0;
  final bool held;
  final double end;
}

/// Un élément mis en page. Un intermède ne prend de place que déployé.
class _Block {
  _Block(
    this.item,
    this.top,
    double width,
    double font,
    TextStyle style,
    TextScaler scaler,
  ) {
    final item = this.item;
    if (item is! TimedLine) return;
    rtl = isRtl(item.text);
    _pad = font * 0.3;
    _painter = TextPainter(
      text: TextSpan(
        text: [for (final w in item.words) w.text].join(' '),
        style: style,
      ),
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      textAlign: TextAlign.start,
      textScaler: scaler,
      // La ligne chantée déborde un peu : ne jamais toucher le bord.
    )..layout(minWidth: width * 0.96, maxWidth: width * 0.96);
    height = _painter!.height + _pad * 2;
    texts = [for (final w in item.words) ...splitForInk(w.text)];
  }

  final LyricItem item;
  final double top;
  double height = 0;
  bool rtl = false;
  double _pad = 0;
  TextPainter? _painter;

  /// Textes à dessiner, dans l'ordre des [pieces].
  List<String> texts = const [];
  Map<String, int> _glyphs = const {};

  void bind(Map<String, int> glyphs) {
    _glyphs = glyphs;
    for (final p in _pieces ?? const <_Piece>[]) {
      p.glyph = glyphs[p.text]!;
    }
  }

  List<_Piece>? _pieces;
  List<_Word> _words = const [];

  /// Placées à la première apparition de la ligne.
  List<_Piece> get pieces => _pieces ?? _place();
  List<_Word> get words {
    if (_pieces == null) _place();
    return _words;
  }

  List<_Piece> _place() {
    final painter = _painter;
    if (painter == null) return _pieces = [];
    final item = this.item as TimedLine;
    final lines = painter.computeLineMetrics();
    final pieces = <_Piece>[];
    final words = <_Word>[];
    var offset = 0;
    for (final word in item.words) {
      final first = pieces.length;
      final letters = splitForInk(word.text);
      final start = _sec(word.start), end = _sec(word.end);
      var lo = double.infinity, hi = double.negativeInfinity;
      for (var k = 0; k < letters.length; k++) {
        final stop = offset + letters[k].length;
        final boxes = painter.getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: stop),
        );
        offset = stop;
        if (boxes.isEmpty) continue;
        final box = boxes.first.toRect();
        final mid = box.center.dy;
        final line = lines.firstWhere(
          (l) => mid < l.baseline + l.descent,
          orElse: () => lines.last,
        );
        lo = math.min(lo, box.left);
        hi = math.max(hi, box.right);
        pieces.add(
          _Piece(
            text: letters[k],
            cx: box.center.dx,
            baseline: top + _pad + line.baseline,
            width: box.width,
            start: start + (end - start) * k / letters.length,
            end: start + (end - start) * (k + 1) / letters.length,
            hash: scatter(item.lineIndex, words.length, k),
          )..glyph = _glyphs[letters[k]] ?? 0,
        );
      }
      if (pieces.length > first) {
        words.add(
          _Word(
            word,
            first,
            pieces.length,
            (lo + hi) / 2,
            hi - lo,
            pieces[first].baseline,
          ),
        );
      }
      offset++; // l'espace
    }
    painter.dispose();
    _painter = null;
    _words = words;
    return _pieces = pieces;
  }

  void dispose() {
    _painter?.dispose();
    _painter = null;
  }
}

/// Dessin figé en image, prêt quelques millisecondes après sa création.
///
/// Jamais `toImageSync` ici : son image ne vit que dans la carte graphique et,
/// dessinée en continu par `drawVertices`, elle corrompt sous Windows la
/// mémoire graphique du moteur (plantage dans `GrResourceCache`). `toImage`
/// donne une image en mémoire normale.
class _Plate {
  _Plate(ui.Picture picture, int width, int height, VoidCallback ready) {
    _load(picture, width, height, ready);
  }

  ui.Image? image;
  bool _disposed = false;

  Future<void> _load(
    ui.Picture picture,
    int width,
    int height,
    VoidCallback ready,
  ) async {
    final ui.Image done;
    try {
      done = await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
    if (_disposed) return done.dispose();
    image = done;
    ready();
  }

  void dispose() {
    _disposed = true;
    image?.dispose();
    image = null;
  }
}

/// Planche : chaque lettre du morceau, dessinée une fois en blanc.
class _Sheet {
  _Sheet(this.plate, this._cells);

  /// Côté au-delà duquel la finesse est réduite.
  static const double _maxSide = 4096;

  final _Plate plate;
  final List<_Cell> _cells;

  static _Sheet draw(
    List<TextPainter> texts,
    double font, {
    required double ratio,
    required double pad,
    required double sigma,
    required VoidCallback ready,
  }) {
    final margin = font * pad;
    var r = ratio;
    late List<Offset> spots;
    late double w, h;
    // Rangement en rangées, plus fin puis plus grossier s'il déborde.
    while (true) {
      final side = math.min(_maxSide, 2048 * math.max(1.0, r / 2));
      spots = [];
      var x = 0.0, y = 0.0, row = 0.0;
      w = h = 1;
      for (final t in texts) {
        final cw = ((t.width + margin * 2) * r).ceilToDouble() + 2;
        final ch = ((t.height + margin * 2) * r).ceilToDouble() + 2;
        if (x + cw > side && x > 0) {
          x = 0;
          y += row;
          row = 0;
        }
        spots.add(Offset(x, y));
        x += cw;
        row = math.max(row, ch);
        w = math.max(w, x);
        h = math.max(h, y + ch);
      }
      if ((h <= _maxSide && w <= _maxSide) || r < 0.3) break;
      r *= 0.8;
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    if (sigma > 0) {
      final s = font * sigma * r;
      canvas.saveLayer(
        null,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: s,
            sigmaY: s,
            tileMode: TileMode.decal,
          ),
      );
    }
    final cells = <_Cell>[];
    for (var i = 0; i < texts.length; i++) {
      final t = texts[i];
      canvas
        ..save()
        ..translate(spots[i].dx + 1, spots[i].dy + 1)
        ..scale(r);
      t.paint(canvas, Offset(margin, margin));
      canvas.restore();
      final base = t.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      cells.add(
        _Cell(
          left: t.width / 2 + margin,
          up: base + margin,
          down: t.height - base + margin,
          u: spots[i].dx + 1,
          v: spots[i].dy + 1,
          ratio: r,
        ),
      );
    }
    if (sigma > 0) canvas.restore();
    return _Sheet(
      _Plate(recorder.endRecording(), w.ceil(), h.ceil(), ready),
      cells,
    );
  }

  /// Pose la lettre [glyph], centrée en [x] sur la ligne de base [y].
  void add(
    _Batch batch,
    int glyph,
    double x,
    double y,
    double scale,
    double tilt,
    int left,
    int right,
  ) {
    final c = _cells[glyph];
    final l = c.left * scale, up = c.up * scale, down = c.down * scale;
    final u1 = c.u + c.left * 2 * c.ratio, v1 = c.v + (c.up + c.down) * c.ratio;
    if (tilt.abs() < 1e-4) {
      batch.quad(
        x - l,
        y - up,
        x + l,
        y - up,
        x + l,
        y + down,
        x - l,
        y + down,
        c.u,
        c.v,
        u1,
        v1,
        left,
        right,
      );
      return;
    }
    // Petit angle : l'approximation suffit et évite deux fonctions par lettre.
    final cos = 1 - tilt * tilt / 2, sin = tilt;
    double px(double dx, double dy) => x + dx * cos - dy * sin;
    double py(double dx, double dy) => y + dx * sin + dy * cos;
    batch.quad(
      px(-l, -up),
      py(-l, -up),
      px(l, -up),
      py(l, -up),
      px(l, down),
      py(l, down),
      px(-l, down),
      py(-l, down),
      c.u,
      c.v,
      u1,
      v1,
      left,
      right,
    );
  }

  void dispose() => plate.dispose();
}

class _Cell {
  const _Cell({
    required this.left,
    required this.up,
    required this.down,
    required this.u,
    required this.v,
    required this.ratio,
  });

  /// Demi-largeur, dessus et dessous de la ligne de base, marges comprises.
  final double left, up, down;
  final double u, v, ratio;
}

/// Rectangles d'une même planche, envoyés d'un seul coup.
class _Batch {
  static const int _max = 16000;
  static final Float64List _identity = Matrix4.identity().storage;

  int _count = 0;
  Float32List _positions = Float32List(0);
  Float32List _texture = Float32List(0);
  Int32List _colors = Int32List(0);
  Uint16List _indices = Uint16List(0);
  ui.Image? _image;
  ui.ImageShader? _shader;
  final Paint _paint = Paint();

  void clear() => _count = 0;

  void quad(
    double x0,
    double y0,
    double x1,
    double y1,
    double x2,
    double y2,
    double x3,
    double y3,
    double u0,
    double v0,
    double u1,
    double v1,
    int left,
    int right,
  ) {
    if (_count >= _max || ((left | right) & 0xff000000) == 0) return;
    if (_count * 8 == _positions.length) _grow();
    final i = _count * 8, c = _count * 4;
    _positions
      ..[i] = x0
      ..[i + 1] = y0
      ..[i + 2] = x1
      ..[i + 3] = y1
      ..[i + 4] = x2
      ..[i + 5] = y2
      ..[i + 6] = x3
      ..[i + 7] = y3;
    _texture
      ..[i] = u0
      ..[i + 1] = v0
      ..[i + 2] = u1
      ..[i + 3] = v0
      ..[i + 4] = u1
      ..[i + 5] = v1
      ..[i + 6] = u0
      ..[i + 7] = v1;
    _colors
      ..[c] = left
      ..[c + 1] = right
      ..[c + 2] = right
      ..[c + 3] = left;
    _count++;
  }

  void _grow() {
    final size = math.min(_max, math.max(128, _count * 2));
    _positions = Float32List(size * 8)..setAll(0, _positions);
    _texture = Float32List(size * 8)..setAll(0, _texture);
    _colors = Int32List(size * 4)..setAll(0, _colors);
    _indices = Uint16List(size * 6);
    for (var q = 0; q < size; q++) {
      final i = q * 6, v = q * 4;
      _indices
        ..[i] = v
        ..[i + 1] = v + 1
        ..[i + 2] = v + 2
        ..[i + 3] = v
        ..[i + 4] = v + 2
        ..[i + 5] = v + 3;
    }
  }

  void draw(Canvas canvas, ui.Image image, BlendMode blend) {
    if (_count == 0) return;
    if (!identical(image, _image)) {
      _shader?.dispose();
      _image = image;
      _shader = ui.ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        _identity,
        filterQuality: FilterQuality.low,
      );
    }
    _paint
      ..shader = _shader
      ..blendMode = blend;
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_positions, 0, _count * 8),
      textureCoordinates: Float32List.sublistView(_texture, 0, _count * 8),
      colors: Int32List.sublistView(_colors, 0, _count * 4),
      indices: Uint16List.sublistView(_indices, 0, _count * 6),
    );
    canvas.drawVertices(vertices, BlendMode.modulate, _paint);
    vertices.dispose();
  }

  void dispose() {
    _shader?.dispose();
    _shader = null;
    _image = null;
  }
}
