/// Fond de page d'AnyMusic : le fond vivant « Lucid » ([LucidBackdrop]).
///
/// Il est monté une fois à la racine de l'app, derrière toutes les routes :
/// le mouvement ne s'interrompt donc pas en changeant de page. Les écrans
/// restent transparents : un second fond démarrerait noir, le temps de
/// charger sa pochette.
library;

import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/shared/widgets/lucid_backdrop.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AmPageBackground extends ConsumerWidget {
  const AmPageBackground({
    super.key,
    this.coverUrl,
    this.ambientUrl,
  });

  /// Pochette de la route courante.
  final String? coverUrl;

  /// Pochette du morceau en cours.
  final String? ambientUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = LucidAppearanceScope.of(context);
    final page = _nonEmpty(coverUrl);
    final track = _nonEmpty(ambientUrl);
    final url = switch (look.imageSource) {
      LucidImageSource.track => track ?? page,
      LucidImageSource.page => page ?? track,
    };
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LucidBackdrop(
          image: url == null
              ? null
              : coverImage(url, cacheWidth: 256),
          appearance: look,
          animate: ref.watch(ambientMotionProvider),
        ),
      ),
    );
  }

  static String? _nonEmpty(String? s) => s == null || s.isEmpty ? null : s;
}
