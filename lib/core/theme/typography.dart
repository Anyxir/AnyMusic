// Typographie AnyMusic — famille Outfit (variable wght 100–900, licence
// SIL OFL 1.1 dans assets/fonts/Outfit-OFL.txt, intégrée localement :
// aucune dépendance réseau, rendu identique Windows / Android).
//
// Outfit est une géométrique aux formes rondes et nettes. Elle porte la
// hiérarchie par la graisse : Black (900) pour les titres héros et les
// grands titres d'écran, Bold (700) pour les titres secondaires, sections
// et boutons ; le corps reste en Regular pour la lecture.
//
// Police VARIABLE : `fontWeight` seul ne pilote pas l'axe wght sur
// toutes les plateformes. Chaque style porte donc aussi la variation
// explicite (voir [_font]).

import 'package:flutter/material.dart';

import 'package:anymusic/core/theme/design_tokens.dart';

const String kFontFamily = 'Outfit';

TextStyle _font({
  required double size,
  required FontWeight weight,
  required double height,
  double letterSpacing = 0,
  Color color = AppPalette.textPrimary,
}) {
  return TextStyle(
    fontFamily: kFontFamily,
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: letterSpacing,
    color: color,
    fontVariations: [FontVariation.weight(weight.value.toDouble())],
  );
}

/// Échelle typographique nommée (rôles, pas tailles).
abstract final class AppText {
  /// Titre héro (bannière d'accueil, fiche).
  static final display = _font(
    size: 40,
    weight: FontWeight.w900,
    height: 1.05,
    letterSpacing: -0.6,
  );

  /// Grand titre d'écran.
  static final h1 = _font(
    size: 30,
    weight: FontWeight.w900,
    height: 1.12,
    letterSpacing: -0.3,
  );

  /// Titre secondaire (fiche sur téléphone, dialogues).
  static final h2 = _font(
    size: 23,
    weight: FontWeight.w700,
    height: 1.2,
    letterSpacing: -0.2,
  );

  /// Titre de bloc.
  static final h3 = _font(
    size: 19,
    weight: FontWeight.w700,
    height: 1.25,
    letterSpacing: -0.2,
  );

  /// Titre de section (rangées de l'accueil, groupes).
  static final section = _font(
    size: 17,
    weight: FontWeight.w700,
    height: 1.3,
    letterSpacing: -0.1,
  );

  /// Titre de carte / ligne.
  static final cardTitle = _font(
    size: 14,
    weight: FontWeight.w600,
    height: 1.3,
  );

  /// Corps de texte (synopsis, descriptions longues).
  static final body = _font(
    size: 15,
    weight: FontWeight.w400,
    height: 1.55,
    color: AppPalette.textSecondary,
  );

  /// Corps fort (texte principal d'une ligne).
  static final bodyStrong = _font(
    size: 15,
    weight: FontWeight.w500,
    height: 1.45,
  );

  /// Texte secondaire.
  static final secondary = _font(
    size: 13,
    weight: FontWeight.w400,
    height: 1.4,
    color: AppPalette.textSecondary,
  );

  /// Métadonnées (statut, nombre d'épisodes, dates).
  static final meta = _font(
    size: 12,
    weight: FontWeight.w500,
    height: 1.35,
    letterSpacing: 0.1,
    color: AppPalette.textMuted,
  );

  /// Libellé (chips, champs).
  static final label = _font(
    size: 13,
    weight: FontWeight.w600,
    height: 1.2,
    letterSpacing: 0.1,
  );

  /// Surtitre en capitales (eyebrow) — à utiliser avec parcimonie.
  static final overline = _font(
    size: 11,
    weight: FontWeight.w800,
    height: 1.2,
    letterSpacing: 1.4,
    color: AppPalette.gold,
  );

  /// Navigation (onglets, rail).
  static final nav = _font(
    size: 12,
    weight: FontWeight.w700,
    height: 1.2,
    letterSpacing: 0.1,
  );

  /// Boutons.
  static final button = _font(
    size: 15,
    weight: FontWeight.w700,
    height: 1.2,
    letterSpacing: 0.1,
  );

  /// Légendes.
  static final caption = _font(
    size: 11,
    weight: FontWeight.w500,
    height: 1.3,
    letterSpacing: 0.2,
    color: AppPalette.textMuted,
  );
}

/// TextTheme Material dérivé de l'échelle : les widgets Material qui
/// lisent le thème (dialogues, champs, boutons) héritent de la même voix.
TextTheme appTextTheme() {
  return TextTheme(
    displayLarge: AppText.display.copyWith(fontSize: 52),
    displayMedium: AppText.display,
    displaySmall: AppText.h1.copyWith(fontSize: 34),
    headlineLarge: AppText.h1,
    headlineMedium: AppText.h2.copyWith(fontSize: 26),
    headlineSmall: AppText.h2,
    titleLarge: AppText.h3,
    titleMedium: AppText.section,
    titleSmall: AppText.cardTitle,
    bodyLarge: AppText.body.copyWith(color: AppPalette.textPrimary),
    bodyMedium: AppText.secondary.copyWith(
      fontSize: 14,
      color: AppPalette.textPrimary,
    ),
    bodySmall: AppText.secondary,
    labelLarge: AppText.button,
    labelMedium: AppText.label,
    labelSmall: AppText.caption,
  );
}
