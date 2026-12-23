// Matériau « verre » de l'écrin : fond d'ambiance commun, surfaces de
// contenu translucides et réglages du liquid glass des éléments flottants.
//
// - `AmbientBackdrop` : noir d'encre éclairé de deux halos dorés très doux,
//   ancré sur l'écran (et non sur le widget) pour que la barre latérale et
//   les pages se raccordent sans couture. C'est lui que le verre réfracte.
// - `GlassPanel` : surface de contenu en verre (flou d'arrière-plan,
//   remplissage translucide, liseré lumineux). Pour les grandes surfaces
//   peu nombreuses : cartes, groupes de réglages, panneaux.
// - `AppGlass.decoration` : la même matière sans flou, pour les éléments
//   denses (lignes d'épisodes, puces) : le fond est lisse, le flou n'y
//   ajouterait rien et coûterait une passe GPU par élément.

import 'dart:ui' show ImageFilter;

import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';

import 'package:anymusic/core/theme/design_tokens.dart';

abstract final class AppGlass {
  /// Remplissage du verre : plus clair en haut à gauche (la lumière),
  /// presque transparent en bas à droite.
  static const fill = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x1CF5F2EC), Color(0x0AF5F2EC)],
  );

  /// Remplissage survolé / sélectionné : teinté d'or.
  static const fillHighlighted = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x2EE6B04A), Color(0x0FE6B04A)],
  );

  /// Liseré : le bord du verre accroche la lumière.
  static const rim = Color(0x26F5F2EC);
  static const rimHighlighted = Color(0x52E6B04A);

  /// Flou des panneaux de contenu.
  static const double blur = 20;

  static BoxDecoration decoration({
    BorderRadius borderRadius = AppRadius.brLg,
    bool highlighted = false,
  }) {
    return BoxDecoration(
      gradient: highlighted ? fillHighlighted : fill,
      borderRadius: borderRadius,
      border: Border.all(color: highlighted ? rimHighlighted : rim),
    );
  }
}

/// Surface de contenu en verre : flou de ce qui est derrière, remplissage
/// translucide, liseré. Fournit un `Material` transparent pour les ripples
/// (InkWell, ListTile) de son contenu.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    required this.child,
    super.key,
    this.padding = EdgeInsets.zero,
    this.borderRadius = AppRadius.brLg,
    this.highlighted = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: AppGlass.blur, sigmaY: AppGlass.blur),
        child: DecoratedBox(
          decoration: AppGlass.decoration(
            borderRadius: borderRadius,
            highlighted: highlighted,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// Fond d'ambiance de l'app, ancré sur l'écran.
class AmbientBackdrop extends SingleChildRenderObjectWidget {
  const AmbientBackdrop({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderAmbient(MediaQuery.sizeOf(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderAmbient).screen = MediaQuery.sizeOf(context);
  }
}

class _RenderAmbient extends RenderProxyBox {
  _RenderAmbient(this._screen);

  Size _screen;
  set screen(Size value) {
    if (value == _screen) return;
    _screen = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final rect = offset & size;
    // Origine de l'écran dans le repère de ce widget.
    final origin = offset - localToGlobal(Offset.zero);
    final w = _screen.width;
    final h = _screen.height;
    final extent = w > h ? w : h;

    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..color = AppPalette.bg);

    void glow(Offset center, double radius, Color color) {
      final c = origin + center;
      final bounds = Rect.fromCircle(center: c, radius: radius);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)])
              .createShader(bounds),
      );
    }

    // Halo principal en haut à gauche, contre-halo ambré en bas à droite.
    glow(Offset(w * 0.12, -h * 0.08), extent * 0.75, const Color(0x24E6B04A));
    glow(Offset(w * 1.02, h * 0.92), extent * 0.6, const Color(0x1CB07F24));
    glow(Offset(w * 0.55, h * 0.45), extent * 0.5, const Color(0x0AF5F2EC));
    canvas.restore();

    super.paint(context, offset);
  }
}
