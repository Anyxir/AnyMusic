import 'package:anymusic/core/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Fond d'écran unique d'AnyMusic (spec §4) : dégradé charbon → noir, deux
/// halos dorés radiaux, et — une fois l'asset ajouté (tâche 2) — le
/// filigrane discret du logo.
///
/// Ce fond est **décoratif et inerte** :
/// - pas de `BackdropFilter` (aucun flou plein écran interdit ici — la
///   peinture est faite en shader de dégradé, pas en filtration) ;
/// - `IgnorePointer` partout : le fond n'intercepte jamais un geste ;
/// - `ExcludeSemantics` sur le filigrane : décoratif, non annoncé.
///
/// Le filigrane est **opt-in** : tant que `assets/images/logo.png` n'existe
/// pas (tâche 1), [AnymusicBackground] est utilisé sans argument et ne
/// charge aucune image — le repli sans image est donc le **défaut** propre,
/// pas un `errorBuilder` qui avorterait en silence. La tâche 2 passera
/// `logoAssetPath: 'assets/images/logo.png'` une fois l'asset déclaré.
class AnymusicBackground extends StatelessWidget {
  const AnymusicBackground({
    super.key,
    this.logoAssetPath,
    this.logoOpacity = 0.06,
  });

  /// Chemin de l'asset logo pour le filigrane ; `null` = pas de filigrane
  /// (état actuel, asset ajouté en tâche 2).
  final String? logoAssetPath;

  /// Opacité du filigrane : toujours très discret (6 % par défaut).
  final double logoOpacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Dégradé + halos : une seule peinture (painter), aucun flou.
          const CustomPaint(painter: _AnymusicBackdropPainter()),
          if (logoAssetPath != null)
            Positioned.fill(
              child: ExcludeSemantics(
                child: Opacity(
                  opacity: logoOpacity,
                  child: FractionallySizedBox(
                    alignment: Alignment.center,
                    widthFactor: 0.55,
                    heightFactor: 0.55,
                    child: Image.asset(
                      logoAssetPath!,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.low,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Peinture du fond : dégradé vertical charbon → noir sur toute la surface,
/// puis deux halos or radiaux — un grand en haut à droite, un plus vaste en
/// bas à gauche — posés à faible opacité pour « faire vibrer » le fond sans
/// contraindre la lisibilité (or sur charbon, jamais sous la zone de texte
/// en pleine intensité).
///
/// Toutes les couleurs viennent de [AppColors] ; seul l'alpha est déduit par
/// `withValues` — aucun littéral de couleur ici.
class _AnymusicBackdropPainter extends CustomPainter {
  const _AnymusicBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. Dégradé charbon → noir, haut → bas.
    final baseGradient = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [AppColors.neutral18, AppColors.neutral00],
    ).createShader(rect);
    canvas.drawRect(rect, Paint()..shader = baseGradient);

    // 2. Halo 1 — or doux, haut-droite, resserré.
    final haloTopRight = Rect.fromCenter(
      center: Offset(size.width * 0.95, size.height * 0.06),
      width: size.width * 1.1,
      height: size.width * 1.1,
    );
    final haloTopRightPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          AppColors.accent79.withValues(alpha: 0.12),
          AppColors.accent79.withValues(alpha: 0.0),
        ],
      ).createShader(haloTopRight);
    canvas.drawOval(haloTopRight, haloTopRightPaint);

    // 3. Halo 2 — champagne, bas-gauche, plus vaste et plus discret.
    final haloBottomLeft = Rect.fromCenter(
      center: Offset(-size.width * 0.05, size.height * 0.98),
      width: size.width * 1.4,
      height: size.width * 1.4,
    );
    final haloBottomLeftPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          AppColors.accent89.withValues(alpha: 0.08),
          AppColors.accent89.withValues(alpha: 0.0),
        ],
      ).createShader(haloBottomLeft);
    canvas.drawOval(haloBottomLeft, haloBottomLeftPaint);
  }

  @override
  bool shouldRepaint(covariant _AnymusicBackdropPainter oldDelegate) => false;
}
