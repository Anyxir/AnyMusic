/// Primitifs de couleur (tier 1) du design system « Liquid Glass ».
///
/// Refonte 2026-12 : valeurs alignées sur le noir et or d'AnyAnime
/// (`design_tokens.dart`) ; les noms historiques restent pour les appelants.
///
/// Chaque primitif est nommé par sa **mesure** — luminance OKLab ×100 pour les
/// opaques, alpha en % pour les translucides — jamais par rang (`grey700`),
/// apparence (`darkGrey`) ni marque (`brandGold`) : un nom de mesure laisse de
/// la place pour glisser une teinte et ne ment pas quand l'apparence change.
///
/// C'est le seul fichier du projet autorisé à porter un littéral `Color(0x…)`.
library;

import 'dart:ui' show Color;

/// Pool de primitifs partagé par tous les jetons sémantiques.
abstract final class AppColors {
  /// `#0A0A0A` — noir de surface (E-02 `bg-surface` AnyMusic). Fond de
  /// l'apparence `standard` : nom historique conservé, mesure revoir plus haut.
  static const neutral18 = Color(0xFF0A0A0B);

  /// `#000000` — noir pur (L 0). Fond de l'apparence `oled` = `bg-canvas`
  /// AnyMusic (E-02), pixels éteints.
  static const neutral00 = Color(0xFF000000);

  /// `#FFFFFF` — blanc pur. Texte principal (E-02 `text-primary`), ~20:1.
  static const neutral97 = Color(0xFFF5F2EC);

  /// `#FFFFFF` à 70 % — texte secondaire (E-02 `text-secondary` #ffffffb3).
  static const neutral80 = Color(0xFFB9B5AD);

  /// `#FF4D4D` — rouge AnyMusic (E-02 `accent-primary` sombre). Accent unique.
  static const accent79 = Color(0xFFE6B04A);

  /// `#FF8A8A` — rouge éclairci (E-02 `accent-secondary`). Accent secondaire.
  static const accent89 = Color(0xFFF6CD6B);

  /// `#FF5252` — rouge d'erreur (L 0.68, C 0.21, h 26°), explicitement
  /// distinct de l'or par la teinte : 5.9:1 sur le charbon, 6.6:1 sur l'OLED.
  static const danger68 = Color(0xFFFF6B6B);

  /// `#FFFFFF` à 8 % d'alpha — voile de verre translucide.
  static const white08 = Color(0x1CF5F2EC);

  /// `#FFFFFF` à 12 % d'alpha — filet (hairline) des bordures.
  static const white12 = Color(0x26F5F2EC);

  /// `#1A1D22` à 70 % d'alpha — surface fumée translucide.
  static const slate70 = Color(0xB31A1A1D);
}
