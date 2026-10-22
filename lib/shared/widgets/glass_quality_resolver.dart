/// Résolution de la qualité de verre pour les **overlays** (tâche 7,
/// refonte Liquid Glass 2026-10-20).
///
/// `GlassDialog.show` du package a un défaut de paramètre **non null**
/// (`GlassQuality.standard`, vérifié dans la source v1.14.0
/// `lib/widgets/overlays/glass_dialog.dart`) : appelé sans `quality:`, il
/// fixe une qualité **au niveau widget** qui court-circuite le thème (niveau
/// 4 de la cascade `GlassThemeHelpers.resolveQuality`). S'appuyer sur ce
/// défaut forcerait le shader léger partout — y compris dans le harnais de
/// test en `GlassQuality.minimal` (zéro shader imposé, plan T1).
///
/// Cette aide lit donc la qualité **du thème de verre courant** — la même
/// source que toute la cascade — et l'explicite à l'appel :
///
/// - production : `buildAnymusicGlassTheme()` → `standard` ;
/// - harnais de test : `buildAnymusicGlassTheme(quality: minimal)` → `minimal`
///   (aucun shader).
///
/// Sans thème de verre (variante sans `quality`), repli `standard` : le défaut
/// documenté du package, jamais une invention hors `lib/core/theme/`.
library;

import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Qualité de verre résolue depuis le thème courant de [context].
GlassQuality anymusicGlassQualityOf(BuildContext context) =>
    GlassThemeData.of(context).qualityFor(context) ?? GlassQuality.standard;
