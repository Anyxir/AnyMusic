import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// Jetons Liner (rapport §2.1-2.5) — design tokens exacts pour le thème Liner.
///
/// Structure en deux couches :
/// - Primitifs (tier 1) : valeurs brutes (couleurs, nombres) — ce fichier.
/// - Sémantiques (tier 2) : slots par rôle (ex: `surfaceGlass`) — `AnymusicTokens` existant.
///
/// Ce fichier expose **deux** thèmes complets : `LinerTokens.light` et `LinerTokens.dark`,
/// chacun implémentant `ThemeExtension<LinerTokens>` pour injection via `ThemeData.extensions`.
@immutable
class LinerTokens extends ThemeExtension<LinerTokens> {
  const LinerTokens({
    // Couleurs
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgPrimary,
    required this.bgElevated,
    required this.bgPanel,
    required this.bgOverlay,
    required this.bgGlass,
    required this.borderToolboxDivider,
    required this.borderPrimary,
    required this.borderSecondary,
    required this.borderTertiary,
    required this.borderWhiteAlpha14,
    required this.borderWhiteAlpha33,
    required this.scrimBlack15,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accentPrimary,
    required this.accentSecondary,
    required this.accentTertiary,
    required this.accentWarning,
    required this.btnPrimaryBg,
    required this.btnPrimaryText,

    // Survol du bouton « fermer » (rapport §3.3, E-10)
    required this.windowCloseHover,

    // Rayons
    required this.radiusXs,
    required this.radiusSm,
    required this.radius9,
    required this.radius10,
    required this.radiusMd,
    required this.radiusLg,
    required this.radiusXl,
    required this.radius20,
    required this.radiusFull,

    // Espacements
    required this.spaceUnit,
    required this.spaceXs,
    required this.spaceSm,
    required this.spaceMd,
    required this.spaceLg,
    required this.spaceXl,

    // Blur
    required this.blurXs,
    required this.blurSm,
    required this.blurMd,
    required this.blurLg,
    required this.blurXl,
    required this.blur2xl,

    // Durées
    required this.durationFast,
    required this.durationDefault,
    required this.durationBase,
    required this.durationSlow,

    // Easing
    required this.easeDefault,
    required this.easeExpoOut,

    // Typographie
    required this.fontDefault,
    required this.fontHeading,
    required this.fontLyrics,
    required this.fontMono,

    // Tailles texte
    required this.textSizeXs,
    required this.textSizeSm,
    required this.textSizeBase,
    required this.textSizeMd,
    required this.textSizeLg,
    required this.textSizeXl,
    required this.textSize2xl,
    required this.textSize3xl,
    required this.textSizeFallbackCover,

    // Poids
    required this.weightRegular,
    required this.weightMedium,
    required this.weightSemiBold,
    required this.weightBold,

    // Hauteurs composants
    required this.heightXs,
    required this.heightSm,
    required this.heightMd,
    required this.heightLg,
    required this.heightXl,
    required this.height2xl,
    required this.height3xl,

    // Gaps
    required this.gapXs,
    required this.gapSm,
    required this.gapMd,
    required this.gapLg,
    required this.gapXl,
    required this.gap2xl,
    required this.gap3xl,

    // Tailles cibles (Material specs)
    required this.size44,
    required this.size56,
  });

  // =========================================================================
  // Thème CLAIR (rapport E-01)
  // =========================================================================
  static const LinerTokens light = LinerTokens(
    // Couleurs thème clair
    bgCanvas: Color(0xFFE4E4E7),
    bgSurface: Color(0xFFFFFFFF),
    bgPrimary: Color(0xFFF5F5F7),
    bgElevated: Color(0xFFE6E6EB),
    bgPanel: Color(0xFFDEDEE3),
    bgOverlay: Color(0xF5F5F5F7),
    bgGlass: Color(0x8CFFFFFF),
    borderToolboxDivider: Color(0x1A000000),
    borderPrimary: Color(0xFFE4E4E7),
    borderSecondary: Color(0xFFD4D4D8),
    borderTertiary: Color(0xFFA1A1AA),
    borderWhiteAlpha14: Color(0x0F000000),
    borderWhiteAlpha33: Color(0x24000000),
    scrimBlack15: Color(0x26000000),
    textPrimary: Color(0xFF18181B),
    textSecondary: Color(0xA6000000),
    textTertiary: Color(0x73000000),
    accentPrimary: Color(0xFFFF3B3B),
    accentSecondary: Color(0xFFFF5C5C),
    accentTertiary: Color(0xFFFF7D7D),
    accentWarning: Color(0xFFD97706),
    btnPrimaryBg: Color(0xFF18181B),
    btnPrimaryText: Color(0xFFFFFFFF),
    windowCloseHover: Color(0xFFE81123),

    // Rayons
    radiusXs: 4,
    radiusSm: 8,
    radius9: 9,
    radius10: 10,
    radiusMd: 12,
    radiusLg: 14,
    radiusXl: 16,
    radius20: 20,
    radiusFull: 9999,

    // Espacements
    spaceUnit: 4,
    spaceXs: 4,
    spaceSm: 8,
    spaceMd: 16,
    spaceLg: 24,
    spaceXl: 32,

    // Blur
    blurXs: 4,
    blurSm: 12,
    blurMd: 16,
    blurLg: 24,
    blurXl: 40,
    blur2xl: 64,

    // Durées
    durationFast: Duration(milliseconds: 100),
    durationDefault: Duration(milliseconds: 150),
    durationBase: Duration(milliseconds: 200),
    durationSlow: Duration(milliseconds: 300),

    // Easing
    easeDefault: Cubic(0.4, 0, 0.2, 1),
    easeExpoOut: Cubic(0.22, 1, 0.36, 1),

    // Typographie
    fontDefault: 'Inter',
    fontHeading: 'RobotoFlex',
    fontLyrics: 'Montserrat',
    fontMono: 'GeistMono',

    // Tailles texte
    textSizeXs: 11,
    textSizeSm: 12,
    textSizeBase: 13,
    textSizeMd: 14,
    textSizeLg: 15,
    textSizeXl: 16,
    textSize2xl: 18,
    textSize3xl: 30,
    textSizeFallbackCover: 56,

    // Poids
    weightRegular: FontWeight.w400,
    weightMedium: FontWeight.w500,
    weightSemiBold: FontWeight.w600,
    weightBold: FontWeight.w700,

    // Hauteurs composants
    heightXs: 26,
    heightSm: 28,
    heightMd: 32,
    heightLg: 36,
    heightXl: 44,
    height2xl: 48,
    height3xl: 52,

    // Gaps
    gapXs: 4,
    gapSm: 6,
    gapMd: 8,
    gapLg: 10,
    gapXl: 12,
    gap2xl: 14,
    gap3xl: 16,

    // Tailles cibles (Material specs)
    size44: 44,
    size56: 56,
  );

  // =========================================================================
  // Thème SOMBRE (rapport E-02)
  // =========================================================================
  static const LinerTokens dark = LinerTokens(
    // Couleurs thème sombre
    bgCanvas: Color(0xFF000000),
    bgSurface: Color(0xFF0A0A0A),
    bgPrimary: Color(0xFF0A0A0A),
    bgElevated: Color(0xFF141414),
    bgPanel: Color(0xFF1A1A1A),
    bgOverlay: Color(0xF50A0A0A),
    bgGlass: Color(0x33464646),
    borderToolboxDivider: Color(0x1AFFFFFF),
    borderPrimary: Color(0xFF1A1A1A),
    borderSecondary: Color(0xFF1D1F23),
    borderTertiary: Color(0xFF1E2024),
    borderWhiteAlpha14: Color(0x14FFFFFF),
    borderWhiteAlpha33: Color(0x33FFFFFF),
    scrimBlack15: Color(0x26000000),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xB3FFFFFF),
    textTertiary: Color(0x73FFFFFF),
    accentPrimary: Color(0xFFFF4D4D),
    accentSecondary: Color(0xFFFF8A8A),
    accentTertiary: Color(0xFFFF9B9B),
    accentWarning: Color(0xFFFFDE9E),
    btnPrimaryBg: Color(0xFFD9D9DD),
    btnPrimaryText: Color(0xFF000000),
    windowCloseHover: Color(0xFFE81123),

    // Rayons (identiques)
    radiusXs: 4,
    radiusSm: 8,
    radius9: 9,
    radius10: 10,
    radiusMd: 12,
    radiusLg: 14,
    radiusXl: 16,
    radius20: 20,
    radiusFull: 9999,

    // Espacements (identiques)
    spaceUnit: 4,
    spaceXs: 4,
    spaceSm: 8,
    spaceMd: 16,
    spaceLg: 24,
    spaceXl: 32,

    // Blur (identiques)
    blurXs: 4,
    blurSm: 12,
    blurMd: 16,
    blurLg: 24,
    blurXl: 40,
    blur2xl: 64,

    // Durées (identiques)
    durationFast: Duration(milliseconds: 100),
    durationDefault: Duration(milliseconds: 150),
    durationBase: Duration(milliseconds: 200),
    durationSlow: Duration(milliseconds: 300),

    // Easing (identiques)
    easeDefault: Cubic(0.4, 0, 0.2, 1),
    easeExpoOut: Cubic(0.22, 1, 0.36, 1),

    // Typographie (identiques)
    fontDefault: 'Inter',
    fontHeading: 'RobotoFlex',
    fontLyrics: 'Montserrat',
    fontMono: 'GeistMono',

    // Tailles texte (identiques)
    textSizeXs: 11,
    textSizeSm: 12,
    textSizeBase: 13,
    textSizeMd: 14,
    textSizeLg: 15,
    textSizeXl: 16,
    textSize2xl: 18,
    textSize3xl: 30,
    textSizeFallbackCover: 56,

    // Poids (identiques)
    weightRegular: FontWeight.w400,
    weightMedium: FontWeight.w500,
    weightSemiBold: FontWeight.w600,
    weightBold: FontWeight.w700,

    // Hauteurs composants (identiques)
    heightXs: 26,
    heightSm: 28,
    heightMd: 32,
    heightLg: 36,
    heightXl: 44,
    height2xl: 48,
    height3xl: 52,

    // Gaps (identiques)
    gapXs: 4,
    gapSm: 6,
    gapMd: 8,
    gapLg: 10,
    gapXl: 12,
    gap2xl: 14,
    gap3xl: 16,

    // Tailles cibles (identiques)
    size44: 44,
    size56: 56,
  );

  // =========================================================================
  // Champs
  // =========================================================================

  // Couleurs
  final Color bgCanvas;
  final Color bgSurface;
  final Color bgPrimary;
  final Color bgElevated;
  final Color bgPanel;
  final Color bgOverlay;
  final Color bgGlass;
  final Color borderToolboxDivider;
  final Color borderPrimary;
  final Color borderSecondary;
  final Color borderTertiary;
  final Color borderWhiteAlpha14;
  final Color borderWhiteAlpha33;

  /// Voile de backdrop des dialogues (E-18 : `bg-black/15`).
  final Color scrimBlack15;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accentPrimary;
  final Color accentSecondary;
  final Color accentTertiary;
  final Color accentWarning;
  final Color btnPrimaryBg;
  final Color btnPrimaryText;

  /// Survol du bouton « fermer » (rapport §3.3) — rouge système Liner.
  final Color windowCloseHover;

  // Rayons
  final double radiusXs;
  final double radiusSm;
  final double radius9;
  final double radius10;
  final double radiusMd;
  final double radiusLg;
  final double radiusXl;
  final double radius20;
  final double radiusFull;

  // Espacements
  final double spaceUnit;
  final double spaceXs;
  final double spaceSm;
  final double spaceMd;
  final double spaceLg;
  final double spaceXl;

  // Blur
  final double blurXs;
  final double blurSm;
  final double blurMd;
  final double blurLg;
  final double blurXl;
  final double blur2xl;

  // Durées
  final Duration durationFast;
  final Duration durationDefault;
  final Duration durationBase;
  final Duration durationSlow;

  // Easing
  final Cubic easeDefault;
  final Cubic easeExpoOut;

  // Typographie
  final String fontDefault;
  final String fontHeading;
  final String fontLyrics;
  final String fontMono;

  // Tailles texte
  final double textSizeXs;
  final double textSizeSm;
  final double textSizeBase;
  final double textSizeMd;
  final double textSizeLg;
  final double textSizeXl;
  final double textSize2xl;
  final double textSize3xl;
  final double textSizeFallbackCover;

  // Poids
  final FontWeight weightRegular;
  final FontWeight weightMedium;
  final FontWeight weightSemiBold;
  final FontWeight weightBold;

  // Hauteurs composants
  final double heightXs;
  final double heightSm;
  final double heightMd;
  final double heightLg;
  final double heightXl;
  final double height2xl;
  final double height3xl;

  // Gaps
  final double gapXs;
  final double gapSm;
  final double gapMd;
  final double gapLg;
  final double gapXl;
  final double gap2xl;
  final double gap3xl;

  // Tailles cibles (Material specs)
  final double size44;
  final double size56;

  // =========================================================================
  // ThemeExtension
  // =========================================================================

  @override
  LinerTokens copyWith({
    Color? bgCanvas,
    Color? bgSurface,
    Color? bgPrimary,
    Color? bgElevated,
    Color? bgPanel,
    Color? bgOverlay,
    Color? bgGlass,
    Color? borderToolboxDivider,
    Color? borderPrimary,
    Color? borderSecondary,
    Color? borderTertiary,
    Color? borderWhiteAlpha14,
    Color? borderWhiteAlpha33,
    Color? scrimBlack15,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accentPrimary,
    Color? accentSecondary,
    Color? accentTertiary,
    Color? accentWarning,
    Color? btnPrimaryBg,
    Color? btnPrimaryText,
    Color? windowCloseHover,
    double? radiusXs,
    double? radiusSm,
    double? radius9,
    double? radius10,
    double? radiusMd,
    double? radiusLg,
    double? radiusXl,
    double? radius20,
    double? radiusFull,
    double? spaceUnit,
    double? spaceXs,
    double? spaceSm,
    double? spaceMd,
    double? spaceLg,
    double? spaceXl,
    double? blurXs,
    double? blurSm,
    double? blurMd,
    double? blurLg,
    double? blurXl,
    double? blur2xl,
    Duration? durationFast,
    Duration? durationDefault,
    Duration? durationBase,
    Duration? durationSlow,
    Cubic? easeDefault,
    Cubic? easeExpoOut,
    String? fontDefault,
    String? fontHeading,
    String? fontLyrics,
    String? fontMono,
    double? textSizeXs,
    double? textSizeSm,
    double? textSizeBase,
    double? textSizeMd,
    double? textSizeLg,
    double? textSizeXl,
    double? textSize2xl,
    double? textSize3xl,
    double? textSizeFallbackCover,
    FontWeight? weightRegular,
    FontWeight? weightMedium,
    FontWeight? weightSemiBold,
    FontWeight? weightBold,
    double? heightXs,
    double? heightSm,
    double? heightMd,
    double? heightLg,
    double? heightXl,
    double? height2xl,
    double? height3xl,
    double? gapXs,
    double? gapSm,
    double? gapMd,
    double? gapLg,
    double? gapXl,
    double? gap2xl,
    double? gap3xl,
    double? size44,
    double? size56,
  }) {
    return LinerTokens(
      bgCanvas: bgCanvas ?? this.bgCanvas,
      bgSurface: bgSurface ?? this.bgSurface,
      bgPrimary: bgPrimary ?? this.bgPrimary,
      bgElevated: bgElevated ?? this.bgElevated,
      bgPanel: bgPanel ?? this.bgPanel,
      bgOverlay: bgOverlay ?? this.bgOverlay,
      bgGlass: bgGlass ?? this.bgGlass,
      borderToolboxDivider: borderToolboxDivider ?? this.borderToolboxDivider,
      borderPrimary: borderPrimary ?? this.borderPrimary,
      borderSecondary: borderSecondary ?? this.borderSecondary,
      borderTertiary: borderTertiary ?? this.borderTertiary,
      borderWhiteAlpha14: borderWhiteAlpha14 ?? this.borderWhiteAlpha14,
      borderWhiteAlpha33: borderWhiteAlpha33 ?? this.borderWhiteAlpha33,
      scrimBlack15: scrimBlack15 ?? this.scrimBlack15,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentSecondary: accentSecondary ?? this.accentSecondary,
      accentTertiary: accentTertiary ?? this.accentTertiary,
      accentWarning: accentWarning ?? this.accentWarning,
      btnPrimaryBg: btnPrimaryBg ?? this.btnPrimaryBg,
      btnPrimaryText: btnPrimaryText ?? this.btnPrimaryText,
      windowCloseHover: windowCloseHover ?? this.windowCloseHover,
      radiusXs: radiusXs ?? this.radiusXs,
      radiusSm: radiusSm ?? this.radiusSm,
      radius9: radius9 ?? this.radius9,
      radius10: radius10 ?? this.radius10,
      radiusMd: radiusMd ?? this.radiusMd,
      radiusLg: radiusLg ?? this.radiusLg,
      radiusXl: radiusXl ?? this.radiusXl,
      radius20: radius20 ?? this.radius20,
      radiusFull: radiusFull ?? this.radiusFull,
      spaceUnit: spaceUnit ?? this.spaceUnit,
      spaceXs: spaceXs ?? this.spaceXs,
      spaceSm: spaceSm ?? this.spaceSm,
      spaceMd: spaceMd ?? this.spaceMd,
      spaceLg: spaceLg ?? this.spaceLg,
      spaceXl: spaceXl ?? this.spaceXl,
      blurXs: blurXs ?? this.blurXs,
      blurSm: blurSm ?? this.blurSm,
      blurMd: blurMd ?? this.blurMd,
      blurLg: blurLg ?? this.blurLg,
      blurXl: blurXl ?? this.blurXl,
      blur2xl: blur2xl ?? this.blur2xl,
      durationFast: durationFast ?? this.durationFast,
      durationDefault: durationDefault ?? this.durationDefault,
      durationBase: durationBase ?? this.durationBase,
      durationSlow: durationSlow ?? this.durationSlow,
      easeDefault: easeDefault ?? this.easeDefault,
      easeExpoOut: easeExpoOut ?? this.easeExpoOut,
      fontDefault: fontDefault ?? this.fontDefault,
      fontHeading: fontHeading ?? this.fontHeading,
      fontLyrics: fontLyrics ?? this.fontLyrics,
      fontMono: fontMono ?? this.fontMono,
      textSizeXs: textSizeXs ?? this.textSizeXs,
      textSizeSm: textSizeSm ?? this.textSizeSm,
      textSizeBase: textSizeBase ?? this.textSizeBase,
      textSizeMd: textSizeMd ?? this.textSizeMd,
      textSizeLg: textSizeLg ?? this.textSizeLg,
      textSizeXl: textSizeXl ?? this.textSizeXl,
      textSize2xl: textSize2xl ?? this.textSize2xl,
      textSize3xl: textSize3xl ?? this.textSize3xl,
      textSizeFallbackCover:
          textSizeFallbackCover ?? this.textSizeFallbackCover,
      weightRegular: weightRegular ?? this.weightRegular,
      weightMedium: weightMedium ?? this.weightMedium,
      weightSemiBold: weightSemiBold ?? this.weightSemiBold,
      weightBold: weightBold ?? this.weightBold,
      heightXs: heightXs ?? this.heightXs,
      heightSm: heightSm ?? this.heightSm,
      heightMd: heightMd ?? this.heightMd,
      heightLg: heightLg ?? this.heightLg,
      heightXl: heightXl ?? this.heightXl,
      height2xl: height2xl ?? this.height2xl,
      height3xl: height3xl ?? this.height3xl,
      gapXs: gapXs ?? this.gapXs,
      gapSm: gapSm ?? this.gapSm,
      gapMd: gapMd ?? this.gapMd,
      gapLg: gapLg ?? this.gapLg,
      gapXl: gapXl ?? this.gapXl,
      gap2xl: gap2xl ?? this.gap2xl,
      gap3xl: gap3xl ?? this.gap3xl,
      size44: size44 ?? this.size44,
      size56: size56 ?? this.size56,
    );
  }

  @override
  LinerTokens lerp(ThemeExtension<LinerTokens>? other, double t) {
    if (other is! LinerTokens) return this;
    return LinerTokens(
      bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgPrimary: Color.lerp(bgPrimary, other.bgPrimary, t)!,
      bgElevated: Color.lerp(bgElevated, other.bgElevated, t)!,
      bgPanel: Color.lerp(bgPanel, other.bgPanel, t)!,
      bgOverlay: Color.lerp(bgOverlay, other.bgOverlay, t)!,
      bgGlass: Color.lerp(bgGlass, other.bgGlass, t)!,
      borderToolboxDivider: Color.lerp(
        borderToolboxDivider,
        other.borderToolboxDivider,
        t,
      )!,
      borderPrimary: Color.lerp(borderPrimary, other.borderPrimary, t)!,
      borderSecondary: Color.lerp(borderSecondary, other.borderSecondary, t)!,
      borderTertiary: Color.lerp(borderTertiary, other.borderTertiary, t)!,
      borderWhiteAlpha14: Color.lerp(
        borderWhiteAlpha14,
        other.borderWhiteAlpha14,
        t,
      )!,
      borderWhiteAlpha33: Color.lerp(
        borderWhiteAlpha33,
        other.borderWhiteAlpha33,
        t,
      )!,
      scrimBlack15: Color.lerp(scrimBlack15, other.scrimBlack15, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      accentSecondary: Color.lerp(accentSecondary, other.accentSecondary, t)!,
      accentTertiary: Color.lerp(accentTertiary, other.accentTertiary, t)!,
      accentWarning: Color.lerp(accentWarning, other.accentWarning, t)!,
      btnPrimaryBg: Color.lerp(btnPrimaryBg, other.btnPrimaryBg, t)!,
      btnPrimaryText: Color.lerp(btnPrimaryText, other.btnPrimaryText, t)!,
      windowCloseHover: Color.lerp(
        windowCloseHover,
        other.windowCloseHover,
        t,
      )!,
      radiusXs: lerpDouble(radiusXs, other.radiusXs, t)!,
      radiusSm: lerpDouble(radiusSm, other.radiusSm, t)!,
      radius9: lerpDouble(radius9, other.radius9, t)!,
      radius10: lerpDouble(radius10, other.radius10, t)!,
      radiusMd: lerpDouble(radiusMd, other.radiusMd, t)!,
      radiusLg: lerpDouble(radiusLg, other.radiusLg, t)!,
      radiusXl: lerpDouble(radiusXl, other.radiusXl, t)!,
      radius20: lerpDouble(radius20, other.radius20, t)!,
      radiusFull: lerpDouble(radiusFull, other.radiusFull, t)!,
      spaceUnit: lerpDouble(spaceUnit, other.spaceUnit, t)!,
      spaceXs: lerpDouble(spaceXs, other.spaceXs, t)!,
      spaceSm: lerpDouble(spaceSm, other.spaceSm, t)!,
      spaceMd: lerpDouble(spaceMd, other.spaceMd, t)!,
      spaceLg: lerpDouble(spaceLg, other.spaceLg, t)!,
      spaceXl: lerpDouble(spaceXl, other.spaceXl, t)!,
      blurXs: lerpDouble(blurXs, other.blurXs, t)!,
      blurSm: lerpDouble(blurSm, other.blurSm, t)!,
      blurMd: lerpDouble(blurMd, other.blurMd, t)!,
      blurLg: lerpDouble(blurLg, other.blurLg, t)!,
      blurXl: lerpDouble(blurXl, other.blurXl, t)!,
      blur2xl: lerpDouble(blur2xl, other.blur2xl, t)!,
      durationFast: Duration(
        milliseconds:
            (durationFast.inMilliseconds +
                    (other.durationFast.inMilliseconds -
                            durationFast.inMilliseconds) *
                        t)
                .round(),
      ),
      durationDefault: Duration(
        milliseconds:
            (durationDefault.inMilliseconds +
                    (other.durationDefault.inMilliseconds -
                            durationDefault.inMilliseconds) *
                        t)
                .round(),
      ),
      durationBase: Duration(
        milliseconds:
            (durationBase.inMilliseconds +
                    (other.durationBase.inMilliseconds -
                            durationBase.inMilliseconds) *
                        t)
                .round(),
      ),
      durationSlow: Duration(
        milliseconds:
            (durationSlow.inMilliseconds +
                    (other.durationSlow.inMilliseconds -
                            durationSlow.inMilliseconds) *
                        t)
                .round(),
      ),
      // Cubic ne se lerp pas simplement — on garde le départ pour t<0.5, arrivée sinon
      easeDefault: t < 0.5 ? easeDefault : other.easeDefault,
      easeExpoOut: t < 0.5 ? easeExpoOut : other.easeExpoOut,
      fontDefault: t < 0.5 ? fontDefault : other.fontDefault,
      fontHeading: t < 0.5 ? fontHeading : other.fontHeading,
      fontLyrics: t < 0.5 ? fontLyrics : other.fontLyrics,
      fontMono: t < 0.5 ? fontMono : other.fontMono,
      textSizeXs: lerpDouble(textSizeXs, other.textSizeXs, t)!,
      textSizeSm: lerpDouble(textSizeSm, other.textSizeSm, t)!,
      textSizeBase: lerpDouble(textSizeBase, other.textSizeBase, t)!,
      textSizeMd: lerpDouble(textSizeMd, other.textSizeMd, t)!,
      textSizeLg: lerpDouble(textSizeLg, other.textSizeLg, t)!,
      textSizeXl: lerpDouble(textSizeXl, other.textSizeXl, t)!,
      textSize2xl: lerpDouble(textSize2xl, other.textSize2xl, t)!,
      textSize3xl: lerpDouble(textSize3xl, other.textSize3xl, t)!,
      textSizeFallbackCover: lerpDouble(
        textSizeFallbackCover,
        other.textSizeFallbackCover,
        t,
      )!,
      weightRegular: t < 0.5 ? weightRegular : other.weightRegular,
      weightMedium: t < 0.5 ? weightMedium : other.weightMedium,
      weightSemiBold: t < 0.5 ? weightSemiBold : other.weightSemiBold,
      weightBold: t < 0.5 ? weightBold : other.weightBold,
      heightXs: lerpDouble(heightXs, other.heightXs, t)!,
      heightSm: lerpDouble(heightSm, other.heightSm, t)!,
      heightMd: lerpDouble(heightMd, other.heightMd, t)!,
      heightLg: lerpDouble(heightLg, other.heightLg, t)!,
      heightXl: lerpDouble(heightXl, other.heightXl, t)!,
      height2xl: lerpDouble(height2xl, other.height2xl, t)!,
      height3xl: lerpDouble(height3xl, other.height3xl, t)!,
      gapXs: lerpDouble(gapXs, other.gapXs, t)!,
      gapSm: lerpDouble(gapSm, other.gapSm, t)!,
      gapMd: lerpDouble(gapMd, other.gapMd, t)!,
      gapLg: lerpDouble(gapLg, other.gapLg, t)!,
      gapXl: lerpDouble(gapXl, other.gapXl, t)!,
      gap2xl: lerpDouble(gap2xl, other.gap2xl, t)!,
      gap3xl: lerpDouble(gap3xl, other.gap3xl, t)!,
      size44: lerpDouble(size44, other.size44, t)!,
      size56: lerpDouble(size56, other.size56, t)!,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LinerTokens &&
          runtimeType == other.runtimeType &&
          bgCanvas == other.bgCanvas &&
          bgSurface == other.bgSurface &&
          bgPrimary == other.bgPrimary &&
          bgElevated == other.bgElevated &&
          bgPanel == other.bgPanel &&
          bgOverlay == other.bgOverlay &&
          bgGlass == other.bgGlass &&
          borderToolboxDivider == other.borderToolboxDivider &&
          borderPrimary == other.borderPrimary &&
          borderSecondary == other.borderSecondary &&
          borderTertiary == other.borderTertiary &&
          borderWhiteAlpha14 == other.borderWhiteAlpha14 &&
          borderWhiteAlpha33 == other.borderWhiteAlpha33 &&
          scrimBlack15 == other.scrimBlack15 &&
          textPrimary == other.textPrimary &&
          textSecondary == other.textSecondary &&
          textTertiary == other.textTertiary &&
          accentPrimary == other.accentPrimary &&
          accentSecondary == other.accentSecondary &&
          accentTertiary == other.accentTertiary &&
          accentWarning == other.accentWarning &&
          btnPrimaryBg == other.btnPrimaryBg &&
          btnPrimaryText == other.btnPrimaryText &&
          windowCloseHover == other.windowCloseHover &&
          radiusXs == other.radiusXs &&
          radiusSm == other.radiusSm &&
          radius9 == other.radius9 &&
          radius10 == other.radius10 &&
          radiusMd == other.radiusMd &&
          radiusLg == other.radiusLg &&
          radiusXl == other.radiusXl &&
          radius20 == other.radius20 &&
          radiusFull == other.radiusFull &&
          spaceUnit == other.spaceUnit &&
          spaceXs == other.spaceXs &&
          spaceSm == other.spaceSm &&
          spaceMd == other.spaceMd &&
          spaceLg == other.spaceLg &&
          spaceXl == other.spaceXl &&
          blurXs == other.blurXs &&
          blurSm == other.blurSm &&
          blurMd == other.blurMd &&
          blurLg == other.blurLg &&
          blurXl == other.blurXl &&
          blur2xl == other.blur2xl &&
          durationFast == other.durationFast &&
          durationDefault == other.durationDefault &&
          durationBase == other.durationBase &&
          durationSlow == other.durationSlow &&
          easeDefault == other.easeDefault &&
          easeExpoOut == other.easeExpoOut &&
          fontDefault == other.fontDefault &&
          fontHeading == other.fontHeading &&
          fontLyrics == other.fontLyrics &&
          fontMono == other.fontMono &&
          textSizeXs == other.textSizeXs &&
          textSizeSm == other.textSizeSm &&
          textSizeBase == other.textSizeBase &&
          textSizeMd == other.textSizeMd &&
          textSizeLg == other.textSizeLg &&
          textSizeXl == other.textSizeXl &&
          textSize2xl == other.textSize2xl &&
          textSize3xl == other.textSize3xl &&
          textSizeFallbackCover == other.textSizeFallbackCover &&
          weightRegular == other.weightRegular &&
          weightMedium == other.weightMedium &&
          weightSemiBold == other.weightSemiBold &&
          weightBold == other.weightBold &&
          heightXs == other.heightXs &&
          heightSm == other.heightSm &&
          heightMd == other.heightMd &&
          heightLg == other.heightLg &&
          heightXl == other.heightXl &&
          height2xl == other.height2xl &&
          height3xl == other.height3xl &&
          gapXs == other.gapXs &&
          gapSm == other.gapSm &&
          gapMd == other.gapMd &&
          gapLg == other.gapLg &&
          gapXl == other.gapXl &&
          gap2xl == other.gap2xl &&
          gap3xl == other.gap3xl &&
          size44 == other.size44 &&
          size56 == other.size56;

  @override
  int get hashCode => Object.hashAll([
    bgCanvas,
    bgSurface,
    bgPrimary,
    bgElevated,
    bgPanel,
    bgOverlay,
    bgGlass,
    borderToolboxDivider,
    borderPrimary,
    borderSecondary,
    borderTertiary,
    borderWhiteAlpha14,
    borderWhiteAlpha33,
    scrimBlack15,
    textPrimary,
    textSecondary,
    textTertiary,
    accentPrimary,
    accentSecondary,
    accentTertiary,
    accentWarning,
    btnPrimaryBg,
    btnPrimaryText,
    windowCloseHover,
    radiusXs,
    radiusSm,
    radius9,
    radius10,
    radiusMd,
    radiusLg,
    radiusXl,
    radius20,
    radiusFull,
    spaceUnit,
    spaceXs,
    spaceSm,
    spaceMd,
    spaceLg,
    spaceXl,
    blurXs,
    blurSm,
    blurMd,
    blurLg,
    blurXl,
    blur2xl,
    durationFast,
    durationDefault,
    durationBase,
    durationSlow,
    easeDefault,
    easeExpoOut,
    fontDefault,
    fontHeading,
    fontLyrics,
    fontMono,
    textSizeXs,
    textSizeSm,
    textSizeBase,
    textSizeMd,
    textSizeLg,
    textSizeXl,
    textSize2xl,
    textSize3xl,
    textSizeFallbackCover,
    weightRegular,
    weightMedium,
    weightSemiBold,
    weightBold,
    heightXs,
    heightSm,
    heightMd,
    heightLg,
    heightXl,
    height2xl,
    height3xl,
    gapXs,
    gapSm,
    gapMd,
    gapLg,
    gapXl,
    gap2xl,
    gap3xl,
    size44,
    size56,
  ]);
}

/// Accès ergonomique aux tokens depuis le BuildContext.
extension LinerTokensContext on BuildContext {
  LinerTokens get linerTokens => Theme.of(this).extension<LinerTokens>()!;
}
