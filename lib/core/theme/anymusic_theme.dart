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

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.backgroundDeep,
    extensions: [tokens],
  );
}
