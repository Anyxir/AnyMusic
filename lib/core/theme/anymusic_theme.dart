import 'package:anymusic/core/theme/app_colors.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// Apparence du fond de l'application.
enum AnymusicAppearance {
  /// Charbon `#101114` — défaut.
  standard,

  /// Noir pur `#000000` — écrans OLED, pixels réellement éteints.
  oled,
}

/// Thème « Liquid Glass » : sombre, or doux, verre fumé.
///
/// Le `ColorScheme` est écrit à la main, rôle par rôle — jamais
/// `ColorScheme.fromSeed`, dont les rôles non surchargés resteraient dérivés
/// d'une graine que personne n'a choisie ; ici les rôles non déclarés
/// retombent sur le rôle le plus proche fourni.
///
/// Seule [AnymusicAppearance] change : le fond. Toute la matière (verre, or,
/// motion) est la même d'une apparence à l'autre, portée par les jetons.
///
/// Police : **Quicksand** (fichier embarqué, licence OFL) — arrondie, lisible,
/// moderne, identique hors-ligne sur Windows et Android.
ThemeData buildAnymusicTheme(AnymusicAppearance appearance) {
  final backgroundDeep = switch (appearance) {
    AnymusicAppearance.standard => AppColors.neutral18,
    AnymusicAppearance.oled => AppColors.neutral00,
  };
  final tokens = AnymusicTokens.forBackground(backgroundDeep);

  final scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: tokens.goldAccent,
    onPrimary: tokens.backgroundDeep,
    secondary: tokens.champagneAccent,
    onSecondary: tokens.backgroundDeep,
    surface: tokens.backgroundDeep,
    onSurface: tokens.textPrimary,
    surfaceContainerHighest: tokens.surfaceSmoked,
    onSurfaceVariant: tokens.textSecondary,
    outline: tokens.hairlineBorder,
    outlineVariant: tokens.hairlineBorder,
    error: tokens.errorColor,
    onError: tokens.backgroundDeep,
  );

  // Corps et titres en clair (#F4F5F7) et jamais en noir pur : un champ de
  // texte hérite de `bodyColor`, un `apply(bodyColor: neutral00)` peignait
  // #000000 sur fond charbon (fix réglages/texte noir).
  final baseTextTheme = ThemeData.dark().textTheme.apply(
    bodyColor: AppColors.neutral97,
    displayColor: AppColors.neutral97,
  );
  final textTheme = baseTextTheme.copyWith(
    bodyLarge: baseTextTheme.bodyLarge?.copyWith(fontFamily: 'Quicksand'),
    bodyMedium: baseTextTheme.bodyMedium?.copyWith(fontFamily: 'Quicksand'),
    bodySmall: baseTextTheme.bodySmall?.copyWith(fontFamily: 'Quicksand'),
    displayLarge: baseTextTheme.displayLarge?.copyWith(fontFamily: 'Quicksand'),
    displayMedium: baseTextTheme.displayMedium?.copyWith(
      fontFamily: 'Quicksand',
    ),
    displaySmall: baseTextTheme.displaySmall?.copyWith(fontFamily: 'Quicksand'),
    headlineLarge: baseTextTheme.headlineLarge?.copyWith(
      fontFamily: 'Quicksand',
    ),
    headlineMedium: baseTextTheme.headlineMedium?.copyWith(
      fontFamily: 'Quicksand',
    ),
    headlineSmall: baseTextTheme.headlineSmall?.copyWith(
      fontFamily: 'Quicksand',
    ),
    labelLarge: baseTextTheme.labelLarge?.copyWith(fontFamily: 'Quicksand'),
    labelMedium: baseTextTheme.labelMedium?.copyWith(fontFamily: 'Quicksand'),
    labelSmall: baseTextTheme.labelSmall?.copyWith(fontFamily: 'Quicksand'),
    titleLarge: baseTextTheme.titleLarge?.copyWith(fontFamily: 'Quicksand'),
    titleMedium: baseTextTheme.titleMedium?.copyWith(fontFamily: 'Quicksand'),
    titleSmall: baseTextTheme.titleSmall?.copyWith(fontFamily: 'Quicksand'),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.backgroundDeep,
    textTheme: textTheme,
    fontFamily: 'Quicksand',
    extensions: [tokens],
  );
}
