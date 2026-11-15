/// Fond Liner (rapport §7.1, E-16).
///
/// La pochette du morceau courant est peinte **floutée** (56 px) et
/// **voilée** (22 %) au-dessus du fond canvas : le contenu de la page se
/// détache sur une nappe colorée, jamais sur un aplat noir.
///
/// Sans pochette (hors-ligne, premier lancement), le fond reste le canvas
/// Liner — jamais une image cassée ni une zone vide.
library;

import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';

import 'dart:ui' show ImageFilter;

/// Flou du fond Liner (56 px).
const double linerBackdropBlur = 56;

/// Voile posé sur le fond flouté (22 %).
const double linerBackdropDim = 0.22;

/// Fond Liner : pochette floutée + voile, puis le contenu.
class LinerBackdrop extends StatelessWidget {
  const LinerBackdrop({super.key, required this.child, this.coverUrl});

  /// Contenu posé sur le fond.
  final Widget child;

  /// Pochette à flouter (`null` → fond canvas nu).
  final String? coverUrl;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: tokens.bgCanvas),
        if (coverUrl != null && coverUrl!.isNotEmpty)
          ImageFiltered(
            imageFilter: ImageFilter.blur(
              sigmaX: linerBackdropBlur,
              sigmaY: linerBackdropBlur,
            ),
            child: Image.network(
              coverUrl!,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.low,
              // Une pochette absente ne laisse jamais un cadre vide : le fond
              // canvas reste visible sous l'image manquante.
              errorBuilder: (context, error, stackTrace) =>
                  const SizedBox.shrink(),
            ),
          ),
        // Voile : 22 % de noir — le contenu reste lisible au-dessus, quel
        // que soit le thème (le voile assombrit, il ne teinte pas).
        ColoredBox(color: Colors.black.withValues(alpha: linerBackdropDim)),
        child,
      ],
    );
  }
}
