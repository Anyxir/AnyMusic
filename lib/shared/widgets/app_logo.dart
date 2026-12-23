import 'dart:math' as math;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:anymusic/shared/icons/app_icon.dart';

/// Logo AnyMusic (spec §9, tâche 2) — l'asset unique 1254×1254, coins
/// transparents, décodé à la taille réellement affichée.
///
/// Réglages imposés :
/// - `cacheWidth = taille × devicePixelRatio` : on ne décode jamais les
///   pixels sources d'une vignette (spec §10) ;
/// - `semanticLabel: 'AnyMusic'` : le logo est une cible de lecture
///   d'écran nommée ;
/// - clip arrondi au rayon **jeton** [AnymusicTokens.radiusSm], plafonné à
///   un quart de la taille pour que les petits formats ne fassent pas
///   la pastille (`math.min` = calcul dérivé, pas une valeur en dur) ;
/// - repli en `errorBuilder` : icône de note dorée + même sémantique —
///   un asset manquant dégrade l'apparence, jamais un crash.
///
/// Aucune valeur de style hors `lib/core/theme/` : couleurs et rayon via
/// [AnymusicTokens.of], polices via le thème (Fredoka).
class AppLogo extends StatelessWidget {
  /// Chemin d'asset du logo — la source d'identité d'AnyMusic, déclarée
  /// dans `pubspec.yaml`.
  static const String assetName = 'assets/images/logo.png';

  /// Tailles d'identité exposées par la spec (en-tête, rail, splash) ;
  /// `size` reste libre pour tout autre contexte. Agrandies d'environ un
  /// tiers le 2026-10-24 avec le nouveau logo (test contractuel des
  /// valeurs dans `app_logo_test.dart`).
  static const double sizeInline = 32;
  static const double sizeRail = 36;
  static const double sizeTile = 64;
  static const double sizeSplash = 168;

  /// Pixels sources de l'asset (`assets/images/logo.png`, 1254×1254) :
  /// décoder plus grand que la source chercherait du sur-échantillonnage
  /// pour rien (plafond du `build` ci-dessous).
  static const int sourcePixels = 1254;

  /// Largeur de décodage de la vignette : `size × ratio` plafonnée **aux
  /// pixels sources de l'asset** — au-delà, sur-échantillonner ne peut pas
  /// ajouter de détail (1254 px de source) et triple la mémoire du cache
  /// pour un même visuel. Statique et testée : la formule est un contrat
  /// (spec §10, `cacheWidth` adapté à la taille affichée).
  static int decodeWidthFor({required double size, required double ratio}) =>
      math.min((size * ratio).round(), sourcePixels);

  const AppLogo({super.key, this.size = sizeInline, this.asset});

  /// Côté du carré affiché, en pixels logiques.
  final double size;

  /// Chemin d'asset à charger (test du repli) ; par défaut l'asset réel.
  final String? asset;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    // Calé sur le ratio de l'écran, plafonné aux pixels sources de l'asset :
    // au-delà des 1254 px sources, sur-échantillonner ne sert qu'à la mémoire
    // du cache, jamais au détail ([decodeWidthFor] : contrat testé).
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final decodeWidth = decodeWidthFor(size: size, ratio: ratio);

    return ClipRRect(
      borderRadius: BorderRadius.circular(math.min(tokens.radiusSm, size / 4)),
      // Shrink-wrap indispensable : dans un parent à contraintes serrées
      // (home plein écran, slots d'en-tête), `Image.asset(width:…) serait
      // synchronisé au viewport — le facteur 1 centre ET restreint la
      // boîte du logo à son vrai carré (clampé si le slot est plus petit).
      child: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: Semantics(
          label: 'AnyMusic',
          child: Image.asset(
            asset ?? assetName,
            width: size,
            height: size,
            fit: BoxFit.contain,
            cacheWidth: decodeWidth,
            filterQuality: FilterQuality.medium,
            // Repli doré cohérent avec les états vides (spec §4) : la note
            // sur le fond profond, jamais une case blanche de décodage raté.
            errorBuilder: (context, error, stackTrace) {
              return DecoratedBox(
                decoration: BoxDecoration(color: tokens.backgroundDeep),
                child: Center(
                  child: AppIcon(
                    MingCuteIcons.musicLine,
                    color: tokens.goldAccent,
                    fontSize: size * 0.6,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
