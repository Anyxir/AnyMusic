/// Bouton de téléchargement par morceau (Phase D, tâche 4 — décision
/// commanditaire : « un bouton Télécharger par morceau »).
///
/// Consomme [downloadsControllerProvider] : les quatre états explicites
/// (idle / téléchargement / succès / échec) pilotent quatre rendus
/// distincts — jamais d'invention intermédiaire, jamais la couleur comme
/// seul signal (chaque état porte un texte **et** une icône distincte).
///
/// Sémantique et cibles : rôle `button` avec libellé « action + morceau »,
/// cible ≥ 44 px mesurée par les tests widget à 360, 800 et 1440 px. Aucune
/// animation ajoutée : sous `disableAnimations` le rendu est identique.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bouton de téléchargement du morceau [song].
class DownloadButton extends ConsumerWidget {
  /// Le bouton de [song] ; [showRemove] ajoute l'affordance de suppression
  /// dans l'état « Téléchargé » (écran de gestion, cartes de bibliothèque).
  const DownloadButton({
    super.key,
    required this.song,
    this.showRemove = false,
  });

  /// Morceau ciblé — identifié par son [Song.id], jamais par le titre.
  final Song song;

  /// Affiche le bouton de suppression dans l'état téléchargé.
  final bool showRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final status = ref.watch(
      downloadsControllerProvider.select((s) => s.statusOf(song.id)),
    );
    final failure = ref.watch(
      downloadsControllerProvider.select((s) => s.errorOf(song.id)),
    );

    return switch (status) {
      SongDownloadStatus.idle => _DownloadAction(
        buttonKey: const Key('download-button'),
        semanticsKey: const Key('download-button-semantics'),
        label: 'Télécharger',
        tooltip: 'Télécharger ${song.title}',
        icon: Icons.download_outlined,
        onPressed: () =>
            ref.read(downloadsControllerProvider.notifier).downloadSong(song),
        tokens: tokens,
      ),
      SongDownloadStatus.downloading => _DownloadAction(
        buttonKey: const Key('download-button'),
        semanticsKey: const Key('download-button-semantics'),
        label: 'Téléchargement…',
        tooltip: 'Téléchargement de ${song.title} en cours',
        icon: Icons.downloading,
        // Transfert en cours : la cible est neutralisée, jamais relancée
        // par un second appui.
        onPressed: null,
        tokens: tokens,
      ),
      SongDownloadStatus.queued => _DownloadAction(
        buttonKey: const Key('download-button'),
        semanticsKey: const Key('download-button-semantics'),
        label: 'En attente…',
        tooltip: 'Téléchargement de ${song.title} en file d\'attente',
        icon: Icons.schedule,
        // En attente dans la file : la cible est neutralisée, la file
        // séquentielle déclenchera seule le transfert.
        onPressed: null,
        tokens: tokens,
      ),
      SongDownloadStatus.downloaded => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            container: true,
            label: '${song.title} est téléchargé',
            child: const _DownloadedBadge(key: Key('downloaded-badge')),
          ),
          if (showRemove) ...[
            SizedBox(width: tokens.spaceSm),
            Semantics(
              button: true,
              label: 'Supprimer le téléchargement de ${song.title}',
              child: IconButton(
                key: const Key('download-remove'),
                tooltip: 'Supprimer le téléchargement',
                style: IconButton.styleFrom(
                  // Plancher ≥ 44 px sous Windows (densité compacte).
                  minimumSize: const Size(44, 44),
                  visualDensity: VisualDensity.standard,
                ),
                onPressed: () => ref
                    .read(downloadsControllerProvider.notifier)
                    .removeDownload(song.id),
                icon: const Icon(Icons.delete_outline),
              ),
            ),
          ],
        ],
      ),
      SongDownloadStatus.failed => _DownloadAction(
        buttonKey: const Key('download-button'),
        semanticsKey: const Key('download-button-semantics'),
        label: failure == null ? 'Réessayer' : 'Réessayer le téléchargement',
        tooltip: 'Réessayer le téléchargement de ${song.title}',
        icon: Icons.refresh,
        onPressed: () =>
            ref.read(downloadsControllerProvider.notifier).downloadSong(song),
        tokens: tokens,
        // Le message lisible accompagne toujours l'état « échec » : la
        // couleur n'est jamais le seul porteur de la défaillance.
        trailing: failure == null
            ? null
            : Padding(
                padding: EdgeInsets.only(top: tokens.spaceXs),
                child: Text(
                  downloadErrorMessage(failure),
                  key: const Key('download-error-message'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: tokens.errorColor),
                ),
              ),
      ),
    };
  }
}

/// Cible interactive commune aux états armés : rôle `button` explicite,
/// libellé non réduit à une icône, plancher de cible ≥ 44 px par
/// `minimumSize`.
class _DownloadAction extends StatelessWidget {
  const _DownloadAction({
    required this.buttonKey,
    required this.semanticsKey,
    required this.label,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    required this.tokens,
    this.trailing,
  });

  /// Clé de la cible interactive elle-même (le bouton, pas son enveloppe).
  final Key buttonKey;
  final Key semanticsKey;
  final String label;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  final AnymusicTokens tokens;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          key: semanticsKey,
          button: true,
          label: tooltip,
          child: Tooltip(
            message: tooltip,
            child: TextButton(
              key: buttonKey,
              onPressed: onPressed,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                // Plancher de cible : sous Windows la densité compacte
                // (−8 px) rabaisserait un simple `minimumSize` à 36 px
                // (mesuré en rouge, relecture T5) — la densité standard
                // accompagne donc le plancher, comme en playlists.
                visualDensity: VisualDensity.standard,
                foregroundColor: tokens.goldAccent,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20),
                  SizedBox(width: tokens.spaceXs),
                  Flexible(
                    child: Text(
                      label,
                      overflow: TextOverflow.visible,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Mention « Téléchargé » : texte + icône, jamais la couleur seule.
class _DownloadedBadge extends StatelessWidget {
  const _DownloadedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: tokens.spaceSm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_circle_outline, size: 20, color: tokens.goldAccent),
          SizedBox(width: tokens.spaceXs),
          Text(
            'Téléchargé',
            style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
          ),
        ],
      ),
    );
  }
}
