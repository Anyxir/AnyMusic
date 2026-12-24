/// Fond vivant « Lucid » : les couleurs de la pochette tournent lentement
/// derrière l'app, réchauffées de lueurs dorées.
///
/// Transposition du shader du thème Spicetify Lucid : quatre disques de la
/// même pochette floutée, de tailles et de vitesses différentes, superposés
/// avec les opacités 1 / 0,75 / 0,5 / 0,5.
///
/// Coût maîtrisé : la pochette est réduite, filtrée et floutée **une seule
/// fois** par morceau dans une petite texture ([renderCoverTexture]) ; chaque
/// image du fond ne fait que quatre copies agrandies, au rythme
/// d'[AmPulse]. Aucun flou n'est recalculé en continu.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:flutter/material.dart';

/// Côté du disque de pochette dans la texture (px).
const double _discSide = 160;

/// Côté de la texture : le disque plus la marge où déborde le flou.
const double _textureSide = 208;

/// Largeur de pochette de référence des réglages de flou.
const double _referenceSide = 400;

/// Matrice saturation × luminosité × contraste (1 = neutre).
List<double> lucidColorMatrix({
  required double saturation,
  required double brightness,
  required double contrast,
}) {
  final s = saturation;
  final k = brightness * contrast;
  final r = 0.2126 * (1 - s), g = 0.7152 * (1 - s), b = 0.0722 * (1 - s);
  final o = 127.5 * (1 - contrast);
  return <double>[
    (r + s) * k, g * k, b * k, 0, o, //
    r * k, (g + s) * k, b * k, 0, o, //
    r * k, g * k, (b + s) * k, 0, o, //
    0, 0, 0, 1, 0,
  ];
}

/// Réduit [cover] à un disque flouté et coloré sur fond transparent.
Future<ui.Image> renderCoverTexture(ui.Image cover, LucidAppearance look) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final sigma = look.blur * _discSide / _referenceSide;
  const bounds = Rect.fromLTWH(0, 0, _textureSide, _textureSide);
  final disc = Rect.fromCenter(
    center: bounds.center,
    width: _discSide,
    height: _discSide,
  );
  final side = math.min(cover.width, cover.height).toDouble();
  final source = Rect.fromCenter(
    center: Offset(cover.width / 2, cover.height / 2),
    width: side,
    height: side,
  );
  canvas
    ..saveLayer(
      bounds,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.decal,
        ),
    )
    ..clipPath(Path()..addOval(disc))
    ..drawImageRect(
      cover,
      source,
      disc,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.matrix(
          lucidColorMatrix(
            saturation: look.saturation / 100,
            brightness: look.brightness / 100,
            contrast: look.contrast / 100,
          ),
        ),
    )
    ..restore();
  final picture = recorder.endRecording();
  return picture
      .toImage(_textureSide.toInt(), _textureSide.toInt())
      .whenComplete(picture.dispose);
}

/// Fond « Lucid ». [image] nul : lueurs dorées seules.
class LucidBackdrop extends StatefulWidget {
  const LucidBackdrop({
    required this.image,
    super.key,
    this.appearance = const LucidAppearance(),
    this.animate = false,
  });

  final ImageProvider? image;
  final LucidAppearance appearance;

  /// Met le fond en mouvement. Ignoré si l'utilisateur réduit les
  /// animations.
  final bool animate;

  @override
  State<LucidBackdrop> createState() => _LucidBackdropState();
}

class _LucidBackdropState extends State<LucidBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Temps du fond, en unités du shader d'origine (3,5 s).
  final ValueNotifier<double> _time = ValueNotifier(0);
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: 1,
  )..addStatusListener(_onFade);

  bool _running = false;

  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onCover,
    onError: (_, _) => _showTexture(null, _request),
  );
  ImageInfo? _cover;
  ui.Image? _texture;
  ui.Image? _previous;

  /// Numéro de la dernière demande : un rendu tardif est ignoré.
  int _request = 0;
  bool _reduced = false;
  AppLifecycleState? _lifecycle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = WidgetsBinding.instance.lifecycleState;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = AppMotion.reduced(context);
    if (_stream == null) _resolve();
    _syncMotion();
  }

  @override
  void didUpdateWidget(LucidBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) {
      _resolve();
    } else {
      final a = oldWidget.appearance, b = widget.appearance;
      if (a.blur != b.blur ||
          a.brightness != b.brightness ||
          a.saturation != b.saturation ||
          a.contrast != b.contrast) {
        unawaited(_render(crossFade: false));
      }
    }
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle = state;
    _syncMotion();
  }

  bool get _shouldRun {
    if (!widget.animate || _reduced) return false;
    if (widget.appearance.background != LucidBackground.animated) return false;
    return switch (_lifecycle) {
      null || AppLifecycleState.resumed => true,
      // Fenêtre visible sans focus.
      AppLifecycleState.inactive => !widget.appearance.pauseWhenInactive,
      _ => false,
    };
  }

  void _syncMotion() {
    if (_shouldRun == _running) return;
    _running = !_running;
    _running ? AmPulse.instance.add(_onPulse) : AmPulse.instance.remove(_onPulse);
  }

  void _onPulse(double dt) =>
      _time.value += dt / 3.5 * widget.appearance.speed;

  void _resolve() {
    _request++;
    _stream?.removeListener(_listener);
    _stream = null;
    final image = widget.image;
    if (image == null) {
      _cover?.dispose();
      _cover = null;
      _showTexture(null, _request);
      return;
    }
    _stream = image.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  void _onCover(ImageInfo info, bool _) {
    _cover?.dispose();
    _cover = info;
    unawaited(_render(crossFade: true));
  }

  Future<void> _render({required bool crossFade}) async {
    final cover = _cover;
    if (cover == null) return;
    final request = ++_request;
    final source = cover.image.clone();
    try {
      final texture = await renderCoverTexture(source, widget.appearance);
      _showTexture(texture, request, crossFade: crossFade);
    } finally {
      source.dispose();
    }
  }

  void _showTexture(ui.Image? next, int request, {bool crossFade = true}) {
    if (!mounted || request != _request) {
      next?.dispose();
      return;
    }
    if (next == null && _texture == null) return;
    setState(() {
      if (crossFade && !_reduced) {
        _previous?.dispose();
        _previous = _texture;
        _texture = next;
        _fade.forward(from: 0);
      } else {
        _texture?.dispose();
        _texture = next;
      }
    });
  }

  void _onFade(AnimationStatus status) {
    if (status != AnimationStatus.completed || _previous == null) return;
    setState(() {
      _previous?.dispose();
      _previous = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _request++;
    AmPulse.instance.remove(_onPulse);
    _stream?.removeListener(_listener);
    _cover?.dispose();
    _texture?.dispose();
    _previous?.dispose();
    _fade.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.appearance.background == LucidBackground.solid) {
      return const ColoredBox(color: AppPalette.bg, child: SizedBox.expand());
    }
    return RepaintBoundary(
      child: CustomPaint(
        key: const Key('lucid-backdrop'),
        size: Size.infinite,
        isComplex: true,
        painter: LucidBackdropPainter(
          time: _time,
          fade: _fade,
          texture: _texture,
          previous: _previous,
          goldGlow: widget.appearance.goldGlow / 100,
        ),
      ),
    );
  }
}

class LucidBackdropPainter extends CustomPainter {
  LucidBackdropPainter({
    required this.time,
    required this.fade,
    required this.texture,
    required this.previous,
    required this.goldGlow,
  }) : super(repaint: Listenable.merge([time, fade]));

  final ValueNotifier<double> time;
  final Animation<double> fade;
  final ui.Image? texture;
  final ui.Image? previous;
  final double goldGlow;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(rect)
      ..drawRect(rect, Paint()..color = AppPalette.bg);
    final t = time.value;
    final f = Curves.easeInOut.transform(fade.value.clamp(0.0, 1.0));
    if (previous != null) {
      // Vers une autre pochette, l'ancienne reste pleine sous la nouvelle ;
      // sans remplaçante, elle s'éteint.
      _discs(canvas, size, previous!, texture == null ? 1 - f : 1, t);
    }
    if (texture != null) {
      _discs(canvas, size, texture!, previous == null ? 1 : f, t);
    }
    _gold(canvas, size, t);
    canvas.restore();
  }

  void _discs(
    Canvas canvas,
    Size size,
    ui.Image image,
    double alpha,
    double t,
  ) {
    final axis = math.max(size.width, size.height);
    final wide = size.width > size.height;
    if (alpha < 1) {
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Color.fromRGBO(0, 0, 0, alpha),
      );
    }
    void disc(Offset center, double radius, double angle, double opacity) {
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..rotate(angle)
        ..drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          Rect.fromCircle(center: Offset.zero, radius: radius),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..color = Color.fromRGBO(0, 0, 0, opacity),
        )
        ..restore();
    }

    final middle = size.center(Offset.zero);
    disc(middle, axis * 1.5, t * -0.25, 1);
    disc(middle, axis * (wide ? 1 : 0.75), t * 0.5, 0.75);
    disc(Offset.zero, axis * 0.75, t, 0.5);
    disc(
      size.bottomRight(Offset.zero),
      axis * (wide ? 0.65 : 0.5),
      t * -0.75,
      0.5,
    );
    if (alpha < 1) canvas.restore();
  }

  /// Lueurs dorées en dérive lente : l'or tient la place du vert de Lucid.
  void _gold(Canvas canvas, Size size, double t) {
    if (goldGlow <= 0) return;
    final axis = math.max(size.width, size.height);
    void glow(Offset at, double radius, Color color, double alpha) {
      final center = Offset(at.dx * size.width, at.dy * size.height);
      final a = (alpha * goldGlow).clamp(0.0, 1.0);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(
            center,
            radius * axis,
            [
              color.withValues(alpha: a),
              color.withValues(alpha: a * 0.35),
              color.withValues(alpha: 0),
            ],
            const [0, 0.45, 1],
          ),
      );
    }

    glow(
      Offset(
        0.10 + 0.14 * math.sin(t * 0.33),
        0.02 + 0.16 * math.cos(t * 0.27),
      ),
      0.62,
      AppPalette.goldDeep,
      0.26,
    );
    glow(
      Offset(
        0.82 + 0.16 * math.cos(t * 0.23),
        0.98 + 0.12 * math.sin(t * 0.31),
      ),
      0.55,
      AppPalette.goldDeep,
      0.20,
    );
    glow(
      Offset(0.5 + 0.38 * math.sin(t * 0.19), 0.45 + 0.3 * math.cos(t * 0.21)),
      0.30,
      AppPalette.gold,
      0.07,
    );
  }

  @override
  bool shouldRepaint(LucidBackdropPainter old) =>
      old.texture != texture ||
      old.previous != previous ||
      old.goldGlow != goldGlow;
}
