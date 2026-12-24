import 'package:anymusic/core/theme/app_colors.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:flutter/material.dart';

/// Apparence du fond de l'application.
enum AnymusicAppearance {
  /// Noir d'encre `#0A0A0B` — défaut (identique à AnyAnime).
  standard,

  /// Noir pur `#000000` — écrans OLED, pixels réellement éteints.
  oled,
}

/// Famille typographique embarquée — Outfit variable, licence OFL
/// (`assets/fonts/Outfit-Variable.ttf`), la même qu'AnyAnime. Source unique
/// du nom de famille côté Dart : le bloc `fonts:` du `pubspec.yaml` doit
/// déclarer la même chaîne.
const String anymusicFontFamily = kFontFamily;

/// Schéma Material dérivé des jetons noir et or (repris d'AnyAnime).
const ColorScheme _baseScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: AppPalette.gold,
  onPrimary: AppPalette.textOnGold,
  primaryContainer: AppPalette.goldSubtle,
  onPrimaryContainer: AppPalette.goldBright,
  secondary: AppPalette.goldBright,
  onSecondary: AppPalette.textOnGold,
  secondaryContainer: AppPalette.surfaceHigh,
  onSecondaryContainer: AppPalette.textPrimary,
  tertiary: AppPalette.info,
  onTertiary: AppPalette.bg,
  error: AppPalette.error,
  onError: AppPalette.bg,
  errorContainer: Color(0x33FF6B6B),
  onErrorContainer: AppPalette.error,
  surface: AppPalette.bg,
  onSurface: AppPalette.textPrimary,
  onSurfaceVariant: AppPalette.textSecondary,
  surfaceDim: AppPalette.bg,
  surfaceBright: AppPalette.surfaceHighest,
  surfaceContainerLowest: AppPalette.bg,
  surfaceContainerLow: AppPalette.surface,
  surfaceContainer: AppPalette.surfaceElevated,
  surfaceContainerHigh: AppPalette.surfaceHigh,
  surfaceContainerHighest: AppPalette.surfaceHighest,
  outline: AppPalette.outline,
  outlineVariant: AppPalette.divider,
  shadow: Colors.black,
  scrim: Colors.black,
  inverseSurface: AppPalette.textPrimary,
  onInverseSurface: AppPalette.bg,
  inversePrimary: AppPalette.goldDeep,
);

/// Thème « noir et or » d'AnyMusic, aligné sur AnyAnime (refonte 2026-12) :
/// fond d'encre, texte ivoire, or en accent, composants Material habillés
/// (boutons en pilule, champs translucides, dialogues en verre).
///
/// Seule [AnymusicAppearance] change : le fond. Toute la matière (verre, or,
/// motion) est la même d'une apparence à l'autre, portée par les jetons.
ThemeData buildAnymusicTheme(AnymusicAppearance appearance) {
  final backgroundDeep = switch (appearance) {
    AnymusicAppearance.standard => AppColors.neutral18,
    AnymusicAppearance.oled => AppColors.neutral00,
  };
  final tokens = AnymusicTokens.forBackground(backgroundDeep);
  final scheme = _baseScheme.copyWith(
    surface: backgroundDeep,
    surfaceDim: backgroundDeep,
    surfaceContainerLowest: backgroundDeep,
  );
  final text = appTextTheme();
  final inputBorder = OutlineInputBorder(
    borderRadius: AppRadius.brMd,
    borderSide: const BorderSide(color: AppPalette.divider),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    fontFamily: anymusicFontFamily,
    textTheme: text,
    primaryTextTheme: text,
    scaffoldBackgroundColor: backgroundDeep,
    canvasColor: backgroundDeep,
    dividerColor: AppPalette.divider,
    splashFactory: InkSparkle.splashFactory,
    highlightColor: AppPalette.goldFaint,
    hoverColor: const Color(0x0FF5F2EC),
    focusColor: AppPalette.goldSubtle,
    splashColor: AppPalette.goldFaint,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    iconTheme: const IconThemeData(color: AppPalette.textPrimary, size: 22),

    // Transitions de page homogènes (fondu + léger glissement) sur toutes
    // les plateformes, au lieu du zoom Android / glissement iOS mélangés.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
      },
    ),

    appBarTheme: AppBarTheme(
      backgroundColor: AppPalette.bg,
      surfaceTintColor: Colors.transparent,
      foregroundColor: AppPalette.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: AppText.h3,
    ),

    cardTheme: const CardThemeData(
      color: Color(0x14F5F2EC),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadius.brLg,
        side: BorderSide(color: AppGlass.rim),
      ),
    ),

    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xF21A1A1D),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadius.brXl,
        side: BorderSide(color: AppGlass.rim),
      ),
      titleTextStyle: AppText.h3,
      contentTextStyle: AppText.body,
    ),

    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppPalette.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: AppPalette.outline,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
    ),

    popupMenuTheme: PopupMenuThemeData(
      color: AppPalette.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black,
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadius.brLg,
        side: BorderSide(color: AppPalette.divider),
      ),
      textStyle: AppText.bodyStrong,
      labelTextStyle: WidgetStatePropertyAll(AppText.bodyStrong),
    ),

    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppPalette.surfaceHigh,
      contentTextStyle: AppText.bodyStrong,
      actionTextColor: AppPalette.gold,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.brMd),
    ),

    tooltipTheme: TooltipThemeData(
      decoration: const BoxDecoration(
        color: AppPalette.surfaceHighest,
        borderRadius: AppRadius.brSm,
      ),
      textStyle: AppText.caption.copyWith(color: AppPalette.textPrimary),
      waitDuration: const Duration(milliseconds: 500),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0x14F5F2EC),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md + 2,
      ),
      hintStyle: AppText.secondary.copyWith(
        fontSize: 15,
        color: AppPalette.textMuted,
      ),
      labelStyle: AppText.secondary,
      floatingLabelStyle: AppText.label.copyWith(color: AppPalette.gold),
      helperStyle: AppText.meta,
      errorStyle: AppText.meta.copyWith(color: AppPalette.error),
      prefixIconColor: AppPalette.textMuted,
      suffixIconColor: AppPalette.textMuted,
      border: inputBorder,
      enabledBorder: inputBorder,
      focusedBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: AppPalette.gold, width: 1.5),
      ),
      errorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: AppPalette.error),
      ),
      focusedErrorBorder: inputBorder.copyWith(
        borderSide: const BorderSide(color: AppPalette.error, width: 1.5),
      ),
    ),

    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppPalette.gold,
      selectionColor: AppPalette.goldSubtle,
      selectionHandleColor: AppPalette.gold,
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppPalette.gold,
        foregroundColor: AppPalette.textOnGold,
        disabledBackgroundColor: AppPalette.surfaceHigh,
        disabledForegroundColor: AppPalette.textMuted,
        minimumSize: const Size(AppSizes.minTarget, 48),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        textStyle: AppText.button,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.brPill),
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: AppPalette.surfaceHigh,
        foregroundColor: AppPalette.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        minimumSize: const Size(AppSizes.minTarget, 46),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        textStyle: AppText.button,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.brPill),
      ),
    ),

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppPalette.textPrimary,
        side: const BorderSide(color: AppPalette.outline),
        minimumSize: const Size(AppSizes.minTarget, 46),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        textStyle: AppText.button,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.brPill),
      ),
    ),

    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppPalette.gold,
        minimumSize: const Size(AppSizes.minTarget, AppSizes.minTarget),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        textStyle: AppText.button,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.brPill),
      ),
    ),

    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: AppPalette.textPrimary,
        minimumSize: const Size(AppSizes.minTarget, AppSizes.minTarget),
        hoverColor: const Color(0x14F5F2EC),
        highlightColor: AppPalette.goldFaint,
      ),
    ),

    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: AppPalette.gold,
      foregroundColor: AppPalette.textOnGold,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      shape: StadiumBorder(),
    ),

    chipTheme: ChipThemeData(
      backgroundColor: AppPalette.surfaceElevated,
      selectedColor: AppPalette.goldSubtle,
      disabledColor: AppPalette.surface,
      side: const BorderSide(color: AppPalette.divider),
      labelStyle: AppText.label.copyWith(color: AppPalette.textSecondary),
      secondaryLabelStyle: AppText.label.copyWith(color: AppPalette.goldBright),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      shape: const StadiumBorder(),
      checkmarkColor: AppPalette.gold,
    ),

    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppPalette.textOnGold
            : AppPalette.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppPalette.gold
            : AppPalette.surfaceHighest,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),

    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppPalette.gold
            : AppPalette.textMuted,
      ),
    ),

    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppPalette.gold
            : Colors.transparent,
      ),
      checkColor: const WidgetStatePropertyAll(AppPalette.textOnGold),
      side: const BorderSide(color: AppPalette.outline, width: 1.5),
    ),

    listTileTheme: ListTileThemeData(
      iconColor: AppPalette.textSecondary,
      textColor: AppPalette.textPrimary,
      titleTextStyle: AppText.bodyStrong,
      subtitleTextStyle: AppText.secondary,
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      minVerticalPadding: AppSpacing.md,
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.brMd),
    ),

    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppPalette.gold,
      linearTrackColor: AppPalette.surfaceHighest,
      circularTrackColor: Colors.transparent,
      linearMinHeight: 4,
    ),

    sliderTheme: const SliderThemeData(
      activeTrackColor: AppPalette.gold,
      inactiveTrackColor: AppPalette.surfaceHighest,
      thumbColor: AppPalette.gold,
      overlayColor: AppPalette.goldSubtle,
    ),

    dividerTheme: const DividerThemeData(
      color: AppPalette.divider,
      thickness: 1,
      space: 1,
    ),

    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: Colors.transparent,
      elevation: 0,
      minWidth: 88,
      minExtendedWidth: 220,
      groupAlignment: -0.85,
      useIndicator: true,
      indicatorColor: AppPalette.goldSubtle,
      indicatorShape: const RoundedRectangleBorder(
        borderRadius: AppRadius.brMd,
      ),
      selectedIconTheme: const IconThemeData(color: AppPalette.gold, size: 24),
      unselectedIconTheme: const IconThemeData(
        color: AppPalette.textMuted,
        size: 24,
      ),
      selectedLabelTextStyle: AppText.nav.copyWith(
        color: AppPalette.textPrimary,
      ),
      unselectedLabelTextStyle: AppText.nav.copyWith(
        color: AppPalette.textMuted,
      ),
    ),

    // Barre de défilement Lucid : fine, blanc 25 % → 50 % survol → 75 %
    // en glisser.
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.dragged)
            ? const Color(0xBFF5F2EC)
            : states.contains(WidgetState.hovered)
            ? const Color(0x80F5F2EC)
            : const Color(0x40F5F2EC),
      ),
      radius: const Radius.circular(AppRadius.pill),
      thickness: const WidgetStatePropertyAll(6),
    ),

    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: AppPalette.surface,
        foregroundColor: AppPalette.textSecondary,
        selectedBackgroundColor: AppPalette.goldSubtle,
        selectedForegroundColor: AppPalette.goldBright,
        side: const BorderSide(color: AppPalette.divider),
        textStyle: AppText.label,
      ),
    ),
    extensions: [tokens, AmTokens.dark],
  );
}
