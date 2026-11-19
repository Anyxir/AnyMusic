import 'package:anymusic/core/theme/app_colors.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';

/// Apparence du fond de l'application.
enum AnymusicAppearance {
  /// Charbon `#101114` — défaut.
  standard,

  /// Noir pur `#000000` — écrans OLED, pixels réellement éteints.
  oled,
}

/// Famille typographique embarquée — Inter variable, licence OFL
/// (`assets/fonts/Inter-Variable.ttf`), défaut Liner (E-05). Source unique
/// du nom de famille côté Dart : le bloc `fonts:` du `pubspec.yaml` doit
/// déclarer la même chaîne (garde croisée par `theme_test.dart`, signature
/// TTF incluse — une déclaration cassée retomberait en silence sur la police
/// système).
const String anymusicFontFamily = 'Inter';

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
/// Police : [anymusicFontFamily] (Inter variable, fichier embarqué,
/// licence OFL) — neutre, lisible, identique hors-ligne sur Windows et
/// Android.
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

  // Corps et titres en blanc (#FFFFFF, E-02 text-primary) et jamais en noir
  // pur : un champ de texte hérite de `bodyColor`, un
  // `apply(bodyColor: neutral00)` peignait #000000 sur fond sombre (fix
  // réglages/texte noir).
  final baseTextTheme = ThemeData.dark().textTheme.apply(
    bodyColor: AppColors.neutral97,
    displayColor: AppColors.neutral97,
  );
  final textTheme = baseTextTheme.copyWith(
    bodyLarge: baseTextTheme.bodyLarge?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    bodyMedium: baseTextTheme.bodyMedium?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    bodySmall: baseTextTheme.bodySmall?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    displayLarge: baseTextTheme.displayLarge?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    displayMedium: baseTextTheme.displayMedium?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    displaySmall: baseTextTheme.displaySmall?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    headlineLarge: baseTextTheme.headlineLarge?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    headlineMedium: baseTextTheme.headlineMedium?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    headlineSmall: baseTextTheme.headlineSmall?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    labelLarge: baseTextTheme.labelLarge?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    labelMedium: baseTextTheme.labelMedium?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    labelSmall: baseTextTheme.labelSmall?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    titleLarge: baseTextTheme.titleLarge?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    titleMedium: baseTextTheme.titleMedium?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
    titleSmall: baseTextTheme.titleSmall?.copyWith(
      fontFamily: anymusicFontFamily,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.backgroundDeep,
    textTheme: textTheme,
    fontFamily: anymusicFontFamily,
    extensions: [tokens, LinerTokens.dark],
  );
}
