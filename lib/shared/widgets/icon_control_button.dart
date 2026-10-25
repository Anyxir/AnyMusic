/// Bouton de contrôle icône partagé entre le lecteur complet et le
/// mini-lecteur (spec mini-lecteur 2026-10-25 : le transport du mini reprend
/// EXACTEMENT la matière du lecteur — extrait du fichier du lecteur pour
/// qu'il n'y ait qu'une seule définition).
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sficon/flutter_sficon.dart';

/// Bouton de contrôle icône générique (répétition, mélange, précédente,
/// suivante, muet).
///
/// Sémantique et cibles : rôle `button` avec [semanticsLabel] (libellé
/// d'état ou d'action explicite, jamais une icône nue), cible ≥ 44 px
/// (`minimumSize` 48 px). État : [active] porte la couleur d'accent (or du
/// thème) face à la couleur secondaire — la couleur ne dit jamais rien
/// d'autre qu'un état déjà nommé par le libellé.
class IconControlButton extends StatelessWidget {
  const IconControlButton({
    super.key,
    required this.icon,
    required this.active,
    required this.activeColor,
    required this.inactiveColor,
    required this.onPressed,
    required this.semanticsLabel,
    required this.tokens,
    this.iconSize = 20,
  });

  /// Glyphe affiché.
  final IconData icon;

  /// État actif (pastille d'accent) ou non.
  final bool active;

  /// Couleur de l'état actif.
  final Color activeColor;

  /// Couleur de l'état inactif.
  final Color inactiveColor;

  /// Appui (null = désactivé).
  final VoidCallback? onPressed;

  /// Libellé annoncé au lecteur d'écran.
  final String semanticsLabel;

  /// Jetons du thème.
  final AnymusicTokens tokens;

  /// Côté de l'icône (px).
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final color = active ? activeColor : inactiveColor;
    return Semantics(
      button: true,
      label: semanticsLabel,
      child: IconButton(
        onPressed: onPressed,
        iconSize: iconSize,
        color: color,
        style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
        icon: SFIcon(icon),
      ),
    );
  }
}
