import 'package:anymusic/core/theme/app_colors.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Thème de verre (Liquid Glass) sombre/doré d'AnyMusic, tâche 1 du plan
/// « refonte Liquid Glass » 2026-10-20 (spec §4).
///
/// Construit **uniquement** à partir des primitifs de [AppColors] — aucune
/// couleur nouvelle, aucun littéral `Color(0x…)` ici : le verre reprend le
/// voile translucide [AppColors.white08] et le glow rouge [AppColors.accent79].
///
/// ## Signatures vérifiées dans la source du package (v1.14.0)
/// (`%LOCALAPPDATA%\Pub\Cache\hosted\pub.dev\liquid_glass_widgets-1.14.0\lib`,
/// lecture imposée par le plan avant tout usage de la doc) :
///
/// - `LiquidGlassWidgets.initialize({bool enablePerformanceMonitor = true,
///   GlassWarmUpMode warmUpMode = GlassWarmUpMode.auto})` — async, I/O disque
///   des shaders, à `await` dans `main()` (le harnais de test ne l'appelle pas).
/// - `LiquidGlassWidgets.wrap({required Widget child, GlassThemeData? theme,
///   bool respectSystemAccessibility = true, bool adaptiveQuality = false,
///   GlassAdaptiveScopeConfig? adaptiveConfig,
///   Brightness? Function(BuildContext)? brightnessResolver})`.
/// - `GlassThemeData({GlassThemeVariant light = GlassThemeVariant.light,
///   GlassThemeVariant dark = GlassThemeVariant.dark,
///   GlassInteractionSettings interaction, Brightness? brightness})` —
///   **pas de paramètres plats `blur`/`thickness`/`quality`** (écarts au
///   brief, voir plus bas) : la matière vit dans les [GlassThemeVariant].
/// - `GlassThemeVariant({GlassThemeSettings? settings, GlassQuality? quality,
///   GlassGlowColors? glowColors, double? borderRadius})`.
/// - `GlassThemeSettings` (override partiel, tout champ optionnel) :
///   `glassColor`, `thickness`, `blur`, `lightAngle`, `lightIntensity`,
///   `ambientStrength`, `refractiveIndex`, `saturation`,
///   `chromaticAberration`, … — un champ `null` (« ne pas surcharger ») laisse
///   la valeur par défaut du **widget** : il ne faut donc figer ici que les
///   valeurs du design, jamais écraser un défaut de package.
/// - `GlassQuality { standard, premium, minimal }` — `minimal` n'exécute
///   **aucun shader** (BackdropFilter seul, extension `usesAnyShader`) ;
///   c'est la qualité imposée au harnais de test.
/// - `GlassGlowColors({Color? primary, Color? secondary, Color? success,
///   Color? warning, Color? danger, Color? info, double glowBlurRadius = 4.0,
///   double glowSpreadRadius = 0, double glowOpacity = 1})`.
///
/// ## Écarts consignés avec le brief (adaptés à la vraie API)
///
/// - Le brief parlait d'un `GlassThemeData` paramétré « flou 14, épaisseur 28,
///   qualité standard » à plat : la vraie API les porte dans un
///   [GlassThemeVariant] (ou via `GlassThemeData.simple`, non utilisé ici
///   parce qu'il fige la qualité `null` côté widget — nous voulons la fixer).
/// - `GlassQuality.standard` utilise le shader **léger** (fichier
///   `lightweight_glass.frag`) ; `minimal` est le mode zéro shader réservé
///   au harnais de test. Windows/Linux sont de toute façon plafonnés
///   « standard » statiquement par le package (pas de preload premium).
/// - `success`/`warning`/`info` du glow restent `null` : la palette du design
///   system ne porte pas de vert/orange/bleu, et toute couleur ajoutée ici
///   serait un `Color(0x…)` hors `app_colors.dart`.
/// - `brightness` n'est pas figé : la cascade du package (override → Cupertino
///   → `ThemeMode` via `brightnessResolver: Theme.maybeBrightnessOf` →
///   système) suffit — le thème Material est sombre, donc la variante sombre
///   est sélectionnée ; la variante claire reprend la même matière.
GlassThemeData buildAnymusicGlassTheme({
  GlassQuality quality = GlassQuality.standard,
}) {
  return GlassThemeData(
    light: _anymusicGlassVariant(quality),
    dark: _anymusicGlassVariant(quality),
  );
}

/// Variante de verre sombre/doré : identique pour les deux luminosités —
/// AnyMusic n'existe qu'en sombre (fond charbon/noir, texte or/blanc cassé),
/// le thème Material ne propose jamais de variante claire.
GlassThemeVariant _anymusicGlassVariant(GlassQuality quality) {
  return GlassThemeVariant(
    settings: const GlassThemeSettings(
      // E-34 : `backdrop-filter: blur(20px) saturate(160%)` — la signature
      // `apple-glass-*` du rapport remplace le flou 14 du brief initial.
      blur: 20,
      thickness: 28,
      // Voile de verre translucide du design system (jeton tier 1).
      glassColor: AppColors.white08,
      // Lumière en haut à gauche (≈ 135°, modèle iOS 26 du package).
      lightAngle: 2.356,
      // Verre sombre : spécularité discrète, ambiant presque nul.
      lightIntensity: 0.7,
      ambientStrength: 0,
      // Doit rester faible : pas d'effet prisme criard sur du texte.
      refractiveIndex: 1.2,
      // saturate(160%) du rapport E-34.
      saturation: 1.6,
      chromaticAberration: 0.01,
    ),
    quality: quality,
    glowColors: const GlassGlowColors(
      // Glow rouge : accent principal (sélection, retours interactifs).
      primary: AppColors.accent79,
      // Champagne : accent secondaire (badges, reliefs discrets) — rouge
      // éclairci E-02.
      secondary: AppColors.accent89,
      // Rouge d'erreur, distinct de l'or par la teinte (spec §4).
      danger: AppColors.danger68,
    ),
  );
}
