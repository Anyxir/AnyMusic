/// Fond de l'écran des paroles : les couleurs de la pochette coulent
/// lentement les unes dans les autres, traversées de plis de lumière.
///
/// Un maillage de points porte les couleurs, la carte graphique remplit entre
/// eux : ni flou ni image agrandie, donc rien de boueux et presque aucun coût.
/// Un grain fin évite les bandes visibles dans les dégradés sombres. D'un
/// morceau à l'autre, les couleurs fondent. Immobile avec les animations
/// réduites ; fond d'ambiance sans pochette.
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/features/lyrics/lyrics_glow.dart';
import 'package:anymusic/features/lyrics/lyrics_motion.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LyricsBackdrop extends ConsumerStatefulWidget {
  const LyricsBackdrop({super.key, required this.url});

  final String? url;

  @override
  ConsumerState<LyricsBackdrop> createState() => _LyricsBackdropState();
}

class _LyricsBackdropState extends ConsumerState<LyricsBackdrop> {
  final _Flow _flow = _Flow();
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = AppMotion.reduced(context);
    !_still && TickerMode.valuesOf(context).enabled
        ? AmPulse.instance.add(_flow.advance)
        : AmPulse.instance.remove(_flow.advance);
  }

  @override
  void dispose() {
    AmPulse.instance.remove(_flow.advance);
    _flow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final url = widget.url;
    if (url == null || url.isEmpty) return const AmbientBackdrop();
    final tones = ref.watch(lyricsTonesProvider(url)).value;
    // Pochette pas encore lue : les couleurs précédentes restent.
    if (tones != null) _flow.setTones(tones, jump: _still);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            key: const Key('lyrics-backdrop'),
            size: Size.infinite,
            painter: _FlowPainter(_flow),
          ),
        ),
      ),
    );
  }
}

/// Une nappe de couleur : centre, course, étendue et poids.
typedef _Pool = ({
  double x,
  double y,
  double dx,
  double dy,
  double speed,
  double phase,
  double size,
  double weight,
});

class _Flow extends ChangeNotifier {
  _Flow() {
    _loadGrain();
  }

  static const int _cols = 40, _rows = 24;

  /// La première nappe reçoit la couleur la plus présente, et ainsi de suite.
  static const List<_Pool> _pools = [
    (
      x: .25,
      y: .30,
      dx: .22,
      dy: .20,
      speed: .21,
      phase: 0,
      size: .50,
      weight: 1,
    ),
    (
      x: .80,
      y: .25,
      dx: .20,
      dy: .24,
      speed: .17,
      phase: 1.9,
      size: .42,
      weight: 1,
    ),
    (
      x: .70,
      y: .85,
      dx: .26,
      dy: .18,
      speed: .24,
      phase: 4.1,
      size: .40,
      weight: 1,
    ),
    (
      x: .10,
      y: .90,
      dx: .18,
      dy: .22,
      speed: .19,
      phase: 2.7,
      size: .36,
      weight: .9,
    ),
    (
      x: .50,
      y: .55,
      dx: .34,
      dy: .28,
      speed: .28,
      phase: 5.3,
      size: .28,
      weight: .8,
    ),
    (
      x: .95,
      y: .60,
      dx: .16,
      dy: .30,
      speed: .23,
      phase: .8,
      size: .30,
      weight: .8,
    ),
  ];

  static final Uint16List _indices = () {
    final out = Uint16List(_cols * _rows * 6);
    var k = 0;
    for (var r = 0; r < _rows; r++) {
      for (var c = 0; c < _cols; c++) {
        final a = r * (_cols + 1) + c, b = a + _cols + 1;
        for (final v in [a, a + 1, b, a + 1, b + 1, b]) {
          out[k++] = v;
        }
      }
    }
    return out;
  }();

  /// Couleur de chaque nappe (rouge, vert, bleu de 0 à 1), affichée et visée.
  final Float64List _now = Float64List(_pools.length * 3);
  final Float64List _goal = Float64List(_pools.length * 3);
  bool _empty = true;

  double _time = 0;
  final Float32List _points = Float32List((_cols + 1) * (_rows + 1) * 2);
  final Int32List _colors = Int32List((_cols + 1) * (_rows + 1));

  ui.Image? _grain;
  ui.ImageShader? _grainShader;
  bool _disposed = false;

  void setTones(List<Color> tones, {required bool jump}) {
    final all = tones.isEmpty
        ? [backdropTone(AppPalette.gold), AppPalette.bg]
        : tones.length == 1
        ? [tones.first, Color.lerp(tones.first, AppPalette.bg, 0.6)!]
        : tones;
    for (var i = 0; i < _pools.length; i++) {
      final c = all[i % all.length];
      _goal
        ..[i * 3] = c.r
        ..[i * 3 + 1] = c.g
        ..[i * 3 + 2] = c.b;
    }
    if (_empty || jump) _now.setAll(0, _goal);
    _empty = false;
  }

  void advance(double dt) {
    if (_empty) return;
    _time += dt;
    final k = 1 - math.exp(-2.2 * dt);
    for (var i = 0; i < _now.length; i++) {
      _now[i] += (_goal[i] - _now[i]) * k;
    }
    notifyListeners();
  }

  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas
      ..clipRect(box)
      ..drawColor(AppPalette.bg, BlendMode.src);
    if (_empty || size.isEmpty) return;
    _fill(size);
    final mesh = ui.Vertices.raw(
      VertexMode.triangles,
      _points,
      colors: _colors,
      indices: _indices,
    );
    canvas.drawVertices(
      mesh,
      BlendMode.modulate,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    mesh.dispose();
    if (_grainShader case final grain?) {
      canvas.drawRect(box, Paint()..shader = grain);
    }
  }

  void _fill(Size size) {
    final t = _time;
    final n = _pools.length;
    final px = Float64List(n), py = Float64List(n), sharp = Float64List(n);
    for (var i = 0; i < n; i++) {
      final p = _pools[i];
      px[i] = p.x + p.dx * math.sin(t * p.speed + p.phase);
      py[i] = p.y + p.dy * math.cos(t * p.speed * 0.83 + p.phase * 1.7);
      sharp[i] = 1 / (p.size * p.size);
    }
    var v = 0;
    for (var row = 0; row <= _rows; row++) {
      final y = row / _rows;
      for (var col = 0; col <= _cols; col++, v++) {
        final x = col / _cols;
        // Le plan ondule : les nappes s'étirent en rubans au lieu de ronds.
        final u =
            x +
            0.11 * math.sin(y * 4.3 + t * 0.31) +
            0.05 * math.sin(y * 9.1 - t * 0.23 + x * 3);
        final w =
            y +
            0.12 * math.sin(x * 3.7 - t * 0.27) +
            0.05 * math.sin(x * 8.3 + t * 0.19 + y * 4);
        var r = 0.0, g = 0.0, b = 0.0, sum = 0.0;
        for (var i = 0; i < n; i++) {
          final dx = u - px[i], dy = w - py[i];
          final k =
              _pools[i].weight *
              math.exp(-(dx * dx + dy * dy) * sharp[i] * 2.4);
          // Moyenne des carrés : un mélange reste vif au lieu de griser.
          r += k * _now[i * 3] * _now[i * 3];
          g += k * _now[i * 3 + 1] * _now[i * 3 + 1];
          b += k * _now[i * 3 + 2] * _now[i * 3 + 2];
          sum += k;
        }
        // Plis de lumière en biais, puis bords plus sombres.
        final fold = 0.5 + 0.5 * math.sin((u * 1.3 + w) * 5.2 + t * 0.33);
        final far = (x - 0.5) * (x - 0.5) + (y - 0.45) * (y - 0.45);
        final light =
            (0.62 + 0.46 * smooth(fold)) * (1 - 0.7 * smooth(far * 1.7));
        int channel(double c) =>
            (math.sqrt(c / (sum + 1e-9)) * light * 255).round().clamp(0, 255);
        _points
          ..[v * 2] = x * size.width
          ..[v * 2 + 1] = y * size.height;
        _colors[v] =
            0xFF000000 | channel(r) << 16 | channel(g) << 8 | channel(b);
      }
    }
  }

  /// Grain : bruit clair et sombre presque transparent, répété.
  void _loadGrain() {
    const side = 128;
    final random = math.Random(7);
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      final noise = random.nextDouble() - random.nextDouble();
      final alpha = (noise.abs() * 11).round();
      // Composantes multipliées par l'opacité, comme l'attend le moteur.
      final tone = noise > 0 ? alpha : 0;
      pixels
        ..[i] = tone
        ..[i + 1] = tone
        ..[i + 2] = tone
        ..[i + 3] = alpha;
    }
    ui.decodeImageFromPixels(pixels, side, side, ui.PixelFormat.rgba8888, (
      image,
    ) {
      if (_disposed) return image.dispose();
      _grain = image;
      _grainShader = ui.ImageShader(
        image,
        TileMode.repeated,
        TileMode.repeated,
        Matrix4.identity().storage,
      );
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _grainShader?.dispose();
    _grain?.dispose();
    super.dispose();
  }
}

class _FlowPainter extends CustomPainter {
  _FlowPainter(this.flow) : super(repaint: flow);

  final _Flow flow;

  @override
  void paint(Canvas canvas, Size size) => flow.paint(canvas, size);

  // Reconstruit quand la pochette est lue : à redessiner.
  @override
  bool shouldRepaint(_FlowPainter old) => true;
}
