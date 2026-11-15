/// Rail Liner (rapport §4 « Layout shell », E-08/E-09/E-11).
///
/// Colonne de verre de 58 px à gauche du contenu : cinq destinations
/// AnyMusic, **icônes seules** (26 px) — le libellé passe en tooltip à
/// droite (12 px d'écart), jamais en texte sous l'icône.
///
/// États (deux canaux, jamais la couleur seule) :
/// - **forme** : la destination active porte une pilule translucide ;
/// - **opacité** : active 100 %, inactive 55 %, survol 90 % — l'écart de
///   luminance reste perceptible en niveaux de gris ;
/// - press : compression `.96`.
///
/// Le rail est **non réfractif** : pas de verre dans le verre (la transparence
/// est portée par le fond `bgGlass` + le flou du `BackdropFilter`).
library;

import 'dart:ui' show ImageFilter;

import 'package:anymusic/app/shell/app_navigation.dart';
import 'package:anymusic/app/shell/liner/liner_metrics.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/core/tooltip/liner_tooltip.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/material.dart';

/// Rail vertical en verre du chrome bureau Liner.
class LinerRail extends StatelessWidget {
  const LinerRail({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// Branche courante (index) — pilote l'état visuel de sélection.
  final int selectedIndex;

  /// Sélection d'une destination.
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return ClipRRect(
      key: const Key('liner-rail'),
      borderRadius: BorderRadius.circular(linerRailRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: linerRailBlur, sigmaY: linerRailBlur),
        child: Container(
          width: linerRailWidth,
          color: tokens.bgGlass,
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, destination) in anymusicDestinations.indexed)
                _LinerRailItem(
                  destination: destination,
                  selected: index == selectedIndex,
                  onTap: () => onSelect(index),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Une destination du rail : icône 26 px, cible ≥ 44 px, tooltip à droite.
class _LinerRailItem extends StatefulWidget {
  const _LinerRailItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final ({Key key, IconData icon, String label}) destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_LinerRailItem> createState() => _LinerRailItemState();
}

class _LinerRailItemState extends State<_LinerRailItem> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    final opacity = widget.selected
        ? 1.0
        : _hovered
        ? linerRailHoverOpacity
        : linerRailInactiveOpacity;

    return LinerTooltip(
      message: widget.destination.label,
      side: LinerTooltipSide.right,
      child: Semantics(
        container: true,
        button: true,
        selected: widget.selected,
        label: widget.destination.label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: Container(
              // La clé `nav-*` est portée par la **cible** (le carré de
              // 44 px) : elle reste trouvable par les tests et par le
              // lecteur d'écran.
              key: widget.destination.key,
              // Cible ≥ 44 px (plancher a11y) — l'icône fait 26 px, la
              // cellule reste un rectangle de 44 px de côté.
              width: tokens.size44,
              height: tokens.size44,
              alignment: Alignment.center,
              // Canal FORME : pilule translucide sur la destination active.
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(tokens.radiusSm),
                color: widget.selected ? tokens.borderWhiteAlpha14 : null,
              ),
              child: AnimatedScale(
                scale: _pressed ? linerRailPressScale : 1,
                duration: tokens.durationFast,
                child: Opacity(
                  opacity: opacity,
                  child: AppIcon(
                    widget.destination.icon,
                    fontSize: linerRailIconSize,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
