/// Bouton de téléchargement par morceau (tâche 5 — refonte 2026-10-20, §6
/// UI). Cinq états explicites pilotés par [downloadsControllerProvider] :
///
/// - `idle` → « Télécharger » (armé) ;
/// - `queued` → « En attente » (file downloadAll, cible neutralisée) ;
/// - `downloading` → barre de progression + pourcentage « 42 % » + annulation
///   44 px (« Annuler le téléchargement de X ») — progression lue via
///   `select` (jamais de rebuild global à chaque chunk, spec §10) ;
/// - `downloaded` → « Téléchargé » + suppression optionnelle ([showRemove]) ;
/// - `failed` → message lisible ([downloadErrorMessage]) + réessayer.
///
/// Jamais la couleur seule : chaque état porte un texte **et** une icône
/// distincts. Jamais de verre (lignes de listes interdites de verre, §4).
/// Densité standard + `minimumSize` : sous Windows la densité compacte
/// rabaisserait un plancher 44 px à 36 px mesurés (mesuré en rouge) — le
/// même pattern que toutes les cibles desktop de l'app.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/liner_press_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bouton de téléchargement du morceau [song].
class DownloadButton extends ConsumerWidget {
  const DownloadButton({
    super.key,
    required this.song,
    this.showRemove = false,
    this.compact = false,
  });

  /// Morceau ciblé — identifié par son [Song.id], jamais par le titre.
  final Song song;

  /// Affiche le bouton de suppression dans l'état téléchargé.
  final bool showRemove;

  /// Rendu compact : libellés et cible inchangés (texte + icône à chaque
  /// état, plancher ≥ 44 px), remplissage interne réduit seulement — la
  /// tuile [SongTile] héberge des actions plus denses que l'écran de
  /// gestion.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final status = ref.watch(
      downloadsControllerProvider.select((s) => s.statusOf(song.id)),
    );
    final failure = ref.watch(
      downloadsControllerProvider.select((s) => s.errorOf(song.id)),
    );

    final action = (
      buttonKey: const Key('download-button'),
      semanticsKey: const Key('download-button-semantics'),
    );

    return switch (status) {
      SongDownloadStatus.idle => _DownloadAction(
        buttonKey: action.buttonKey,
        semanticsKey: action.semanticsKey,
        label: 'Télécharger',
        tooltip: 'Télécharger ${song.title}',
        icon: MingCuteIcons.downloadLine,
        onPressed: () =>
            ref.read(downloadsControllerProvider.notifier).downloadSong(song),
        tokens: tokens,
        compact: compact,
      ),
      SongDownloadStatus.downloading => _DownloadingArea(song: song),
      SongDownloadStatus.queued => _DownloadAction(
        buttonKey: action.buttonKey,
        semanticsKey: action.semanticsKey,
        label: 'En attente',
        tooltip: 'Téléchargement de ${song.title} en file d\'attente',
        icon: MingCuteIcons.clockLine,
        // En attente dans la file : la cible est neutralisée, la file
        // séquentielle déclenchera seule le transfert.
        onPressed: null,
        tokens: tokens,
        compact: compact,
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
              child: LinerPressScale(
                child: IconButton(
                  key: const Key('download-remove'),
                  tooltip: 'Supprimer le téléchargement',
                  style: IconButton.styleFrom(
                    // Plancher ≥ 44 px sous Windows (densité compacte).
                    minimumSize: Size.square(tokens.size44),
                    visualDensity: VisualDensity.standard,
                  ),
                  onPressed: () => ref
                      .read(downloadsControllerProvider.notifier)
                      .removeDownload(song.id),
                  icon: const AppIcon(MingCuteIcons.deleteLine),
                ),
              ),
            ),
          ],
        ],
      ),
      SongDownloadStatus.failed => _DownloadAction(
        buttonKey: action.buttonKey,
        semanticsKey: action.semanticsKey,
        label: failure == null ? 'Réessayer' : 'Réessayer le téléchargement',
        tooltip: 'Réessayer le téléchargement de ${song.title}',
        icon: MingCuteIcons.refresh1Line,
        onPressed: () =>
            ref.read(downloadsControllerProvider.notifier).downloadSong(song),
        tokens: tokens,
        compact: compact,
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

/// Zone `downloading` : barre de progression + pourcentage + annulation.
///
/// La progression est lue par `select` sur le contrôleur : un rebuild se
/// produit seulement quand la progression **de ce morceau** change (au
/// changement de pourcent ou par delta ≥ 256 Ko) — jamais à chaque chunk.
/// Sans `Content-Length`, la barre est indéterminée (jamais de pourcentage
/// inventé) et les octets publiés restent la seule vérité.
class _DownloadingArea extends ConsumerWidget {
  const _DownloadingArea({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final progress = ref.watch(
      downloadsControllerProvider.select((s) => s.progressOf(song.id)),
    );
    // Barre : fraction (indéterminée sans `Content-Length`, jamais un
    // pourcentage inventé). Pourcentage : calcul ENTIER partagé du domaine
    // (`DownloadProgress.percent`) — jamais `(fraction * 100).floor()` et
    // son artefact float (`0.29 → 28 %`).
    final fraction = progress?.fraction;
    final percent = progress?.percent;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          // Largeur dérivée de la cible (3 cibles de suite) : calibrée au
          // jeton, jamais une constante locale de ce fichier.
          width: tokens.size44 * 3,
          child: LinearProgressIndicator(
            key: const Key('download-progress-bar'),
            value: fraction,
            // Hauteur de la barre : jeton mesuré, jamais une constante
            // locale (correction de la revue T5, tâche 7).
            minHeight: tokens.progressBarHeight,
          ),
        ),
        if (percent != null) ...[
          SizedBox(width: tokens.spaceXs),
          Text(
            '$percent %',
            key: const Key('download-progress-percent'),
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: tokens.textSecondary),
          ),
        ],
        SizedBox(width: tokens.spaceXs),
        Semantics(
          key: const Key('download-cancel-semantics'),
          button: true,
          label: 'Annuler le téléchargement de ${song.title}',
          child: LinerPressScale(
            child: IconButton(
              key: const Key('download-cancel'),
              tooltip: 'Annuler le téléchargement',
              style: IconButton.styleFrom(
                minimumSize: Size.square(tokens.size44),
                visualDensity: VisualDensity.standard,
              ),
              onPressed: () => ref
                  .read(downloadsControllerProvider.notifier)
                  .cancelDownload(song.id),
              icon: const AppIcon(MingCuteIcons.closeLine),
            ),
          ),
        ),
      ],
    );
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
    this.compact = false,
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
  final bool compact;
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
                minimumSize: Size(tokens.size44, tokens.size44),
                // Plancher de cible : sous Windows la densité compacte
                // (−8 px) rabaisserait un simple `minimumSize` à 36 px
                // (mesuré en rouge, relecture T5) — la densité standard
                // accompagne donc le plancher, comme en playlists.
                visualDensity: VisualDensity.standard,
                foregroundColor: tokens.goldAccent,
                // Compact : même libellé et même plancher de cible, moins
                // de remplissage — la tuile morceau héberge des actions
                // plus denses que l'écran de gestion.
                padding: compact
                    ? EdgeInsets.symmetric(horizontal: tokens.spaceXs)
                    : EdgeInsets.all(tokens.spaceSm),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Taille de l'icône : jeton mesuré (revue T5).
                  AppIcon(icon, fontSize: tokens.iconAction),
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
          AppIcon(
            MingCuteIcons.checkCircleLine,
            fontSize: tokens.iconAction,
            color: tokens.goldAccent,
          ),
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
