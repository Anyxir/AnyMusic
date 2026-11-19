/// Squelette Liner (rapport §6.7 « États », §8 pattern 3 « anti-flash »).
///
/// Blocs translucides à la place du contenu pendant le chargement : jamais
/// une barre de progression qui clignote, jamais un écran vide. L'état
/// squelette est **annoncé** aux lecteurs d'écran (« Chargement… ») pour
/// qu'ils ne lisent pas des blocs muets.
library;

import 'dart:async';

import 'package:anymusic/app/shell/liner/liner_metrics.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';

/// Bloc de squelette (rectangle translucide, rayon de jeton).
class LinerSkeleton extends StatelessWidget {
  const LinerSkeleton({super.key, this.width, this.height = 16, this.radius});

  /// Largeur du bloc (`null` → toute la largeur disponible).
  final double? width;

  /// Hauteur du bloc.
  final double height;

  /// Rayon du bloc (`null` → rayon de jeton).
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: tokens.borderWhiteAlpha14,
        borderRadius: BorderRadius.circular(radius ?? tokens.radiusSm),
      ),
    );
  }
}

/// Squelette de carte (E-28) : vignette carrée + deux barres de placeholder.
///
/// `h-13 w-78 % bg-border-alpha-33` puis `h-11 w-56 % bg-border-alpha-14`,
/// le tout en `animate-pulse` — coupé sous reduced-motion.
class LinerSkeletonCard extends StatefulWidget {
  const LinerSkeletonCard({super.key});

  @override
  State<LinerSkeletonCard> createState() => _LinerSkeletonCardState();
}

class _LinerSkeletonCardState extends State<LinerSkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: linerSkeletonPulse);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduced motion : aucune boucle, opacité fixe.
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return Semantics(
      label: 'Chargement…',
      liveRegion: true,
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (context, child) => AnimatedOpacity(
            // `animate-pulse` : 0.5 → 1 en boucle. Reduced motion → 1 fixe.
            opacity: _pulse.isAnimating ? 0.5 + 0.5 * _pulse.value : 1,
            duration: tokens.durationDefault,
            curve: tokens.easeDefault,
            child: child,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Vignette `aspect-square` en alpha14.
              LayoutBuilder(
                builder: (context, constraints) {
                  final side = constraints.maxWidth.isFinite
                      ? constraints.maxWidth
                      : constraints.maxHeight;
                  return Container(
                    width: side,
                    height: side,
                    decoration: BoxDecoration(
                      color: tokens.borderWhiteAlpha14,
                      borderRadius: BorderRadius.circular(tokens.radiusSm),
                    ),
                  );
                },
              ),
              SizedBox(height: tokens.spaceSm),
              SizedBox(
                height: 13,
                child: FractionallySizedBox(
                  key: const Key('skeleton-bar-a'),
                  alignment: Alignment.centerLeft,
                  widthFactor: 0.78,
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.borderWhiteAlpha33,
                      borderRadius: BorderRadius.circular(tokens.radiusSm),
                    ),
                  ),
                ),
              ),
              SizedBox(height: tokens.spaceXs),
              SizedBox(
                height: 11,
                child: FractionallySizedBox(
                  key: const Key('skeleton-bar-b'),
                  alignment: Alignment.centerLeft,
                  widthFactor: 0.56,
                  child: Container(
                    decoration: BoxDecoration(
                      color: tokens.borderWhiteAlpha14,
                      borderRadius: BorderRadius.circular(tokens.radiusSm),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Anti-flash (E-16) : [child] n'est monté qu'après [delay] (400 ms).
///
/// Un chargement rapide ne fait donc jamais clignoter un squelette à
/// l'écran ; un chargement long l'affiche dès le seuil franchi.
class LinerSkeletonDelay extends StatefulWidget {
  const LinerSkeletonDelay({
    super.key,
    required this.child,
    this.delay = linerSkeletonAntiFlash,
  });

  /// Contenu réel affiché une fois le délai écoulé.
  final Widget child;

  /// Délai anti-flash (400 ms, rapport E-16).
  final Duration delay;

  @override
  State<LinerSkeletonDelay> createState() => _LinerSkeletonDelayState();
}

class _LinerSkeletonDelayState extends State<LinerSkeletonDelay> {
  Timer? _timer;
  bool _elapsed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.delay, () => setState(() => _elapsed = true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_elapsed) return const SizedBox.shrink();
    return widget.child;
  }
}

/// Squelette de page : quelques lignes de blocs, avec le libellé
/// « Chargement… » annoncé une seule fois.
class LinerSkeletonPage extends StatelessWidget {
  const LinerSkeletonPage({super.key, this.lines = 6});

  /// Nombre de lignes de blocs.
  final int lines;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return Semantics(
      label: 'Chargement…',
      liveRegion: true,
      child: ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.all(tokens.spaceMd),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const LinerSkeleton(width: 220, height: 24),
              SizedBox(height: tokens.spaceMd),
              for (var index = 0; index < lines; index++) ...[
                LinerSkeleton(height: 56),
                if (index < lines - 1) SizedBox(height: tokens.spaceSm),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
