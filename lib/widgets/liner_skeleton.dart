/// Squelette Liner (rapport §6.7 « États », §8 pattern 3 « anti-flash »).
///
/// Blocs translucides à la place du contenu pendant le chargement : jamais
/// une barre de progression qui clignote, jamais un écran vide. L'état
/// squelette est **annoncé** aux lecteurs d'écran (« Chargement… ») pour
/// qu'ils ne lisent pas des blocs muets.
library;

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
