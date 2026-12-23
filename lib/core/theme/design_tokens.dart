// Jetons du design system AnyMusic (repris d'AnyAnime, refonte 2026-12) — « Black & Gold cinématique ».
//
// Source unique de vérité pour les couleurs, espacements, rayons,
// élévations et durées. Aucun écran ne doit porter de valeur brute :
// tout passe par ces jetons (ou par le ThemeData qui en dérive).
//
// Palette : noirs profonds légèrement chauds, texte blanc cassé, or
// extrait du logo officiel utilisé en ACCENT (sélection, progression,
// action principale) — jamais comme couleur dominante.

import 'package:flutter/material.dart';

/// Couleurs. Contrastes vérifiés sur [bg] (#0A0A0B) :
/// textPrimary ≈ 17:1, textSecondary ≈ 9:1, textMuted ≈ 5:1 (AA),
/// gold ≈ 10:1, error ≈ 6:1.
abstract final class AppPalette {
  // ─── Fonds et surfaces ───────────────────────────────────────────
  static const bg = Color(0xFF0A0A0B);
  static const surface = Color(0xFF121214);
  static const surfaceElevated = Color(0xFF1A1A1D);
  static const surfaceHigh = Color(0xFF232327);
  static const surfaceHighest = Color(0xFF2D2D32);

  // ─── Texte ───────────────────────────────────────────────────────
  static const textPrimary = Color(0xFFF5F2EC);
  static const textSecondary = Color(0xFFB9B5AD);
  static const textMuted = Color(0xFF8C8880);
  static const textOnGold = Color(0xFF14110A);

  // ─── Or (accent) ─────────────────────────────────────────────────
  static const gold = Color(0xFFE6B04A);
  static const goldBright = Color(0xFFF6CD6B);
  static const goldDeep = Color(0xFFB07F24);

  /// Or translucide : fonds de sélection, halos, pastilles.
  static const goldSubtle = Color(0x29E6B04A);
  static const goldFaint = Color(0x14E6B04A);

  // ─── Lignes ──────────────────────────────────────────────────────
  static const divider = Color(0x1AF5F2EC);
  static const outline = Color(0x33F5F2EC);

  // ─── Sémantique ──────────────────────────────────────────────────
  static const error = Color(0xFFFF6B6B);
  static const success = Color(0xFF5FD08B);
  static const warning = Color(0xFFF5A524);
  static const info = Color(0xFF7FB4FF);

  // ─── Voiles (scrims) pour les visuels plein cadre ───────────────
  static const scrimStrong = Color(0xE60A0A0B);
  static const scrimMedium = Color(0x990A0A0B);
  static const scrimSoft = Color(0x400A0A0B);
}

/// Espacements (grille de 4).
abstract final class AppSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;

  /// Marge horizontale de page selon la largeur disponible.
  static double pageGutter(double width) {
    if (width >= 1400) return 48;
    if (width >= 1000) return 36;
    if (width >= 600) return 24;
    return 16;
  }
}

/// Rayons.
abstract final class AppRadius {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 18;
  static const double xl = 26;
  static const double pill = 999;

  static const brSm = BorderRadius.all(Radius.circular(sm));
  static const brMd = BorderRadius.all(Radius.circular(md));
  static const brLg = BorderRadius.all(Radius.circular(lg));
  static const brXl = BorderRadius.all(Radius.circular(xl));
  static const brPill = BorderRadius.all(Radius.circular(pill));
}

/// Élévations : ombres douces, jamais énormes.
abstract final class AppElevation {
  static const subtle = [
    BoxShadow(color: Color(0x40000000), blurRadius: 8, offset: Offset(0, 2)),
  ];
  static const medium = [
    BoxShadow(color: Color(0x59000000), blurRadius: 18, offset: Offset(0, 6)),
  ];
  static const strong = [
    BoxShadow(color: Color(0x80000000), blurRadius: 32, offset: Offset(0, 12)),
  ];

  /// Halo doré discret (focus clavier, élément mis en avant).
  static const goldGlow = [
    BoxShadow(color: Color(0x40E6B04A), blurRadius: 18, spreadRadius: 1),
  ];
}

/// Mouvement : durées et courbes. Toujours passer par [AppMotion.of]
/// pour respecter « réduire les animations ».
abstract final class AppMotion {
  static const fast = Duration(milliseconds: 140);
  static const normal = Duration(milliseconds: 240);
  static const slow = Duration(milliseconds: 420);

  static const enter = Curves.easeOutCubic;
  static const exit = Curves.easeInCubic;
  static const emphasized = Curves.easeOutQuart;

  /// Vrai si l'utilisateur a demandé de réduire les animations.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Durée effective : zéro si les animations sont réduites.
  static Duration of(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}

/// Points de rupture, fondés sur la largeur réellement disponible.
abstract final class AppBreakpoints {
  /// En dessous : navigation basse (téléphone portrait).
  static const double rail = 800;

  /// Au-dessus : rail étendu avec libellés à droite des icônes.
  static const double extendedRail = 1200;

  static const double compact = 600;
  static const double expanded = 1000;
}

/// Tailles récurrentes.
abstract final class AppSizes {
  /// Cible tactile minimale.
  static const double minTarget = 44;

  /// Proportion des affiches (2:3).
  static const double posterAspect = 2 / 3;

  /// Proportion des visuels larges (16:9).
  static const double backdropAspect = 16 / 9;
}
