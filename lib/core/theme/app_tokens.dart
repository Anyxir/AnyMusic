import 'dart:ui' show lerpDouble;

import 'package:anymusic/core/theme/app_colors.dart';
import 'package:flutter/material.dart';

/// Jetons sémantiques (tier 2) du design system « Liquid Glass » sombre/doré.
///
/// Un slot par rôle d'affichage : les widgets lisent [AnymusicTokens.of] et ne
/// voient jamais un primitif [AppColors] — retoucher la palette reste un diff
/// de `lib/core/theme/`, jamais un `Color(0x…)` glissé dans un écran.
@immutable
class AnymusicTokens extends ThemeExtension<AnymusicTokens> {
  const AnymusicTokens({
    required this.backgroundDeep,
    required this.surfaceGlass,
    required this.surfaceSmoked,
    required this.goldAccent,
    required this.champagneAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.errorColor,
    required this.hairlineBorder,
    required this.blurSigma,
    required this.radiusSm,
    required this.radiusMd,
    required this.radiusLg,
    required this.spaceXs,
    required this.spaceSm,
    required this.spaceMd,
    required this.spaceLg,
    required this.spaceXl,
    required this.size40,
    required this.size44,
    required this.size56,
    required this.progressBarHeight,
    required this.iconAction,
    required this.durationFast,
    required this.durationBase,
  });

  /// Jetons Liquid Glass posés sur le fond [backgroundDeep].
  ///
  /// Toutes les valeurs figées du design system (échelle d'espacement, rayons,
  /// flou, motion) sont concentrées ici : un seul endroit à diffuser.
  factory AnymusicTokens.forBackground(Color backgroundDeep) => AnymusicTokens(
    backgroundDeep: backgroundDeep,
    surfaceGlass: AppColors.white08,
    surfaceSmoked: AppColors.slate70,
    goldAccent: AppColors.accent79,
    champagneAccent: AppColors.accent89,
    textPrimary: AppColors.neutral97,
    textSecondary: AppColors.neutral80,
    errorColor: AppColors.danger68,
    hairlineBorder: AppColors.white12,
    blurSigma: 10,
    radiusSm: 8,
    radiusMd: 14,
    radiusLg: 22,
    spaceXs: 4,
    spaceSm: 8,
    spaceMd: 16,
    spaceLg: 24,
    spaceXl: 32,
    size40: 40,
    size44: 44,
    size56: 56,
    progressBarHeight: 6,
    iconAction: 20,
    durationFast: const Duration(milliseconds: 150),
    durationBase: const Duration(milliseconds: 250),
  );

  /// Lit les jetons du thème courant.
  ///
  /// Assertion si le thème a été construit sans eux — jamais `?? fallback` :
  /// un fallback livrerait en silence un thème qu'aucun test n'a vérifié.
  static AnymusicTokens of(BuildContext context) {
    final tokens = Theme.of(context).extension<AnymusicTokens>();
    assert(
      tokens != null,
      'AnymusicTokens.absent — construisez le thème avec buildAnymusicTheme().',
    );
    return tokens!;
  }

  /// Fond profond : charbon (`standard`) ou noir pur (`oled`).
  final Color backgroundDeep;

  /// Voile de verre translucide posé sur le flou (cartes, barres).
  final Color surfaceGlass;

  /// Surface fumée translucide (panneaux, feutrages).
  final Color surfaceSmoked;

  /// Or doux : accent principal (actions primaires, sélection).
  final Color goldAccent;

  /// Champagne : accent secondaire (badges, reliefs discrets).
  final Color champagneAccent;

  /// Texte principal — blanc cassé, contraste AA sur les deux fonds.
  final Color textPrimary;

  /// Texte secondaire — gris clair, métadonnées et libellés discrets.
  final Color textSecondary;

  /// Erreur — rouge accessible et **distinct de l'or** (contraste ≥ 4.5:1).
  final Color errorColor;

  /// Filet (hairline) des bordures et séparateurs.
  final Color hairlineBorder;

  /// Sigma du flou `ImageFilter.blur` — borné à 12 : jamais plein écran.
  final double blurSigma;

  /// Rayon des petites cibles (boutons, puces).
  final double radiusSm;

  /// Rayon des cartes et panneaux.
  final double radiusMd;

  /// Rayon des feuilles et surfaces hero.
  final double radiusLg;

  /// Espacement le plus serré (icône ↔ libellé).
  final double spaceXs;

  /// Espacement intra-groupe.
  final double spaceSm;

  /// Espacement inter-composants.
  final double spaceMd;

  /// Espacement de section.
  final double spaceLg;

  /// Espacement de page / respiration externe.
  final double spaceXl;

  /// 40 px logiques — vignette d'une rangée dense (rangée AnyMusic E-16).
  final double size40;

  /// 44 px logiques — cible interactive minimale (spec §10 : cibles ≥ 44 px).
  final double size44;

  /// 56 px logiques — pochette d'une tuile morceau (spec §5 : pochette 56).
  final double size56;

  /// 6 px logiques — hauteur mesurée de la barre de progression du bouton
  /// de téléchargement (`LinearProgressIndicator.minHeight`, spec §6) :
  /// fina mais lisible, jamais une constante locale d'écran.
  final double progressBarHeight;

  /// 20 px logiques — taille mesurée de l'icône des actions compactes
  /// inline (bouton de téléchargement, badge « Téléchargé ») : plus petite
  /// qu'une icône de barre (24), alignée sur le texte d'action.
  final double iconAction;

  /// Micro-interactions : pression, hover, bascule d'état (150 ms).
  final Duration durationFast;

  /// Transitions de surface : entrées de panneau, changements d'écran (250 ms).
  final Duration durationBase;

  @override
  AnymusicTokens copyWith({
    Color? backgroundDeep,
    Color? surfaceGlass,
    Color? surfaceSmoked,
    Color? goldAccent,
    Color? champagneAccent,
    Color? textPrimary,
    Color? textSecondary,
    Color? errorColor,
    Color? hairlineBorder,
    double? blurSigma,
    double? radiusSm,
    double? radiusMd,
    double? radiusLg,
    double? spaceXs,
    double? spaceSm,
    double? spaceMd,
    double? spaceLg,
    double? spaceXl,
    double? size40,
    double? size44,
    double? size56,
    double? progressBarHeight,
    double? iconAction,
    Duration? durationFast,
    Duration? durationBase,
  }) {
    return AnymusicTokens(
      backgroundDeep: backgroundDeep ?? this.backgroundDeep,
      surfaceGlass: surfaceGlass ?? this.surfaceGlass,
      surfaceSmoked: surfaceSmoked ?? this.surfaceSmoked,
      goldAccent: goldAccent ?? this.goldAccent,
      champagneAccent: champagneAccent ?? this.champagneAccent,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      errorColor: errorColor ?? this.errorColor,
      hairlineBorder: hairlineBorder ?? this.hairlineBorder,
      blurSigma: blurSigma ?? this.blurSigma,
      radiusSm: radiusSm ?? this.radiusSm,
      radiusMd: radiusMd ?? this.radiusMd,
      radiusLg: radiusLg ?? this.radiusLg,
      spaceXs: spaceXs ?? this.spaceXs,
      spaceSm: spaceSm ?? this.spaceSm,
      spaceMd: spaceMd ?? this.spaceMd,
      spaceLg: spaceLg ?? this.spaceLg,
      spaceXl: spaceXl ?? this.spaceXl,
      size40: size40 ?? this.size40,
      size44: size44 ?? this.size44,
      size56: size56 ?? this.size56,
      progressBarHeight: progressBarHeight ?? this.progressBarHeight,
      iconAction: iconAction ?? this.iconAction,
      durationFast: durationFast ?? this.durationFast,
      durationBase: durationBase ?? this.durationBase,
    );
  }

  /// Interpole chaque champ : une couleur ou une durée oubliée ici figerait son
  /// slot à jamais — la pourriture classique du design system.
  @override
  AnymusicTokens lerp(covariant AnymusicTokens? other, double t) {
    if (other == null) {
      return this;
    }
    return AnymusicTokens(
      backgroundDeep: Color.lerp(backgroundDeep, other.backgroundDeep, t)!,
      surfaceGlass: Color.lerp(surfaceGlass, other.surfaceGlass, t)!,
      surfaceSmoked: Color.lerp(surfaceSmoked, other.surfaceSmoked, t)!,
      goldAccent: Color.lerp(goldAccent, other.goldAccent, t)!,
      champagneAccent: Color.lerp(champagneAccent, other.champagneAccent, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      errorColor: Color.lerp(errorColor, other.errorColor, t)!,
      hairlineBorder: Color.lerp(hairlineBorder, other.hairlineBorder, t)!,
      blurSigma: lerpDouble(blurSigma, other.blurSigma, t)!,
      radiusSm: lerpDouble(radiusSm, other.radiusSm, t)!,
      radiusMd: lerpDouble(radiusMd, other.radiusMd, t)!,
      radiusLg: lerpDouble(radiusLg, other.radiusLg, t)!,
      spaceXs: lerpDouble(spaceXs, other.spaceXs, t)!,
      spaceSm: lerpDouble(spaceSm, other.spaceSm, t)!,
      spaceMd: lerpDouble(spaceMd, other.spaceMd, t)!,
      spaceLg: lerpDouble(spaceLg, other.spaceLg, t)!,
      spaceXl: lerpDouble(spaceXl, other.spaceXl, t)!,
      size40: lerpDouble(size40, other.size40, t)!,
      size44: lerpDouble(size44, other.size44, t)!,
      size56: lerpDouble(size56, other.size56, t)!,
      progressBarHeight: lerpDouble(
        progressBarHeight,
        other.progressBarHeight,
        t,
      )!,
      iconAction: lerpDouble(iconAction, other.iconAction, t)!,
      // Pas de Duration.lerp en Dart : interpolation linéaire explicite.
      durationFast: durationFast + (other.durationFast - durationFast) * t,
      durationBase: durationBase + (other.durationBase - durationBase) * t,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnymusicTokens &&
          runtimeType == other.runtimeType &&
          backgroundDeep == other.backgroundDeep &&
          surfaceGlass == other.surfaceGlass &&
          surfaceSmoked == other.surfaceSmoked &&
          goldAccent == other.goldAccent &&
          champagneAccent == other.champagneAccent &&
          textPrimary == other.textPrimary &&
          textSecondary == other.textSecondary &&
          errorColor == other.errorColor &&
          hairlineBorder == other.hairlineBorder &&
          blurSigma == other.blurSigma &&
          radiusSm == other.radiusSm &&
          radiusMd == other.radiusMd &&
          radiusLg == other.radiusLg &&
          spaceXs == other.spaceXs &&
          spaceSm == other.spaceSm &&
          spaceMd == other.spaceMd &&
          spaceLg == other.spaceLg &&
          spaceXl == other.spaceXl &&
          size40 == other.size40 &&
          size44 == other.size44 &&
          size56 == other.size56 &&
          progressBarHeight == other.progressBarHeight &&
          iconAction == other.iconAction &&
          durationFast == other.durationFast &&
          durationBase == other.durationBase;

  @override
  int get hashCode => Object.hashAll(<Object>[
    backgroundDeep,
    surfaceGlass,
    surfaceSmoked,
    goldAccent,
    champagneAccent,
    textPrimary,
    textSecondary,
    errorColor,
    hairlineBorder,
    blurSigma,
    radiusSm,
    radiusMd,
    radiusLg,
    spaceXs,
    spaceSm,
    spaceMd,
    spaceLg,
    spaceXl,
    size40,
    size44,
    size56,
    progressBarHeight,
    iconAction,
    durationFast,
    durationBase,
  ]);
}
