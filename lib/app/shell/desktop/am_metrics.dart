/// Métriques du chrome AnyMusic (rapport §3 « Chrome de fenêtre » et §4
/// « Layout shell ») — copiées **telles quelles** du rapport.
///
/// Une seule source : le shell, le header, le rail et les tests lisent ces
/// constantes — aucune valeur de mise en page n'est écrite en dur dans un
/// widget.
library;

/// Marge OS autour de la carte flottante (`body p-1`).
const double amWindowMargin = 4;

/// Marge intérieure de la carte (`p-1.5`).
const double amShellPadding = 6;

/// Écart entre le header, le rail et le contenu (`gap-1.5`).
const double amShellGap = 6;

/// Rayon de la carte flottante (`rounded-[12px]`).
const double amShellRadius = 12;

/// Hauteur du header (`h-50`).
const double amHeaderHeight = 50;

/// Retrait droit du header derrière la pastille de contrôles (les
/// contrôles flottants gardent le même écart qu'au sein du header).
const double amHeaderTrailing = 8;

/// Décalage haut de la pastille de contrôles **flottante** (montée une
/// seule fois à la racine) : marge OS + centrage vertical dans le header
/// (`4 + (50 − 46) / 2 = 6`) — position identique à la pastille encastrée.
const double amWindowPillTop =
    amWindowMargin + (amHeaderHeight - amWindowPillHeight) / 2;

/// Décalage droit de la pastille flottante : marge OS + retrait du header
/// (`4 + 8 = 12`).
const double amWindowPillRight = amWindowMargin + amHeaderTrailing;

/// Largeur du rail (`w-58`).
const double amRailWidth = 58;

/// Rayon du rail en verre (`rounded-xl`).
const double amRailRadius = 12;

/// Flou du verre du rail (`blur-20`).
const double amRailBlur = 20;

/// Taille des icônes du rail (26 px).
const double amRailIconSize = 26;

/// Hauteur de la pastille de contrôle de fenêtre (`h-46`).
const double amWindowPillHeight = 46;

/// Rayon de la pastille de contrôle de fenêtre (`rounded-xl` = 12 px,
/// rapport §3.3 « conteneur glass h-46 rounded-xl »).
const double amWindowPillRadius = 12;

/// Flou du verre de la pastille (`apple-glass-pill` → `backdrop-blur-20`).
const double amWindowPillBlur = 20;

/// Taille des boutons de fenêtre (34 px ; 26 px en compact).
const double amWindowButtonSize = 34;

/// Opacité des destinations inactives du rail (55 %).
const double amRailInactiveOpacity = 0.55;

/// Opacité des destinations au survol (90 %).
const double amRailHoverOpacity = 0.9;

/// Facteur de compression au press des destinations du rail (`.96`).
const double amRailPressScale = 0.96;

/// Facteur de compression au press des boutons de fenêtre (`.95`).
const double amWindowPressScale = 0.95;

/// Écart du tooltip par rapport à sa cible (12 px).
const double amTooltipOffset = 12;

/// Délai d'apparition du tooltip (250 ms).
const Duration amTooltipDelay = Duration(milliseconds: 250);

/// Re-show : dès que la bulle a déjà été montrée, le passage suivant
/// n'attend que 40 ms (« 40 ms si déjà ouvert », rapport §6.4).
const Duration amTooltipReshow = Duration(milliseconds: 40);

/// Fermeture différée après le départ du pointeur (350 ms, rapport §6.4).
const Duration amTooltipCloseDelay = Duration(milliseconds: 350);

/// Seuil de bascule du side auto : une cible dont le haut est sous 38 px
/// reçoit la bulle en dessous (rapport §6.4 « si top<38 → bottom »).
const double amTooltipAutoFlipThreshold = 38;

/// Durée de sortie du tooltip (140 ms).
const Duration amTooltipExit = Duration(milliseconds: 140);

/// Délai anti-flash du squelette (400 ms, rapport E-16) : le skeleton n'est
/// monté qu'au-delà, un chargement rapide ne fait jamais clignoter l'écran.
const Duration amSkeletonAntiFlash = Duration(milliseconds: 400);

/// Période du `animate-pulse` des squelettes (1500 ms, rapport E-28).
const Duration amSkeletonPulse = Duration(milliseconds: 1500);
