/// Bandeau d'échec de la feature playlists (Phase D, tâche 5 — relecture :
/// « `state.failure` publié mais jamais rendu » ; tâche 6 : délégué au
/// composant partagé [FailureBanner] pour l'homogénéité entre écrans).
///
/// Le contrôleur publie le dernier échec typé (CRUD, entrées, lecture) ;
/// sans rendu, une suppression ou un réordonnancement qui échoue serait
/// silencieux. Ce bandeau est la contrepartie obligée de cette publication :
/// message lisible depuis la table commune [playlistErrorMessage] (jamais de
/// texte fabriqué ici), icône **et** texte (jamais la couleur seule), jetons
/// du design system seuls.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/features/playlists/presentation/playlist_messages.dart';
import 'package:anymusic/shared/widgets/failure_banner.dart';
import 'package:flutter/material.dart';

/// Échec [failure] rendu au-dessus du contenu des écrans playlists.
///
/// Composant passif : aucun bouton inventé (une nouvelle tentative n'a de
/// sens que là où l'utilisateur peut réellement la déclencher).
class PlaylistFailureBanner extends StatelessWidget {
  const PlaylistFailureBanner({super.key, required this.failure});

  /// Dernier échec typé publié par le contrôleur playlists.
  final Failure failure;

  @override
  Widget build(BuildContext context) => FailureBanner(
    key: const Key('playlists-failure'),
    message: playlistErrorMessage(failure),
    messageKey: const Key('playlists-failure-message'),
  );
}
