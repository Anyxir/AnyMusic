/// Primitifs de couleur (tier 1) du design system « Liquid Glass ».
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
  /// `#101114` — charbon profond (L OKLab 0.18). Fond de l'apparence
  /// `standard` : non nul, assez profond pour faire vibrer l'or.
  static const neutral18 = Color(0xFF101114);

  /// `#000000` — noir pur (L 0). Fond de l'apparence `oled`, pixels éteints.
  static const neutral00 = Color(0xFF000000);

  /// `#F4F5F7` — blanc cassé (L 0.97). Texte principal : ~17:1 sur le charbon.
  static const neutral97 = Color(0xFFF4F5F7);

  /// `#B9BDC6` — gris clair (L 0.80). Texte secondaire, ~9:1 sur le charbon.
  static const neutral80 = Color(0xFFB9BDC6);

  /// `#D9B36C` — or doux (L 0.79, C 0.10, h 83°). Accent principal.
  static const accent79 = Color(0xFFD9B36C);

  /// `#EAD9B0` — champagne (L 0.89, C 0.06, h 92°). Accent secondaire.
  static const accent89 = Color(0xFFEAD9B0);

  /// `#FF5252` — rouge d'erreur (L 0.68, C 0.21, h 26°), explicitement
  /// distinct de l'or par la teinte : 5.9:1 sur le charbon, 6.6:1 sur l'OLED.
  static const danger68 = Color(0xFFFF5252);

  /// `#FFFFFF` à 8 % d'alpha — voile de verre translucide.
  static const white08 = Color(0x14FFFFFF);

  /// `#FFFFFF` à 12 % d'alpha — filet (hairline) des bordures.
  static const white12 = Color(0x1FFFFFFF);

  /// `#1A1D22` à 70 % d'alpha — surface fumée translucide.
  static const slate70 = Color(0xB31A1D22);
}
