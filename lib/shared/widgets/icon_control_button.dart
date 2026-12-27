/// Bouton de contrôle icône partagé entre le lecteur complet et le
/// mini-lecteur (spec mini-lecteur 2026-10-25 : le transport du mini reprend
/// EXACTEMENT la matière du lecteur — extrait du fichier du lecteur pour
/// qu'il n'y ait qu'une seule définition).
library;

import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:flutter/material.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';

/// Bouton de contrôle icône générique (répétition, mélange, précédente,
/// suivante, muet).
///
/// Sémantique et cibles : rôle `button` avec [semanticsLabel] (libellé
/// d'état ou d'action explicite, jamais une icône nue), cible ≥ 44 px
/// (`minimumSize` 48 px). État : [active] porte la couleur d'accent (or du
/// thème) face à la couleur secondaire — la couleur ne dit jamais rien
/// d'autre qu'un état déjà nommé par le libellé.
///
/// Visibilité (spec retours 2026-10-25, P4) :
/// - [toggle] = true marque une **bascule** (mélange, répétition, muet) : son
///   état actif s'exprime aussi par une **pastille or sous l'icône** — canal
///   forme (présent/absent), jamais la couleur seule ; l'espace est réservé
///   en permanence, aucun décalage au toggle. Les boutons momentanables
///   (précédente, suivante) ne la portent pas.
/// - Désactivé ([onPressed] null) : couleur secondaire du DA — jamais le
///   fantôme `onSurface` 38 % de Material sur verre sombre.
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
    this.toggle = false,
    this.iconSize = 20,
    this.badge,
  });

  /// Glyphe affiché.
  final IconData icon;

  /// État actif (pastille d'accent) ou non.
  final bool active;

  /// Bascule (mélange, répétition, muet) : expose l'état actif par la
  /// pastille sous l'icône. `false` = bouton momentanable.
  final bool toggle;

  /// Couleur de l'état actif.
  final Color activeColor;

  /// Couleur de l'état inactif.
  final Color inactiveColor;

  /// Appui (null = désactivé).
  final VoidCallback? onPressed;

  /// Libellé annoncé au lecteur d'écran.
  final String semanticsLabel;

  /// Jetons du thème.
  final AmTokens tokens;

  /// Petit glyphe en haut à droite de l'icône : précise l'état actif.
  final IconData? badge;

  /// Côté de l'icône (px).
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final color = active ? activeColor : inactiveColor;
    return Semantics(
      button: true,
      label: semanticsLabel,
      // Compression au press AnyMusic (§6.1 `active:scale-0.96`) : même
      // réactivité que les contrôles de fenêtre et le rail.
      child: AmPressScale(
        tokens: tokens,
        enabled: onPressed != null,
        child: IconButton(
          onPressed: onPressed,
          iconSize: iconSize,
          color: color,
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)).copyWith(
            // Désactivé = secondaire lisible (spec retours P4) : jamais de
            // fantôme sur le verre sombre. Résolution COMPLÈTE : un simple
            // `disabledForegroundColor` ferait retomber l'actif sur l'IconTheme
            // ambiant (or sur or, constaté en test de contraste).
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? tokens.textSecondary
                  : color,
            ),
          ),
          icon: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  AppIcon(icon),
                  if (badge != null)
                    Positioned(
                      top: -5,
                      right: -8,
                      child: AppIcon(
                        badge!,
                        key: const Key('icon-control-badge'),
                        fontSize: 11,
                        color: tokens.accentPrimary,
                      ),
                    ),
                ],
              ),
              if (toggle)
                SizedBox(
                  width: tokens.spaceXs,
                  height: tokens.spaceXs,
                  child: active
                      ? DecoratedBox(
                          key: const Key('icon-control-active-dot'),
                          decoration: BoxDecoration(
                            color: tokens.accentPrimary,
                            shape: BoxShape.circle,
                          ),
                        )
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
