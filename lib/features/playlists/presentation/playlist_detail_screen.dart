/// Écran de détail d'une playlist (Phase D, tâche 5 — décision
/// commanditaire : « écran d'une playlist : entrées, ajout, retrait,
/// réordonnancement, lecture »).
///
/// Consomme [playlistsControllerProvider] : les entrées affichées viennent du
/// watch du dépôt (source d'affichage unique). La lecture passe par le
/// contrôleur **existant** (`setQueue`) — cette écran ne pilote ni le moteur
/// ni la résolution. Une playlist vide est un **état vide explicite** avec
/// AUCUN bouton de lecture : jamais de promesse de lecture sans morceau,
/// jamais de contenu inventé.
///
/// Sémantique et cibles : chaque action de morceau (jouer, monter, descendre,
/// retirer) est un rôle `button` avec libellé « action + morceau », cible
/// ≥ 44 px ; largeurs 360 / 800 / 1440 px sans débordement (titre et artistes
/// en pleine largeur sur leur ligne, actions sur une ligne dédiée) ; aucune
/// animation ajoutée.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:anymusic/features/playlists/presentation/playlist_failure_banner.dart';
import 'package:anymusic/features/playlists/presentation/playlist_messages.dart';
import 'package:anymusic/features/playlists/presentation/playlist_name_dialog.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Plancher de cible ≥ 44 px pour les icônes du détail : sous Windows la
/// densité compacte (−8 px) réduit une icône nue à 40 px mesurés (rouge du
/// round T6) — `minimumSize` + densité standard tiennent le plancher sur
/// toutes les plateformes (pattern du fix-round T5).
final ButtonStyle _iconButtonTargetStyle = IconButton.styleFrom(
  minimumSize: const Size(44, 44),
  visualDensity: VisualDensity.standard,
);

/// Détail de la playlist [playlistId].
class PlaylistDetailScreen extends ConsumerWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  /// Identifiant de la playlist affichée.
  final String playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final state = ref.watch(playlistsControllerProvider);
    final playlist = state.byId(playlistId);

    // Écran de HAUT niveau : il porte son propre chrome en verre (refonte
    // T6, spec §3). `Material(transparency)` : ancêtre d'encrage des
    // contrôles standards du corps, sans jamais peindre de fond.
    return Material(
      key: const Key('playlist-detail-screen'),
      type: MaterialType.transparency,
      child: GlassScaffold(
        // `false` (contrairement au défaut du package) : le corps du détail
        // doit commencer SOUS la barre titre — le défaut `true` du package
        // place le corps en `Positioned.fill` derriÃ¨re la `GlassAppBar`
        // (z-order du Stack), et les actions de la barre (renommer/
        // supprimer) interceptent le tap du bouton « Ajouter » du corps.
        extendBody: false,
        appBar: GlassAppBar(
          // Contrôles DANS la barre = widgets non réfractifs (pas de verre
          // dans verre, spec §4) : IconButton standards dans un ancêtre
          // `Material` transparent (encrage, sémantique native), jamais un
          // composant en verre du package dans la barre.
          leading: Material(
            type: MaterialType.transparency,
            child: IconButton(
              key: const Key('playlist-detail-back'),
              tooltip: 'Retour à la liste des playlists',
              style: _iconButtonTargetStyle,
              onPressed: () => _back(context),
              icon: const Icon(Icons.arrow_back),
            ),
          ),
          title: Text(playlist?.name ?? 'Playlist'),
          actions: [
            if (playlist != null) ...[
              Semantics(
                button: true,
                label: 'Renommer la playlist ${playlist.name}',
                child: Material(
                  type: MaterialType.transparency,
                  child: IconButton(
                    key: const Key('playlist-detail-rename'),
                    tooltip: 'Renommer la playlist',
                    style: _iconButtonTargetStyle,
                    onPressed: () => _rename(context, ref, playlist),
                    icon: Icon(
                      Icons.edit_outlined,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Supprimer la playlist ${playlist.name}',
                child: Material(
                  type: MaterialType.transparency,
                  child: IconButton(
                    key: const Key('playlist-detail-delete'),
                    tooltip: 'Supprimer la playlist',
                    style: _iconButtonTargetStyle,
                    onPressed: () => _delete(context, ref),
                    icon: Icon(Icons.delete_outline, color: tokens.errorColor),
                  ),
                ),
              ),
            ],
          ],
        ),
        // Le corps est déjà positionné par GlassScaffold (topPad + hauteur
        // de barre quand `extendBody: false`) : l'encart `padding.top` de
        // MediaQuery est retiré du sous-arbre pour que la `SafeArea` du
        // corps n'ajoute jamais le décalage une seconde fois — même logique
        // de dédoublement que la coquille (`_shell-content`).
        body: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: SafeArea(child: _body(context, ref)),
        ),
      ),
    );
  }

  /// Retour vers la branche d'origine : pop quand une page est au-dessus
  /// (carte des playlists, lecteur…) ; deep link direct → retour honnête à
  /// la liste des playlists, jamais un cul-de-sac.
  void _back(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
        return;
      }
      router.goNamed('playlists');
      return;
    }
    // Montage sans routeur (harnais de composant) : la même écran était
    // poussée localement (fallback de `PlaylistTile._open`).
    Navigator.maybePop(context);
  }

  /// Corps : chargement, playlist disparue (état d'erreur explicite), puis
  /// — si le contrôleur a publié un échec — son **bandeau rendu**, actions +
  /// entrées, ou **état vide** sans bouton de lecture.
  Widget _body(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final state = ref.watch(playlistsControllerProvider);
    final notifier = ref.read(playlistsControllerProvider.notifier);
    final playlist = state.byId(playlistId);

    if (playlist == null) {
      // Première émission pas encore arrivée → chargement ; playlist supprimée
      // entre-temps → état d'erreur explicite, jamais un écran blanc.
      return state.isLoading
          ? const StateView.loading(label: 'Chargement de la playlist…')
          : StateView.error(
              message: playlistErrorMessage(NotFoundFailure(playlistId)),
            );
    }

    final songs = playlist.songs;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.all(tokens.spaceMd),
          sliver: SliverList.list(
            children: [
              // Échec publié (réordonnancement, retrait, lecture…) rendu ici :
              // sans ce bandeau, une mutation qui échoue serait silencieuse.
              if (state.failure != null) ...[
                PlaylistFailureBanner(failure: state.failure!),
                SizedBox(height: tokens.spaceMd),
              ],
              Row(
                children: [
                  if (songs.isNotEmpty) ...[
                    Expanded(
                      child: Semantics(
                        key: const Key('playlist-play'),
                        button: true,
                        label: 'Lire la playlist ${playlist.name}',
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            // Plancher de cible : `minimumSize` 44 px posé à
                            // plat, plus densité standard — sous Windows la
                            // densité compacte (−8 px) rabaisserait un simple
                            // `minimumSize` à 36 px (mesuré en rouge), et
                            // `shrinkWrap` ne garantit rien (test sous la
                            // plateforme Windows).
                            minimumSize: const Size(44, 44),
                            visualDensity: VisualDensity.standard,
                            backgroundColor: tokens.goldAccent,
                            foregroundColor: tokens.backgroundDeep,
                          ),
                          onPressed: () => notifier.playPlaylist(playlistId),
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Lire la playlist'),
                        ),
                      ),
                    ),
                    SizedBox(width: tokens.spaceSm),
                  ],
                  Semantics(
                    key: const Key('playlist-add-from-player'),
                    button: true,
                    label: 'Ajouter des morceaux depuis le lecteur',
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        // Plancher ≥ 44 px (même raison que « Lire » :
                        // densité compacte + `shrinkWrap` sous Windows).
                        minimumSize: const Size(44, 44),
                        visualDensity: VisualDensity.standard,
                        foregroundColor: tokens.goldAccent,
                        side: BorderSide(color: tokens.hairlineBorder),
                      ),
                      onPressed: () => showAddFromPlayerSheet(
                        context,
                        playlistId: playlistId,
                      ),
                      child: const Text('Ajouter'),
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.spaceMd),
              if (songs.isEmpty)
                StateView.empty(
                  key: const Key('playlist-empty'),
                  title: 'Aucun morceau',
                  message:
                      'Ajoutez des morceaux depuis le lecteur pour remplir '
                      'cette playlist.',
                )
              else
                for (var position = 0; position < songs.length; position++)
                  PlaylistSongTile(
                    playlistId: playlistId,
                    song: songs[position],
                    position: position,
                    total: songs.length,
                  ),
            ],
          ),
        ),
      ],
    );
  }

  /// Renomme cette playlist via le dialogue partagé (reste ouvert sur échec).
  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final notifier = ref.read(playlistsControllerProvider.notifier);
    await showPlaylistNameDialog(
      context,
      title: 'Renommer la playlist',
      initialName: playlist.name,
      onConfirm: (name) => notifier.rename(playlistId, name),
    );
  }

  /// Supprime cette playlist (immédiat, la suppression est idempotente) puis
  /// quitte son détail : un écran sans playlist serait un cul-de-sac.
  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final notifier = ref.read(playlistsControllerProvider.notifier);
    final navigator = Navigator.of(context);
    final result = await notifier.remove(playlistId);
    switch (result) {
      case Ok<bool, Failure>():
        navigator.pop();
      case Err<bool, Failure>():
        // L'échec est publié dans l'état ET rendu par le bandeau du détail
        // (`PlaylistFailureBanner`) ; rien à fermer.
        break;
    }
  }
}

/// Ligne d'une entrée de playlist : jouer / monter / descendre / retirer.
class PlaylistSongTile extends ConsumerWidget {
  const PlaylistSongTile({
    super.key,
    required this.playlistId,
    required this.song,
    required this.position,
    required this.total,
  });

  /// Playlist porteuse de l'entrée.
  final String playlistId;

  /// Morceau affiché.
  final Song song;

  /// Position 0-based dans la playlist.
  final int position;

  /// Nombre d'entrées de la playlist.
  final int total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final notifier = ref.read(playlistsControllerProvider.notifier);
    final isFirst = position == 0;
    final isLast = position == total - 1;

    return Card(
      color: tokens.surfaceGlass,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(tokens.spaceSm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Semantics(
                  key: const Key('song-play'),
                  button: true,
                  label: 'Jouer ${song.title}',
                  child: IconButton(
                    tooltip: 'Jouer ${song.title}',
                    style: _iconButtonTargetStyle,
                    onPressed: () =>
                        notifier.playPlaylist(playlistId, startIndex: position),
                    icon: Icon(Icons.play_arrow, color: tokens.goldAccent),
                  ),
                ),
                SizedBox(width: tokens.spaceSm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        key: const Key('playlist-song-title'),
                        style: textTheme.bodyLarge?.copyWith(
                          color: tokens.textPrimary,
                        ),
                      ),
                      SizedBox(height: tokens.spaceXs),
                      Text(
                        song.artists.join(', '),
                        style: textTheme.bodyMedium?.copyWith(
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Semantics(
                  key: const Key('song-up'),
                  button: true,
                  label: 'Monter ${song.title}',
                  child: IconButton(
                    tooltip: isFirst
                        ? 'Déjà en tête de playlist'
                        : 'Monter dans la playlist',
                    style: _iconButtonTargetStyle,
                    onPressed: isFirst
                        ? null
                        : () => notifier.reorder(
                            playlistId,
                            position,
                            position - 1,
                          ),
                    icon: Icon(
                      Icons.keyboard_arrow_up,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                Semantics(
                  key: const Key('song-down'),
                  button: true,
                  label: 'Descendre ${song.title}',
                  child: IconButton(
                    tooltip: isLast
                        ? 'Déjà en fin de playlist'
                        : 'Descendre dans la playlist',
                    style: _iconButtonTargetStyle,
                    onPressed: isLast
                        ? null
                        : () => notifier.reorder(
                            playlistId,
                            position,
                            position + 1,
                          ),
                    icon: Icon(
                      Icons.keyboard_arrow_down,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                Semantics(
                  key: const Key('song-remove'),
                  button: true,
                  label: 'Retirer ${song.title}',
                  child: IconButton(
                    tooltip: 'Retirer de la playlist',
                    style: _iconButtonTargetStyle,
                    onPressed: () => notifier.removeSong(playlistId, song.id),
                    icon: Icon(Icons.close, color: tokens.errorColor),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
