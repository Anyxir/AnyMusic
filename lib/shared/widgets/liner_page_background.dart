/// Fond de page Liner (design refonte 2026-11-16, approche A) : un
/// `AnimatedContainer` décoratif, neutre (`AnymusicBackground`) si aucune
/// pochette n'est fournie, sinon teinté par la couleur dominante de la
/// pochette via `coverColorProvider`.
///
/// - `IgnorePointer` + `ExcludeSemantics` : décoratif, n'intercepte jamais un
///   geste, n'est jamais annoncé.
/// - Durée d'animation : 400 ms `easeOutCubic` ; `Duration.zero` sous
///   `MediaQuery.disableAnimationsOf`.
/// - Pas de couleur littérale : tokens via `context.linerTokens`.
/// - Repli si extraction échoue : `lerp(bgCanvas, accentPrimary, 0.4)`.
library;

import 'package:anymusic/core/backdrop/cover_palette.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/shared/widgets/anymusic_background.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Fond de page Liner : dégradé teinté par la pochette de la page courante.
class LinerPageBackground extends ConsumerWidget {
  /// Crée un fond de page teinté par [coverUrl] si fournie.
  const LinerPageBackground({super.key, this.coverUrl});

  /// URL de la pochette dont la couleur dominante teinte le fond.
  final String? coverUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.linerTokens;
    final reduce = MediaQuery.disableAnimationsOf(context);

    if (coverUrl == null || coverUrl!.isEmpty) {
      return IgnorePointer(
        child: ExcludeSemantics(
          child: AnymusicBackground(logoAssetPath: AppLogo.assetName),
        ),
      );
    }

    final AsyncValue<Color?> colorAsync = ref.watch(coverColorProvider(coverUrl!));
    final Color tint = colorAsync.value ??
        Color.lerp(tokens.bgCanvas, tokens.accentPrimary, 0.4)!;

    // Halo Liner : la teinte dérivée de la couverture est AU SOMMET (derrière
    // l'en-tête), fondu vers canvas pur en bas — trois stops, jamais de bande
    // vive au milieu.
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedContainer(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.45, 1.0],
              colors: [
                Color.lerp(tokens.bgCanvas, tint, 0.70)!,
                Color.lerp(tokens.bgCanvas, tint, 0.20)!,
                tokens.bgCanvas,
              ],
            ),
          ),
        ),
      ),
    );
  }
}