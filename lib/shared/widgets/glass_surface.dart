import 'dart:ui' show ImageFilter;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// Panneau « Liquid Glass » : voile translucide + filet, découpé aux angles.
///
/// Le composant ne porte qu'une matière — couleur de surface, rayon, filet et
/// flou, tous lus dans [AnymusicTokens] — pour qu'un écran n'ait jamais à
/// écrire une valeur en dur. Le flou arrière-plan est **opt-in** et, quand il
/// est activé, il est confiné par le [ClipRRect] : jamais un `BackdropFilter`
/// plein écran qui ferait recomposer toute la fenêtre.
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.padding,
    this.radius,
    this.blur = false,
  });

  /// Contenu de la surface.
  final Widget child;

  /// Padding interne ; `tokens.spaceMd` par défaut.
  final EdgeInsetsGeometry? padding;

  /// Rayon des angles ; `tokens.radiusMd` par défaut, surcharge passée
  /// depuis les jetons par l'appelant (jamais un littéral).
  final double? radius;

  /// Flou arrière-plan borné au clip de la surface. Désactivé par défaut :
  /// le voile translucide suffit au verre, et le flou coûte une couche de
  /// composition par frame.
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final borderRadius = BorderRadius.circular(radius ?? tokens.radiusMd);
    Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surfaceGlass,
        borderRadius: borderRadius,
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Padding(
        padding: padding ?? EdgeInsets.all(tokens.spaceMd),
        child: child,
      ),
    );
    if (blur) {
      // sigma issu des jetons (borné à 12 par le thème) : flou de matière,
      // pas de la fenêtre entière.
      surface = BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: tokens.blurSigma,
          sigmaY: tokens.blurSigma,
        ),
        child: surface,
      );
    }
    // Clip toujours présent : angles nets et flou (le cas échéant) confiné.
    return ClipRRect(borderRadius: borderRadius, child: surface);
  }
}
