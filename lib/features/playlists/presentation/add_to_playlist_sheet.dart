/// Feuilles d'ajout a une playlist (Phase D, tache 5 -- decisions
/// commanditaires : "ajout depuis la recherche et depuis le lecteur").
///
/// Deux feuilles, une meme ecriture, une meme source d'affichage (le watch du
/// depot) :
///
/// - [AddToPlaylistSheet] : "ce morceau vers quelle playlist" -- point
///   d'entree **reutilisable** destine a la recherche (la recherche n'est
///   pas dans le perimetre de cette tache, mais l'affordance l'est deja) ;
/// - [AddFromPlayerSheet] : "quels morceaux de la file du lecteur entrer
///   dans cette playlist" -- seul ajout disponible depuis cette feature, la
///   file du lecteur etant la seule source de morceaux deja connue de l'app.
///
/// Les morceaux **deja presents** ne sont jamais proposes en doublon, et une
/// source vide est un **etat vide explicite** -- jamais de contenu invente.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Ouvre la feuille "ajouter [song] a une playlist".
///
/// Overlay en verre (spec §4, tache 7) : la coque est une
/// [GlassModalSheet.show] du package ; le contenu reste des controles
/// standards opaques -- jamais de verre dans verre. La route du package
/// n'offre pas de `Material` : une enveloppe `Material(transparency)` fournit
/// l'encrage des `InkWell`/`TextButton` du contenu (memme logique que la
/// feuille de nom), sans jamais peindre de fond.
Future<void> showAddToPlaylistSheet(
  BuildContext context, {
  required Song song,
}) => GlassModalSheet.show<void>(
  context: context,
  // Un seul arret : le detent `medium` ouvre la feuille a environ 45 % de la
  // hauteur de l'ecran (doc package 1.14.0 "typically 45 % of screen
  // height") -- pas une hauteur de contenu.
  detents: const {GlassSheetDetent.medium},
  builder: (_) => Material(
    type: MaterialType.transparency,
    child: AddToPlaylistSheet(
      key: const Key('add-to-playlist-sheet'),
      song: song,
    ),
  ),
);

/// Ouvre la feuille "ajouter depuis le lecteur" vers la [playlistId].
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

  /// Morceau a ajouter.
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
              'Ajouter a une playlist',
              style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
            ),
            SizedBox(height: tokens.spaceMd),
            if (state.playlists.isEmpty)
              // Flexible : la feuille est bornée (~230 px) mais son Column
              // lâche `maxHeight=infini` à ses enfants — sans cette borne,
              // le min-h-300 de l'état vide déborderait la feuille.
              Flexible(
                child: const StateView.empty(
                  key: Key('add-to-playlist-empty'),
                  title: 'Aucune playlist',
                  message:
                      'Creez d\'abord une playlist, puis ajoutez-y vos '
                      'morceaux.',
                ),
              )
            else
              Flexible(
                // La feuille est bornée en hauteur (Material 3) : au-dela
                // d'une dizaine de lignes, la liste de choix debordait a
                // 360x640 (rouge du round T6) -- elle defile desormais, sans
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
                              ? 'Deja dans cette playlist'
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

/// Feuille : choix d'un morceau de la file du lecteur a ajouter a la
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
    final queue = ref.watch(playerControllerProvider.select((s) => s.queue));
    final notifier = ref.read(playlistsControllerProvider.notifier);

    final present = {
      for (final song in state.byId(playlistId)?.songs ?? const <Song>[])
        song.id,
    };
    // La file du lecteur est la seule source de morceaux deja connus de
    // l'app : pas de recherche inventee ici.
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
              Flexible(
                child: const StateView.empty(
                  key: Key('add-to-playlist-empty'),
                  title: 'Rien a ajouter',
                  message:
                      'Le lecteur ne contient que des morceaux deja '
                      'presents dans cette playlist.',
                ),
              )
            else
              Flexible(
                // Mememe discipline que la feuille de choix : la file longue
                // defile, jamais de debordement a 360x640 (rouge T6).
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

/// Ligne de choix d'une feuille : cible >= 44 px, role `button`, libelle
/// explicite, etat "deja present" signale **en texte** (jamais la couleur
/// seule).
class _PlaylistChoiceTile extends StatelessWidget {
  const _PlaylistChoiceTile({
    required this.title,
    required this.onTap,
    this.subtitleLabel,
    this.trailingLabel,
  });

  /// Libelle principal : nom de playlist ou titre de morceau.
  final String title;

  /// Libelle secondaire (artistes du morceau).
  final String? subtitleLabel;

  /// Libelle d'etat affiche a droite, si la cible est deja a jour.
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
        // Ligne sans sous-titre ~= 40 px : le plancher de cible porte la
        // ligne entiere a >= 44 px sur toutes les plateformes (la hauteur
        // reste libre au-dessus quand un sous-titre est present).
        constraints: const BoxConstraints(minHeight: 44),
        child: InkWell(
          key: const Key('add-to-playlist-item'),
          onTap: alreadyThere ? null : onTap,
          // Survoll E-16 : `hover:bg-border-alpha-14`.
          hoverColor: context.amTokens.borderWhiteAlpha14,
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

/// Ouvre la feuille "ajouter plusieurs morceaux a une playlist".
///
/// Feuille multi-morceaux reutilisable : prend une liste de [songs] et
/// permet de choisir la playlist destinataire. Les morceaux deja presents
/// dans la playlist sont exclus automatiquement (deduplication cote client).
/// Etat vide si [songs] est vide. La feuille se ferme apres l'ajout.
Future<void> showAddSongsToPlaylistSheet(
  BuildContext context, {
  required List<Song> songs,
}) => GlassModalSheet.show<void>(
  context: context,
  detents: const {GlassSheetDetent.medium},
  builder: (_) => Material(
    type: MaterialType.transparency,
    child: _AddSongsToPlaylistSheet(
      key: const Key('add-songs-to-playlist-sheet'),
      songs: songs,
    ),
  ),
);

/// Feuille multi-morceaux : choix de la playlist destinataire pour [songs].
class _AddSongsToPlaylistSheet extends ConsumerWidget {
  const _AddSongsToPlaylistSheet({super.key, required this.songs});

  final List<Song> songs;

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
              'Ajouter ${songs.length} morceau${songs.length > 1 ? 'x' : ''} a une playlist',
              style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
            ),
            SizedBox(height: tokens.spaceMd),
            if (state.playlists.isEmpty)
              // Même borne que la feuille de choix : le Column lâche
              // `maxHeight=infini`, Flexible restitue le budget de la feuille.
              Flexible(
                child: const StateView.empty(
                  key: Key('add-to-playlist-empty'),
                  title: 'Aucune playlist',
                  message: 'Creez d\'abord une playlist, puis ajoutez-y vos morceaux.',
                ),
              )
            else
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final playlist in state.playlists)
                        _MultiPlaylistChoiceTile(
                          playlist: playlist,
                          songs: songs,
                          onTap: () async {
                            for (final song in songs) {
                              if (!playlist.songs.any((s) => s.id == song.id)) {
                                await notifier.addSong(playlist.id, song);
                              }
                            }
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

/// Ligne de choix pour la feuille multi-morceaux.
class _MultiPlaylistChoiceTile extends StatelessWidget {
  const _MultiPlaylistChoiceTile({
    required this.playlist,
    required this.songs,
    required this.onTap,
  });

  final Playlist playlist;
  final List<Song> songs;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final alreadyCount = songs
        .where((s) => playlist.songs.any((p) => p.id == s.id))
        .length;
    final newCount = songs.length - alreadyCount;

    return Semantics(
      button: newCount > 0,
      label: newCount > 0
          ? 'Ajouter $newCount morceaux a ${playlist.name}'
          : 'Tous les morceaux sont deja dans ${playlist.name}',
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: InkWell(
          key: const Key('add-to-playlist-item'),
          onTap: newCount > 0 ? onTap : null,
          // Survoll E-16 : `hover:bg-border-alpha-14`.
          hoverColor: context.amTokens.borderWhiteAlpha14,
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: tokens.spaceSm,
              horizontal: tokens.spaceXs,
            ),
            child: Row(
              children: [
                AppIcon(
                  newCount > 0
                      ? MingCuteIcons.musicLine
                      : MingCuteIcons.checkCircleLine,
                  color: newCount > 0
                      ? tokens.goldAccent
                      : tokens.textSecondary,
                ),
                SizedBox(width: tokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        playlist.name,
                        style: textTheme.bodyLarge?.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      Text(
                        newCount > 0
                            ? '$newCount morceau${newCount > 1 ? 'x' : ''} a ajouter'
                            : 'Tous les morceaux sont deja presents',
                        style: textTheme.bodyMedium?.copyWith(
                          color: newCount > 0
                              ? tokens.textSecondary
                              : tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (alreadyCount > 0)
                  Text(
                    '$alreadyCount deja present${alreadyCount > 1 ? 's' : ''}',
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
