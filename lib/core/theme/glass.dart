// Matériau « verre » de l'écrin : fond d'ambiance commun, surfaces de
// contenu translucides et réglages du liquid glass des éléments flottants.
//
// - `AmbientBackdrop` : noir d'encre éclairé de deux halos dorés très doux,
//   ancré sur l'écran (et non sur le widget) pour que la barre latérale et
//   les pages se raccordent sans couture. C'est lui que le verre réfracte.
// - `GlassPanel` : surface de contenu en verre (remplissage translucide,
//   liseré lumineux). Pour les grandes surfaces
//   peu nombreuses : cartes, groupes de réglages, panneaux.
// - `AppGlass.decoration` : la même matière sans flou, pour les éléments
//   denses (lignes d'épisodes, puces) : le fond est lisse, le flou n'y
//   ajouterait rien et coûterait une passe GPU par élément.

import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';

/// Matière « Lucid » (thème Spicetify Lucid, 2026-12-24) : verre sombre
/// translucide posé sur la pochette floutée, liseré d'un pixel à 10 %.
/// L'or remplace le vert.
abstract final class AppGlass {
  /// Remplissage du verre : surface sombre à ~45 %, à peine plus claire en
  /// haut à gauche (la lumière).
  static const fill = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x801A1A1D), Color(0x66121214)],
  );

  /// Remplissage survolé / sélectionné : teinté d'or.
  static const fillHighlighted = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0x3DE6B04A), Color(0x801A1A1D)],
  );

  /// Fond des grandes vues (zone de contenu) : surface à 30 %, sans flou —
  /// la pochette d'arrière-plan est déjà floutée.
  static const mainBg = Color(0x4D121214);

  /// Fond des barres flottantes (mini-lecteur) : surface élevée à 70 %.
  static const barBg = Color(0xB31A1A1D);

  /// Liseré : 1 px blanc à 10 % ; 30 % au survol ; or quand sélectionné.
  static const rim = Color(0x1AF5F2EC);
  static const rimHover = Color(0x4DF5F2EC);
  static const rimHighlighted = Color(0x52E6B04A);

  /// Écart entre panneaux flottants (Lucid `--panel-gap`).
  static const double panelGap = AppSpacing.sm;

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

/// Surface de contenu en verre : remplissage translucide et liseré. Aucun
/// flou d'arrière-plan : le fond de l'app est déjà flouté, le recalculer à
/// chaque image du fond animé coûterait cher sans rien changer à l'œil.
/// Fournit un `Material` transparent pour les ripples de son contenu.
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
    );
  }
}

/// Panneau flottant de la coquille Lucid (rail, vue, lecteur, « À
/// l'écoute ») : opacité, contour et arrondi suivent les réglages
/// d'apparence.
class LucidPanel extends StatelessWidget {
  const LucidPanel({required this.child, super.key, this.opacityScale = 1});

  final Widget child;

  /// Renforce ou allège l'opacité réglée (barre du lecteur : plus dense).
  final double opacityScale;

  @override
  Widget build(BuildContext context) {
    final look = LucidAppearanceScope.of(context);
    final radius = BorderRadius.circular(look.panelRadius);
    final duration = AppMotion.of(context, AppMotion.normal);
    return AnimatedContainer(
      duration: duration,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppPalette.bg.withValues(
          alpha: (look.panelOpacity / 100 * opacityScale).clamp(0.0, 1.0),
        ),
        borderRadius: radius,
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: look.borderWidth <= 0
            ? null
            : Border.all(color: AppGlass.rim, width: look.borderWidth),
      ),
      child: Material(type: MaterialType.transparency, child: child),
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
