/// Fond de page d'AnyMusic — refonte noir et or 2026-12.
///
/// Toujours le fond d'ambiance d'AnyAnime ([AmbientBackdrop] : noir d'encre
/// éclairé de halos dorés très doux, ancré sur l'écran). Quand la route
/// affiche une pochette ([coverUrl]), sa teinte dominante ajoute un halo
/// discret en haut de page — la couleur de l'album, jamais une bande vive.
library;

import 'package:anymusic/core/backdrop/cover_palette.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AmPageBackground extends ConsumerWidget {
  const AmPageBackground({super.key, this.coverUrl});

  /// Pochette de la route courante (`null` : ambiance seule).
  final String? coverUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = coverUrl;
    final Color? tint = url == null || url.isEmpty
        ? null
        : ref.watch(coverColorProvider(url)).value;

    return IgnorePointer(
      child: ExcludeSemantics(
        child: AmbientBackdrop(
          child: AnimatedOpacity(
            opacity: tint == null ? 0 : 1,
            duration: AppMotion.of(context, AppMotion.slow),
            curve: AppMotion.enter,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -1.1),
                  radius: 1.25,
                  colors: [
                    (tint ?? AppPalette.gold).withValues(alpha: 0.30),
                    (tint ?? AppPalette.gold).withValues(alpha: 0),
                  ],
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}
