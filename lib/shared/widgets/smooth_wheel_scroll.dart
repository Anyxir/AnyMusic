/// Défilement fluide à la molette, pour toute l'app.
///
/// Flutter applique chaque cran de molette d'un coup (saut de ~100 px). Ce
/// widget, posé à la racine, laisse le `Scrollable` concerné faire son saut
/// puis, avant le dessin de l'image, le ramène à sa position et anime vers
/// la cible (courbe douce). Les crans rapprochés s'additionnent sur la même
/// cible : l'animation ne repart jamais en arrière.
///
/// Pourquoi ça marche : le `Listener` racine reçoit l'événement molette
/// pendant la distribution, AVANT que `GestureBinding` ne résolve le
/// signal et n'appelle `ScrollPosition.pointerScroll`. On marque donc
/// « molette en cours », puis on reconnaît la notification de défilement
/// qui en découle. Les glissers (doigt, pavé tactile) ne sont pas touchés.
/// Mouvement réduit (`disableAnimations`) : comportement natif.
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

class SmoothWheelScroll extends StatefulWidget {
  const SmoothWheelScroll({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 260),
    this.curve = Curves.easeOutCubic,
  });

  final Widget child;
  final Duration duration;
  final Curve curve;

  @override
  State<SmoothWheelScroll> createState() => _SmoothWheelScrollState();
}

class _SmoothWheelScrollState extends State<SmoothWheelScroll> {
  bool _wheel = false;

  /// Cible en cours par position (crans cumulés).
  final Expando<double> _targets = Expando<double>('smooth-wheel-target');

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _wheel = true;
    // La résolution du signal est synchrone dans la même distribution.
    scheduleMicrotask(() => _wheel = false);
  }

  bool _onScroll(ScrollUpdateNotification n) {
    final delta = n.scrollDelta;
    final ctx = n.context;
    if (!_wheel || n.dragDetails != null || delta == null || ctx == null) {
      return false;
    }
    _wheel = false; // un seul Scrollable répond à un cran
    final position = Scrollable.maybeOf(ctx)?.position;
    if (position == null) return false;

    final landed = n.metrics.pixels;
    final from = landed - delta;
    // Cible calculée tout de suite : la fin de l'animation précédente
    // (annulée par le saut) ne doit pas l'effacer.
    final base = _targets[position] ?? from;
    final target = (base + delta).clamp(
      n.metrics.minScrollExtent,
      n.metrics.maxScrollExtent,
    );
    _targets[position] = target;

    scheduleMicrotask(() {
      if (!position.hasPixels) return;
      position.jumpTo(from);
      position
          .animateTo(target, duration: widget.duration, curve: widget.curve)
          .whenComplete(() {
            if (_targets[position] == target) _targets[position] = null;
          });
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerSignal: _onSignal,
      behavior: HitTestBehavior.translucent,
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: _onScroll,
        child: widget.child,
      ),
    );
  }
}
