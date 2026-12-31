// Briques d'animation partagées d'AnyMusic (habillage Lucid, 2026-12-24).
//
// Toutes respectent « réduire les animations » (`AppMotion.of`) : durée
// nulle, contenu final affiché d'emblée.
//
// - [AmEntrance] : apparition en cascade (fondu + glissement + léger zoom)
//   des éléments d'une grille ou d'une liste, jouée une seule fois par
//   élément et par écran (mémorisée dans le `PageStorage`).
// - [AmSwap] : fondu enchaîné entre deux contenus (pochette, titre) quand
//   la clé change — nouvelle piste, nouvel état.
// - [AmIconSwap] : échange d'icône avec zoom et quart de tour (lecture ↔
//   pause).
// - [AmBranchFade] : transition d'onglet sans remonter le contenu
//   (l'`IndexedStack` du routeur garde ses états).
// - [AmEqualizer] : barres dansantes du morceau en cours.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';

/// Décalage maximal de la cascade : au-delà de ce rang, les éléments
/// arrivent avec le dernier groupe (une longue liste n'attend jamais).
const int _maxStaggerSteps = 10;

/// Pas de la cascade.
const Duration _staggerStep = Duration(milliseconds: 35);

/// Apparition en cascade d'un élément de grille / liste.
///
/// [index] règle le retard ; [id] identifie l'élément dans l'écran pour ne
/// jouer l'entrée qu'une fois (un élément recréé par le défilement
/// apparaît sans animation).
class AmEntrance extends StatefulWidget {
  const AmEntrance({
    required this.index,
    required this.id,
    required this.child,
    super.key,
    this.offset = 14,
  });

  final int index;
  final String id;
  final Widget child;

  /// Glissement vertical de départ (px logiques).
  final double offset;

  @override
  State<AmEntrance> createState() => _AmEntranceState();
}

class _AmEntranceState extends State<AmEntrance>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _curve;
  bool _decided = false;

  String get _storageId => 'am-entrance-${widget.id}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_decided) return;
    _decided = true;
    final storage = PageStorage.maybeOf(context);
    final seen =
        storage?.readState(context, identifier: _storageId) as bool? ?? false;
    final duration = AppMotion.of(context, AppMotion.slow);
    if (seen || duration == Duration.zero) return;
    storage?.writeState(context, true, identifier: _storageId);

    final step = math.min(widget.index, _maxStaggerSteps);
    final delay = _staggerStep * step;
    final total = duration + delay;
    final controller = AnimationController(vsync: this, duration: total);
    _controller = controller;
    _curve = CurvedAnimation(
      parent: controller,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1,
        curve: AppMotion.emphasized,
      ),
    );
    controller.forward();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = _curve;
    if (curve == null) return widget.child;
    return AnimatedBuilder(
      animation: curve,
      builder: (context, child) {
        // Structure constante (Opacity + Transform) : la retirer en fin
        // d'animation remonterait l'enfant et perdrait son état.
        final t = curve.value;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * widget.offset),
            child: Transform.scale(scale: 0.97 + 0.03 * t, child: child),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Fondu pour `AnimatedSwitcher.transitionBuilder`.
///
/// Le fondu par défaut de Flutter reprend la clé de l'enfant : un contenu qui
/// revient avant la fin de sa sortie (survol rapide) donne deux enfants de
/// même clé, et l'écran cesse de se mettre à jour. Sans clé, chaque passage
/// reste distinct. À passer à tout `AnimatedSwitcher` sans transition propre.
Widget amFade(Widget child, Animation<double> animation) =>
    FadeTransition(opacity: animation, child: child);

/// Fondu enchaîné avec léger zoom quand [switchKey] change.
class AmSwap extends StatelessWidget {
  const AmSwap({
    required this.switchKey,
    required this.child,
    super.key,
    this.alignment = Alignment.center,
  });

  final Object? switchKey;
  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: AppMotion.of(context, AppMotion.normal),
      reverseDuration: AppMotion.of(context, AppMotion.fast),
      switchInCurve: AppMotion.enter,
      switchOutCurve: AppMotion.exit,
      layoutBuilder: (current, previous) =>
          Stack(alignment: alignment, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(switchKey), child: child),
    );
  }
}

/// Échange d'icône : zoom + quart de tour, rapide.
class AmIconSwap extends StatelessWidget {
  const AmIconSwap({required this.switchKey, required this.child, super.key});

  final Object? switchKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: AppMotion.of(context, AppMotion.fast + AppMotion.fast),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: RotationTransition(
          turns: Tween<double>(begin: -0.125, end: 0).animate(animation),
          child: ScaleTransition(scale: animation, child: child),
        ),
      ),
      child: KeyedSubtree(key: ValueKey(switchKey), child: child),
    );
  }
}

/// Transition d'onglet : à chaque changement de [index], le contenu
/// réapparaît en fondu avec un léger glissement — sans être remonté.
class AmBranchFade extends StatefulWidget {
  const AmBranchFade({required this.index, required this.child, super.key});

  final int index;
  final Widget child;

  @override
  State<AmBranchFade> createState() => _AmBranchFadeState();
}

class _AmBranchFadeState extends State<AmBranchFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AppMotion.slow,
    value: 1,
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.emphasized,
  );

  @override
  void didUpdateWidget(AmBranchFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index && !AppMotion.reduced(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        // Structure constante : jamais de remontage du contenu routé.
        final t = _curve.value;
        return Opacity(
          opacity: 0.2 + 0.8 * t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 10),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Barres d'égaliseur dorées : marquent le morceau ou la playlist en cours.
/// Elles dansent pendant la lecture et se posent en pause.
class AmEqualizer extends ConsumerStatefulWidget {
  const AmEqualizer({required this.playing, super.key, this.size = 16});

  final bool playing;
  final double size;

  @override
  ConsumerState<AmEqualizer> createState() => _AmEqualizerState();
}

class _AmEqualizerState extends ConsumerState<AmEqualizer> {
  /// Durée d'une boucle (s) et position dans la boucle (0 → 1).
  static const double _loop = 1.6;
  final ValueNotifier<double> _phase = ValueNotifier(0);

  void _onPulse(double dt) => _phase.value = (_phase.value + dt / _loop) % 1;

  @override
  void dispose() {
    AmPulse.instance.remove(_onPulse);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final run =
        widget.playing &&
        ref.watch(ambientMotionProvider) &&
        TickerMode.valuesOf(context).enabled &&
        !AppMotion.reduced(context);
    run ? AmPulse.instance.add(_onPulse) : AmPulse.instance.remove(_onPulse);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _EqualizerPainter(
            _phase,
            playing: widget.playing,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _EqualizerPainter extends CustomPainter {
  _EqualizerPainter(this.phase, {required this.playing, required this.color})
    : super(repaint: phase);

  final ValueNotifier<double> phase;
  final bool playing;
  final Color color;

  /// Battements par boucle et décalage de chaque barre : entiers, pour que
  /// la boucle se referme sans à-coup.
  static const _bars = [(2, 0.0), (3, 1.7), (2, 3.1), (4, 4.4)];

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / _bars.length;
    final paint = Paint()..color = color;
    for (var i = 0; i < _bars.length; i++) {
      final (beats, shift) = _bars[i];
      final wave = math.sin(phase.value * 2 * math.pi * beats + shift);
      final h = size.height * (playing ? 0.6 + 0.35 * wave : 0.2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * slot, size.height - h, slot * 0.6, h),
          const Radius.circular(1),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqualizerPainter old) =>
      old.playing != playing || old.color != color;
}
