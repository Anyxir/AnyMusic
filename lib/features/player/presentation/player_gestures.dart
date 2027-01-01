/// Gestes du lecteur : glisser pour changer de titre, toucher deux fois pour
/// avancer ou reculer de 10 secondes.
library;

import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// [child] suit le doigt ; lâché assez loin, il passe au titre suivant (vers
/// la gauche) ou précédent (vers la droite), sinon il revient.
class SwipeToSkip extends ConsumerStatefulWidget {
  const SwipeToSkip({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<SwipeToSkip> createState() => _SwipeToSkipState();
}

class _SwipeToSkipState extends ConsumerState<SwipeToSkip>
    with SingleTickerProviderStateMixin {
  /// Décalage, en part de la largeur.
  late final AnimationController _shift = AnimationController.unbounded(
    vsync: this,
  );

  @override
  void dispose() {
    _shift.dispose();
    super.dispose();
  }

  bool get _hasNext {
    final state = ref.read(playerControllerProvider);
    return state.upcoming.isNotEmpty || state.repeatMode != RepeatMode.off;
  }

  void _drag(DragUpdateDetails details) {
    // Rien après : le titre résiste au lieu de suivre.
    final hold = _shift.value < 0 && !_hasNext ? 0.25 : 1.0;
    _shift.value += details.primaryDelta! / (context.size?.width ?? 1) * hold;
  }

  void _settle() => unawaited(
    _shift.animateTo(
      0,
      duration: AppMotion.of(context, AppMotion.normal),
      curve: AppMotion.emphasized,
    ),
  );

  Future<void> _release(DragEndDetails details) async {
    final speed = details.primaryVelocity ?? 0;
    final shift = _shift.value;
    final next = shift < 0;
    final far = shift.abs() > 0.28 || (speed.abs() > 700 && speed * shift > 0);
    if (!far || (next && !_hasNext)) return _settle();
    unawaited(HapticFeedback.selectionClick());
    await _shift.animateTo(
      next ? -0.6 : 0.6,
      duration: AppMotion.of(context, AppMotion.fast),
      curve: AppMotion.exit,
    );
    if (!mounted) return;
    final player = ref.read(playerControllerProvider.notifier);
    unawaited(next ? player.next() : player.previous());
    // Le nouveau titre entre par l'autre côté.
    _shift.value = next ? 0.25 : -0.25;
    _settle();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    // Les boutons du lecteur disent déjà ces actions au lecteur d'écran.
    excludeFromSemantics: true,
    onHorizontalDragStart: (_) => _shift.stop(),
    onHorizontalDragUpdate: _drag,
    onHorizontalDragEnd: _release,
    onHorizontalDragCancel: _settle,
    child: AnimatedBuilder(
      animation: _shift,
      builder: (context, child) => FractionalTranslation(
        translation: Offset(_shift.value, 0),
        child: Opacity(
          opacity: (1 - _shift.value.abs() * 1.5).clamp(0.0, 1.0),
          child: child,
        ),
      ),
      child: widget.child,
    ),
  );
}

/// Deux appuis à gauche ou à droite de [child] : 10 secondes en arrière ou en
/// avant, avec un repère bref.
class DoubleTapSeek extends ConsumerStatefulWidget {
  const DoubleTapSeek({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<DoubleTapSeek> createState() => _DoubleTapSeekState();
}

class _DoubleTapSeekState extends ConsumerState<DoubleTapSeek>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  late final Animation<double> _opacity = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 20),
    TweenSequenceItem(tween: ConstantTween(1), weight: 40),
    TweenSequenceItem(tween: Tween(begin: 1, end: 0), weight: 40),
  ]).animate(_flash);
  bool _forward = true;

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  void _seek(TapDownDetails details) {
    final middle = (context.size?.width ?? 0) / 2;
    setState(() => _forward = details.localPosition.dx > middle);
    unawaited(HapticFeedback.selectionClick());
    unawaited(_flash.forward(from: 0));
    unawaited(
      ref
          .read(playerControllerProvider.notifier)
          .skip(Duration(seconds: _forward ? 10 : -10)),
    );
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    excludeFromSemantics: true,
    onDoubleTapDown: _seek,
    onDoubleTap: () {},
    child: Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: FadeTransition(
              opacity: _opacity,
              child: Align(
                alignment: Alignment(_forward ? 0.7 : -0.7, 0),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: AppPalette.scrimMedium,
                    borderRadius: AppRadius.brPill,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.md,
                    ),
                    child: Text(
                      _forward ? '+ 10 s' : '− 10 s',
                      style: AppText.button,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
