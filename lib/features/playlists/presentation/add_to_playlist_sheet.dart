/// Feuilles d'ajout à une playlist (Phase D, tâche 5 — décisions
/// commanditaires : « ajout depuis la recherche et depuis le lecteur »).
///
/// Deux feuilles, une même écriture, une même source d'affichage (le watch du
/// dépôt) :
///
/// - [AddToPlaylistSheet] : « ce morceau vers quelle playlist » — point
///   d'entrée **réutilisable** destiné à la recherche (la recherche n'est
///   pas dans le périmètre de cette tâche, mais l'affordance l'est déjà) ;
/// - [AddFromPlayerSheet] : « quels morceaux de la file du lecteur entrer
///   dans cette playlist » — seul ajout disponible depuis cette feature, la
///   file du lecteur étant la source de morceaux déjà connue de l'app.
///
/// Les morceaux **déjà présents** ne sont jamais proposés en doublon, et une
/// source vide est un **état vide explicite** — jamais de contenu inventé.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Ouvre la feuille « ajouter [song] à une playlist ».
///
/// Overlay en verre (spec §4, tâche 7) : la coque est une
/// [GlassModalSheet.show] du package ; le contenu reste des contrôles
/// standard opaques — jamais de verre dans verre. La route du package
/// n'offre pas de `Material` : une enveloppe `Material(transparency)` fournit
/// l'encrage des `InkWell`/`TextButton` du contenu (même logique que la
/// feuille de nom), sans jamais peindre de fond.
Future<void> showAddToPlaylistSheet(
  BuildContext context, {
  required Song song,
}) => GlassModalSheet.show<void>(
  context: context,
  // Un seul arrêt : le detent `medium` ouvre la feuille à ≈ 45 % de la
  // hauteur de l'écran (doc package 1.14.0 « typically 45 % of screen
  // height ») — pas une hauteur de contenu.
  detents: const {GlassSheetDetent.medium},
  builder: (_) => Material(
    type: MaterialType.transparency,
    child: AddToPlaylistSheet(
      key: const Key('add-to-playlist-sheet'),
      song: song,
    ),
  ),
);

/// Ouvre la feuille « ajouter depuis le lecteur » vers la [playlistId].
Future<void> showAddFromPlayerSheet(
  BuildContext context, {
  required String playlistId,
}) => GlassModalSheet.show<void>(
  context: context,
  detents: const {GlassSheetDetent.medium},
  builder: (_) => Material(
    type: MaterialType.transparency,
    child: AddFromPlayerSheet(
      key: const Key('add-to-playlist-sheet'),
      playlistId: playlistId,
    ),
  ),
);

/// Feuille : choix de la playlist destinataire de [song].
class AddToPlaylistSheet extends ConsumerWidget {
  const AddToPlaylistSheet({super.key, required this.song});

  /// Morceau à ajouter.
  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(playlistsControllerProvider);
    final notifier = ref.read(playlistsControllerProvider.notifier);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.all(tokens.spaceMd),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ajouter à une playlist',
              style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
            ),
            SizedBox(height: tokens.spaceMd),
            if (state.playlists.isEmpty)
              const StateView.empty(
                key: Key('add-to-playlist-empty'),
                title: 'Aucune playlist',
                message:
                    'Créez d’abord une playlist, puis ajoutez-y vos '
                    'morceaux.',
              )
            else
              Flexible(
                // La feuille est bornée en hauteur (Material 3) : au-delà
                // d'une dizaine de lignes, la liste de choix débordait à
                // 360×640 (rouge du round T6) — elle défile désormais, sans
                // changer la composition du reste de la feuille.
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final playlist in state.playlists)
                        _PlaylistChoiceTile(
                          title: playlist.name,
                          trailingLabel:
                              playlist.songs.any((s) => s.id == song.id)
                              ? 'Déjà dans cette playlist'
                              : null,
                          onTap: () async {
                            await notifier.addSong(playlist.id, song);
                            if (context.mounted) Navigator.of(context).pop();
                          },
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Feuille : choix d'un morceau de la file du lecteur à ajouter à la
/// [playlistId].
class AddFromPlayerSheet extends ConsumerWidget {
  const AddFromPlayerSheet({super.key, required this.playlistId});

  /// Playlist destinataire.
  final String playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final state = ref.watch(playlistsControllerProvider);
    final queue = ref.watch(playerControllerProvider).queue;
    final notifier = ref.read(playlistsControllerProvider.notifier);

    final present = {
      for (final song in state.byId(playlistId)?.songs ?? const <Song>[])
        song.id,
    };
    // La file du lecteur est la seule source de morceaux déjà connus de
    // l'app : pas de recherche inventée ici.
    final candidates = [
      for (final song in queue)
        if (!present.contains(song.id)) song,
    ];

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.all(tokens.spaceMd),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ajouter depuis le lecteur',
              style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
            ),
            SizedBox(height: tokens.spaceMd),
            if (candidates.isEmpty)
              const StateView.empty(
                key: Key('add-to-playlist-empty'),
                title: 'Rien à ajouter',
                message:
                    'Le lecteur ne contient que des morceaux déjà '
                    'présents dans cette playlist.',
              )
            else
              Flexible(
                // Même discipline que la feuille de choix : la file longue
                // défile, jamais de débordement à 360×640 (rouge T6).
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final song in candidates)
                        _PlaylistChoiceTile(
                          title: song.title,
                          subtitleLabel: song.artists.join(', '),
                          onTap: () async {
                            await notifier.addSong(playlistId, song);
                            if (context.mounted) Navigator.of(context).pop();
                          },
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Ligne de choix d'une feuille : cible ≥ 44 px, rôle `button`, libellé
/// explicite, état « déjà présent » signalé **en texte** (jamais la couleur
/// seule).
class _PlaylistChoiceTile extends StatelessWidget {
  const _PlaylistChoiceTile({
    required this.title,
    required this.onTap,
    this.subtitleLabel,
    this.trailingLabel,
  });

  /// Libellé principal : nom de playlist ou titre de morceau.
  final String title;

  /// Libellé secondaire (artistes du morceau).
  final String? subtitleLabel;

  /// Libellé d'état affiché à droite, si la cible est déjà à jour.
  final String? trailingLabel;

  /// Ajoute puis referme la feuille.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final alreadyThere = trailingLabel != null;

    return Semantics(
      button: !alreadyThere,
      label: alreadyThere ? '$title : $trailingLabel' : 'Ajouter $title',
      child: ConstrainedBox(
        // Ligne sans sous-titre ≈ 40 px : le plancher de cible porte la
        // ligne entière à ≥ 44 px sur toutes les plateformes (la hauteur
        // reste libre au-dessus quand un sous-titre est présent).
        constraints: const BoxConstraints(minHeight: 44),
        child: InkWell(
          key: const Key('add-to-playlist-item'),
          onTap: alreadyThere ? null : onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: tokens.spaceSm,
              horizontal: tokens.spaceXs,
            ),
            child: Row(
              children: [
                AppIcon(
                  alreadyThere
                      ? MingCuteIcons.checkCircleLine
                      : MingCuteIcons.musicLine,
                  color: alreadyThere
                      ? tokens.textSecondary
                      : tokens.goldAccent,
                ),
                SizedBox(width: tokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: textTheme.bodyLarge?.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      if (subtitleLabel != null)
                        Text(
                          subtitleLabel!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: tokens.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                if (trailingLabel != null)
                  Text(
                    trailingLabel!,
                    key: const Key('add-to-playlist-present'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
