// Apparition douce (fondu + léger glissement vertical) d'un contenu qui
// vient de remplacer un autre état. Contrairement à AnimatedSwitcher,
// l'ancien contenu disparaît immédiatement : jamais deux états à la fois
// dans l'arbre (lisibilité, lecteurs d'écran, tests). Instantané si les
// animations sont réduites.

import 'package:flutter/material.dart';

import 'package:anymusic/core/theme/design_tokens.dart';

class FadeIn extends StatelessWidget {
  const FadeIn({required this.child, super.key, this.offset = 12});

  final Widget child;
  final double offset;

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.of(context, AppMotion.normal);
    if (duration == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration,
      curve: AppMotion.enter,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, (1 - t) * offset),
          child: child,
        ),
      ),
      child: child,
    );
  }
}
