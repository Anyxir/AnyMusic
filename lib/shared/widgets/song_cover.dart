/// Pochette de morceau (spec refonte §5, tâche 5) — vignette réseau
/// décodée à la taille réellement affichée.
///
/// Réglages imposés :
/// - copie locale d'un morceau téléchargé, sinon réseau ([coverImage]),
///   avec `cacheWidth = taille × devicePixelRatio` : une
///   vignette ne décode jamais les pixels sources Plein écran (spec §10) ;
/// - `errorBuilder` et [SongCover.url] absente → pochette de repli
///   honnête : dégradé des jetons + note dorée — jamaais une case blanche
///   de décodage raté, jamais de verre (lignes de listes interdites de
///   verre, spec §4) ;
/// - `loadingBuilder` discret : un voile fumé pendant le chargement, sans
///   aucune roue de chargement animée ;
/// - sémantique : sans [SongCover.title] la pochette est **décorative**
///   ([ExcludeSemantics], tuile qui annonce déjà « Lire X de Y ») ; avec un
///   titre, libellé « Pochette de X » (lecteur complet, spec §10).
///
/// Aucune valeur de style hors `lib/core/theme/` : tailles par paramètre
/// (défaut jeton), couleurs et rayon via [AnymusicTokens.of].
library;

import 'dart:math' as math;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:anymusic/shared/icons/app_icon.dart';

/// Pochette de [title] (nom affiché dans le libellé de sémantique),
/// chargée depuis [url] ; `null` → repli immédiat.
class SongCover extends StatelessWidget {
  const SongCover({super.key, this.url, this.size, this.title, this.radius});

  /// URL de la pochette ; `null` (source sans pochette) → repli immédiat.
  final String? url;

  /// Côté du carré affiché, en pixels logiques ; `null` → jeton pochette
  /// de tuile ([AnymusicTokens.size56]). Les écrans passent leur taille
  /// (tuile, lecteur complet, mini-lecteur).
  final double? size;

  /// Titre du morceau : présent → la pochette porte la sémantique
  /// « Pochette de X » ; absent → purement décorative.
  final String? title;

  /// Arrondi, `null` → jeton des vignettes. À donner quand le parent découpe
  /// la pochette : le liseré suit la même forme. 0 → sans liseré.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final requested = this.size ?? tokens.size56;
    // Taille infinie (mosaïque, « remplis la cellule ») : la taille réelle
    // vient des contraintes. Sans ça, `cacheWidth` recevait Infinity.
    if (!requested.isFinite) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final side = constraints.biggest.shortestSide;
          return SongCover(
            url: url,
            title: title,
            radius: this.radius,
            size: side.isFinite && side > 0 ? side : tokens.size56,
          );
        },
      );
    }
    final size = requested;
    final dpr = MediaQuery.devicePixelRatioOf(context);

    final radius = BorderRadius.circular(this.radius ?? tokens.radiusSm);
    final cover = DecoratedBox(
      // Liseré neutre : une pochette sombre ne se fond pas dans la page.
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: this.radius == 0
            ? null
            : Border.all(color: const Color(0x1AFFFFFF)),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: size,
          height: size,
          child: (url == null || url!.isEmpty)
              ? _FallbackCover(tokens: tokens, size: size)
              : Image(
                  image: coverImage(
                    url!,
                    cacheWidth: math.max((size * dpr).round(), 1),
                  ),
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  // Chargement discret : un voile fumé à la place du frame,
                  // jamais une roue de chargement.
                  loadingBuilder: (context, child, loadingProgress) =>
                      loadingProgress == null
                      ? child
                      : _FallbackCover(tokens: tokens, size: size),
                  errorBuilder: (context, error, stackTrace) =>
                      _FallbackCover(tokens: tokens, size: size),
                ),
        ),
      ),
    );

    final label = title == null ? null : 'Pochette de $title';
    if (label == null) {
      return ExcludeSemantics(child: cover);
    }
    return Semantics(label: label, child: cover);
  }
}

/// Pochette de repli : dégradé des jetons + note dorée. Opaque, sans verre,
/// sans spinner — la même composition qu'un asset manquant de [AppLogo].
class _FallbackCover extends StatelessWidget {
  const _FallbackCover({required this.tokens, required this.size});

  final AnymusicTokens tokens;
  final double size;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tokens.backgroundDeep, tokens.surfaceSmoked],
        ),
      ),
      child: Center(
        child: AppIcon(
          MingCuteIcons.musicLine,
          color: tokens.goldAccent,
          fontSize: size * 0.45,
        ),
      ),
    );
  }
}
