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
/// sens que là où l'utilisateur peut réellement la déclencher). L'échec est
/// aussi **annoncé** : une région vive (`liveRegion`) porte le message, donc
/// son apparition est vocalisée au lecteur d'écran, jamais seulement peinte.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sficon/flutter_sficon.dart';

/// Échec affiché au-dessus du contenu d'un écran, message lisible [message].
class FailureBanner extends StatelessWidget {
  const FailureBanner({super.key, required this.message, this.messageKey});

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
      child: Semantics(
        // Région vive conteneur : l'apparition de l'échec est annoncée d'un
        // bloc (fix-round T6). Le message est porté par la région elle-même
        // (`excludeSemantics`) — jamais en double avec ses enfants, et
        // l'icône reste une redondance **visuelle**. Aucune animation n'est
        // ajoutée : `disableAnimations` laisse le rendu strictement identique
        // (une annonce vocalisée n'est pas un mouvement). La clé rend le
        // nœud trouvable par les tests widget.
        key: Key('failure-banner-semantics'),
        liveRegion: true,
        container: true,
        label: message,
        excludeSemantics: true,
        child: Padding(
          padding: EdgeInsets.all(tokens.spaceSm),
          child: Row(
            children: [
              SFIcon(
                SFIcons.sf_exclamationmark_circle,
                color: tokens.errorColor,
              ),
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
      ),
    );
  }
}
