/// Bandeau d'échec partagé (Phase D, tâche 6 — homogénéité des états).
///
/// Les revues T5 puis T6 ont établi la règle : tout échec publié par un
/// contrôleur et susceptible d'accompagner un contenu affiché est **rendu**,
/// jamais silencieux. Ce composant est la contrepartie unique et commune de
/// cette publication — les features (playlists, téléchargements) y passent
/// leur message déjà traduit par leur table dédiée, jamais un texte fabriqué
/// ici.
///
/// Composant passif : icône **et** texte (jamais la couleur seule), jetons du
/// design system seuls, aucun bouton inventé (une nouvelle tentative n'a de
/// sens que là où l'utilisateur peut réellement la déclencher).
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';

/// Échec affiché au-dessus du contenu d'un écran, message lisible [message].
class FailureBanner extends StatelessWidget {
  const FailureBanner({
    super.key,
    required this.message,
    this.messageKey,
  });

  /// Message lisible de l'échec (toujours issu de la table de la feature).
  final String message;

  /// Clé de recherche du texte du message (tests widget par surface).
  final Key? messageKey;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      color: tokens.surfaceGlass,
      child: Padding(
        padding: EdgeInsets.all(tokens.spaceSm),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: tokens.errorColor),
            SizedBox(width: tokens.spaceSm),
            Expanded(
              child: Text(
                message,
                key: messageKey,
                style: textTheme.bodyMedium?.copyWith(
                  color: tokens.errorColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
