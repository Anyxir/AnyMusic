import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';

/// Apparence du thème Liner.
enum LinerThemeMode {
  /// Thème clair forcé.
  light,

  /// Thème sombre forcé.
  dark,

  /// Suit la préférence système (media query `prefers-color-scheme`).
  system,
}

/// Construit le thème Liner complet avec tokens, ColorScheme et typographie.
///
/// Respecte les conventions du projet :
/// - `ThemeExtension<LinerTokens>` injecté via `extensions`
/// - `ColorScheme` écrit rôle par rôle (jamais `fromSeed`)
/// - Typographie : Inter (UI), RobotoFlex (headlines), Montserrat (lyrics), GeistMono (mono)
/// - Police par défaut = Inter (variable, OFL)
ThemeData buildLinerTheme(LinerThemeMode mode) {
  final isDark = switch (mode) {
    LinerThemeMode.light => false,
    LinerThemeMode.dark => true,
    LinerThemeMode.system =>
      false, // La résolution système se fait au niveau MaterialApp
  };

  final tokens = isDark ? LinerTokens.dark : LinerTokens.light;

  // ColorScheme rôle par rôle — jamais fromSeed
  final scheme = ColorScheme(
    brightness: isDark ? Brightness.dark : Brightness.light,
    primary: tokens.accentPrimary,
    onPrimary: tokens.btnPrimaryText,
    secondary: tokens.accentSecondary,
    onSecondary: tokens.btnPrimaryText,
    tertiary: tokens.accentTertiary,
    onTertiary: tokens.btnPrimaryText,
    surface: tokens.bgCanvas,
    onSurface: tokens.textPrimary,
    surfaceContainerHighest: tokens.bgElevated,
    onSurfaceVariant: tokens.textSecondary,
    outline: tokens.borderPrimary,
    outlineVariant: tokens.borderSecondary,
    error: tokens.accentWarning,
    onError: tokens.btnPrimaryText,
    surfaceContainer: tokens.bgSurface,
    surfaceContainerLow: tokens.bgPanel,
    surfaceContainerLowest: tokens.bgOverlay,
    inverseSurface: tokens.textPrimary,
    onInverseSurface: tokens.bgCanvas,
    inversePrimary: tokens.accentPrimary,
    shadow: tokens.borderToolboxDivider,
    scrim: tokens.bgOverlay,
  );

  // Base text theme from Material3 dark/light
  final baseTextTheme = isDark
      ? ThemeData.dark().textTheme
      : ThemeData.light().textTheme;

  // Appliquer les couleurs de texte selon le thème
  final coloredTextTheme = baseTextTheme.apply(
    bodyColor: tokens.textPrimary,
    displayColor: tokens.textPrimary,
  );

  // Assigner les familles par rôle
  final textTheme = coloredTextTheme.copyWith(
    // UI par défaut : Inter
    bodyLarge: coloredTextTheme.bodyLarge?.copyWith(
      fontFamily: tokens.fontDefault,
      fontSize: tokens.textSizeBase,
      fontWeight: tokens.weightRegular,
    ),
    bodyMedium: coloredTextTheme.bodyMedium?.copyWith(
      fontFamily: tokens.fontDefault,
      fontSize: tokens.textSizeSm,
      fontWeight: tokens.weightRegular,
    ),
    bodySmall: coloredTextTheme.bodySmall?.copyWith(
      fontFamily: tokens.fontDefault,
      fontSize: tokens.textSizeXs,
      fontWeight: tokens.weightRegular,
    ),

    // Headlines : RobotoFlex
    displayLarge: coloredTextTheme.displayLarge?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSize3xl,
      fontWeight: tokens.weightSemiBold,
      height: 1.15,
    ),
    displayMedium: coloredTextTheme.displayMedium?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSize2xl,
      fontWeight: tokens.weightSemiBold,
      height: 1.15,
    ),
    displaySmall: coloredTextTheme.displaySmall?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSizeXl,
      fontWeight: tokens.weightSemiBold,
      height: 1.15,
    ),
    headlineLarge: coloredTextTheme.headlineLarge?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSize3xl,
      fontWeight: tokens.weightSemiBold,
      height: 1.15,
    ),
    headlineMedium: coloredTextTheme.headlineMedium?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSize2xl,
      fontWeight: tokens.weightSemiBold,
      height: 1.15,
    ),
    headlineSmall: coloredTextTheme.headlineSmall?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSizeXl,
      fontWeight: tokens.weightSemiBold,
      height: 1.15,
    ),

    // Titles : RobotoFlex (fallback heading)
    titleLarge: coloredTextTheme.titleLarge?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSizeLg,
      fontWeight: tokens.weightSemiBold,
    ),
    titleMedium: coloredTextTheme.titleMedium?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSizeMd,
      fontWeight: tokens.weightMedium,
    ),
    titleSmall: coloredTextTheme.titleSmall?.copyWith(
      fontFamily: tokens.fontHeading,
      fontSize: tokens.textSizeSm,
      fontWeight: tokens.weightMedium,
    ),

    // Labels : Inter (UI par défaut)
    labelLarge: coloredTextTheme.labelLarge?.copyWith(
      fontFamily: tokens.fontDefault,
      fontSize: tokens.textSizeBase,
      fontWeight: tokens.weightMedium,
    ),
    labelMedium: coloredTextTheme.labelMedium?.copyWith(
      fontFamily: tokens.fontDefault,
      fontSize: tokens.textSizeSm,
      fontWeight: tokens.weightMedium,
    ),
    labelSmall: coloredTextTheme.labelSmall?.copyWith(
      fontFamily: tokens.fontDefault,
      fontSize: tokens.textSizeXs,
      fontWeight: tokens.weightMedium,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: isDark ? Brightness.dark : Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.bgCanvas,
    textTheme: textTheme,
    fontFamily: tokens.fontDefault,
    extensions: [tokens],

    // Configurer les thèmes des composants Material pour utiliser nos tokens
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: tokens.btnPrimaryBg,
        foregroundColor: tokens.btnPrimaryText,
        minimumSize: Size(tokens.size44, tokens.size44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
        ),
        elevation: 0,
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spaceMd,
          vertical: tokens.spaceSm,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: tokens.textPrimary,
        side: BorderSide(color: tokens.borderPrimary, width: 1),
        minimumSize: Size(tokens.size44, tokens.size44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spaceMd,
          vertical: tokens.spaceSm,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: tokens.accentPrimary,
        minimumSize: Size(tokens.size44, tokens.size44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusMd),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spaceMd,
          vertical: tokens.spaceSm,
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tokens.bgSurface,
      contentPadding: EdgeInsets.symmetric(
        horizontal: tokens.spaceMd,
        vertical: tokens.spaceSm,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        borderSide: BorderSide(color: tokens.borderPrimary, width: 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        borderSide: BorderSide(color: tokens.borderPrimary, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        borderSide: BorderSide(color: tokens.accentPrimary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        borderSide: BorderSide(color: tokens.accentWarning, width: 1),
      ),
      labelStyle: TextStyle(
        color: tokens.textSecondary,
        fontFamily: tokens.fontDefault,
        fontSize: tokens.textSizeSm,
      ),
      hintStyle: TextStyle(
        color: tokens.textTertiary,
        fontFamily: tokens.fontDefault,
        fontSize: tokens.textSizeSm,
      ),
    ),
    cardTheme: CardThemeData(
      color: tokens.bgSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        side: BorderSide(color: tokens.borderPrimary, width: 1),
      ),
      margin: EdgeInsets.zero,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.bgSurface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.radius20),
        side: BorderSide(color: tokens.borderPrimary, width: 1),
      ),
      titleTextStyle: TextStyle(
        color: tokens.textPrimary,
        fontFamily: tokens.fontHeading,
        fontSize: tokens.textSizeLg,
        fontWeight: tokens.weightSemiBold,
      ),
      contentTextStyle: TextStyle(
        color: tokens.textSecondary,
        fontFamily: tokens.fontDefault,
        fontSize: tokens.textSizeBase,
      ),
    ),
    dividerTheme: DividerThemeData(
      color: tokens.borderPrimary,
      thickness: 1,
      space: tokens.spaceMd,
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        border: Border.all(color: tokens.borderPrimary, width: 1),
      ),
      textStyle: TextStyle(
        color: tokens.textPrimary,
        fontFamily: tokens.fontDefault,
        fontSize: tokens.textSizeSm,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spaceMd,
        vertical: tokens.spaceXs,
      ),
      preferBelow: true,
      verticalOffset: tokens.spaceSm,
    ),
  );
}
