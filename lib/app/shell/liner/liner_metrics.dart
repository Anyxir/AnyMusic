/// Métriques du chrome Liner (rapport §3 « Chrome de fenêtre » et §4
/// « Layout shell ») — copiées **telles quelles** du rapport.
///
/// Une seule source : le shell, le header, le rail et les tests lisent ces
/// constantes — aucune valeur de mise en page n'est écrite en dur dans un
/// widget.
library;

/// Marge OS autour de la carte flottante (`body p-1`).
const double linerWindowMargin = 4;

/// Marge intérieure de la carte (`p-1.5`).
const double linerShellPadding = 6;

/// Écart entre le header, le rail et le contenu (`gap-1.5`).
const double linerShellGap = 6;

/// Rayon de la carte flottante (`rounded-[12px]`).
const double linerShellRadius = 12;

/// Hauteur du header (`h-50`).
const double linerHeaderHeight = 50;

/// Retrait droit du header derrière la pastille de contrôles (les
/// contrôles flottants gardent le même écart qu'au sein du header).
const double linerHeaderTrailing = 8;

/// Décalage haut de la pastille de contrôles **flottante** (montée une
/// seule fois à la racine) : marge OS + centrage vertical dans le header
/// (`4 + (50 − 46) / 2 = 6`) — position identique à la pastille encastrée.
const double linerWindowPillTop =
    linerWindowMargin + (linerHeaderHeight - linerWindowPillHeight) / 2;

/// Décalage droit de la pastille flottante : marge OS + retrait du header
/// (`4 + 8 = 12`).
const double linerWindowPillRight = linerWindowMargin + linerHeaderTrailing;

/// Largeur du rail (`w-58`).
const double linerRailWidth = 58;

/// Rayon du rail en verre (`rounded-xl`).
const double linerRailRadius = 12;

/// Flou du verre du rail (`blur-20`).
const double linerRailBlur = 20;

/// Taille des icônes du rail (26 px).
const double linerRailIconSize = 26;

/// Hauteur de la pastille de contrôle de fenêtre (`h-46`).
const double linerWindowPillHeight = 46;

/// Rayon de la pastille de contrôle de fenêtre (`rounded-10`).
const double linerWindowPillRadius = 10;

/// Taille des boutons de fenêtre (34 px ; 26 px en compact).
const double linerWindowButtonSize = 34;

/// Opacité des destinations inactives du rail (55 %).
const double linerRailInactiveOpacity = 0.55;

/// Opacité des destinations au survol (90 %).
const double linerRailHoverOpacity = 0.9;

/// Facteur de compression au press des destinations du rail (`.96`).
const double linerRailPressScale = 0.96;

/// Facteur de compression au press des boutons de fenêtre (`.95`).
const double linerWindowPressScale = 0.95;

/// Écart du tooltip par rapport à sa cible (12 px).
const double linerTooltipOffset = 12;

/// Délai d'apparition du tooltip (250 ms).
const Duration linerTooltipDelay = Duration(milliseconds: 250);

/// Durée de sortie du tooltip (140 ms).
const Duration linerTooltipExit = Duration(milliseconds: 140);
