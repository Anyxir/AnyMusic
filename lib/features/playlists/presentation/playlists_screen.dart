/// Écran des playlists (Phase D, tâche 5 — décision commanditaire :
/// « écran des playlists : liste, création, renommage, suppression »).
///
/// Consomme [playlistsControllerProvider] : la liste vient du watch du dépôt
/// (source d'affichage unique), les mutations passent par le contrôleur. Un
/// dépôt **vide après un chargement réussi** est un état vide explicite
/// ([StateView.empty]) — aucun contenu inventé, aucun compteur fabriqué —
/// tandis qu'un **échec de chargement** (flux du dépôt en erreur) est rendu
/// en page d'erreur avec « Réessayer » ([StateView.error]), homogène avec les
/// téléchargements. Tout échec publié ([PlaylistsState.failure]) est rendu,
/// jamais silencieux (bandeau [PlaylistFailureBanner] sur liste non vide).
///
/// Sémantique et cibles : création, renommage et suppression sont des rôles
/// `button` avec libellé « action + cible », cible ≥ 44 px ; largeurs
/// 360 / 800 / 1440 px sans débordement (cartes fluides, texte à la largeur
/// du conteneur) ; aucune animation ajoutée — `disableAnimations` laisse
/// l'écran identique.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlist_failure_banner.dart';
import 'package:anymusic/features/playlists/presentation/playlist_messages.dart';
import 'package:anymusic/features/playlists/presentation/playlist_name_dialog.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Plancher de cible ≥ 44 px pour les icônes de la liste des playlists : sous
/// Windows la densité compacte (−8 px) réduit une icône nue à 40 px mesurés
/// (rouge du round T6) — `minimumSize` + densité standard tiennent le
/// plancher sur toutes les plateformes (pattern du fix-round T5).
final ButtonStyle _iconButtonTargetStyle = IconButton.styleFrom(
  minimumSize: const Size(44, 44),
  visualDensity: VisualDensity.standard,
);

/// Écran de liste — première branche de la feature playlists.
class PlaylistsScreen extends ConsumerWidget {
  const PlaylistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);

    // Chrome T6 : le Scaffold/AppBar ont disparu (elles vivent sur la
    // coquille) — l'écran est un contenu nu (liste + bandeau d'échec) avec
    // son FAB de création en overlay, comme le faisait le Scaffold.
    // `Material(transparency)` : ancêtre d'encrage des boutons sur le
    // shell en verre comme en montage isolé, sans jamais peindre de fond.
    return Material(
      key: const Key('playlists-screen'),
      type: MaterialType.transparency,
      child: Stack(
        children: [
          SafeArea(child: _body(context, ref)),
          Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.all(tokens.spaceMd),
              child: Semantics(
                key: const Key('playlists-create'),
                button: true,
                label: 'Créer une playlist',
                child: FloatingActionButton(
                  tooltip: 'Créer une playlist',
                  foregroundColor: tokens.backgroundDeep,
                  backgroundColor: tokens.goldAccent,
                  onPressed: () => _edit(
                    context,
                    ref,
                    title: 'Créer une playlist',
                    initialName: '',
                  ),
                  child: const Icon(Icons.add),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Corps : chargement (une seule fois), puis — selon le dépôt — échec de
  /// chargement (page d'erreur + « Réessayer », homogène avec les
  /// téléchargements), état vide explicite, ou bandeau d'échec et liste.
  ///
  /// **Distinction chargement / CRUD** : le contrôleur ne tagge pas l'origine
  /// de l'échec, mais son watch ne publie qu'un `PlaylistFailure(unknown)`
  /// quand le flux de chargement tombe en erreur (`playlists_controller
  /// .dart`, callback d'erreur du watch) — c'est ce seul motif qui bascule en
  /// page d'erreur. Un échec CRUD porte un motif précis et laisse l'état vide
  /// honnête (chargement réussi, dépôt réellement vide) surplombé du bandeau ;
  /// une liste non vide garde le bandeau, jamais d'erreur pleine page.
  Widget _body(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final state = ref.watch(playlistsControllerProvider);
    final notifier = ref.read(playlistsControllerProvider.notifier);

    if (state.isLoading && state.playlists.isEmpty) {
      return const StateView.loading(label: 'Chargement des playlists…');
    }
    if (state.playlists.isEmpty) {
      final failure = state.failure;
      if (failure is PlaylistFailure &&
          failure.reason == PlaylistFailureReason.unknown) {
        // Échec de chargement : page d'erreur + nouvelle tentative. Le
        // contrôleur n'a pas de « reload » (hors périmètre UI) —
        // l'invalidation re-subcrit le watch du dépôt, qui est la seule
        // porte du chargement.
        return StateView.error(
          key: const Key('playlists-error'),
          message: playlistErrorMessage(failure),
          onRetry: () => ref.invalidate(playlistsControllerProvider),
        );
      }
      return Column(
        children: [
          if (failure != null) ...[
            Padding(
              padding: EdgeInsets.all(tokens.spaceMd),
              child: PlaylistFailureBanner(failure: failure),
            ),
          ],
          const StateView.empty(
            key: Key('playlists-empty'),
            title: 'Aucune playlist',
            message: 'Créez une playlist pour regrouper vos morceaux.',
          ),
        ],
      );
    }

    final failure = state.failure;
    final offset = failure == null ? 0 : 1;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.all(tokens.spaceMd),
          sliver: SliverList.separated(
            itemCount: state.playlists.length + offset,
            separatorBuilder: (_, _) => SizedBox(height: tokens.spaceSm),
            itemBuilder: (context, index) {
              if (failure != null && index == 0) {
                return PlaylistFailureBanner(failure: failure);
              }
              final playlist = state.playlists[index - offset];
              return PlaylistTile(
                playlist: playlist,
                onRename: () => _edit(
                  context,
                  ref,
                  title: 'Renommer la playlist',
                  initialName: playlist.name,
                  renameId: playlist.id,
                ),
                onDelete: () => notifier.remove(playlist.id),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Création (sans `renameId`) ou renommage de la playlist [renameId].
  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    required String title,
    required String initialName,
    String? renameId,
  }) async {
    final notifier = ref.read(playlistsControllerProvider.notifier);
    await showPlaylistNameDialog(
      context,
      title: title,
      initialName: initialName,
      onConfirm: renameId == null
          ? notifier.create
          : (name) => notifier.rename(renameId, name),
    );
  }
}

/// Carte d'une playlist : nom, compteur dérivé du dépôt, ouverture par
/// appui, renommage et suppression avec libellé explicite.
class PlaylistTile extends StatelessWidget {
  /// Carte de [playlist] ; [onRename] / [onDelete] sont branchés sur le
  /// contrôleur par l'écran parent.
  const PlaylistTile({
    super.key,
    required this.playlist,
    required this.onRename,
    required this.onDelete,
  });

  /// Playlist affichée (nom + morceaux, tels que le dépôt les publie).
  final Playlist playlist;

  /// Renomme cette playlist (ouvre le dialogue pré-rempli).
  final VoidCallback onRename;

  /// Supprime cette playlist (immédiat, la suppression est idempotente).
  final VoidCallback onDelete;

  /// Ouverture du détail : le détail vit à présent sur la **route nommée**
  /// `/playlist/:id` (refonte T6 : haut niveau, une pile pour toutes les
  /// sources de detail). `maybeOf` : dans un montage sans routeur (test
  /// widget isolé de l'écran), la même écran est poussée localement — le
  /// comportement de test est préservé, la seule porte de navigation
  /// partagée reste le routeur dès qu'il existe (pattern de
  /// `SearchView._playSong`).
  void _open(BuildContext context, String playlistId) {
    if (GoRouter.maybeOf(context) != null) {
      context.pushNamed('playlist', pathParameters: {'id': playlistId});
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailScreen(playlistId: playlistId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final count = playlist.songs.length;
    final countLabel = count <= 1 ? '$count morceau' : '$count morceaux';

    return Card(
      color: tokens.surfaceGlass,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(context, playlist.id),
        child: Padding(
          padding: EdgeInsets.all(tokens.spaceMd),
          child: Row(
            children: [
              Icon(Icons.queue_music, color: tokens.goldAccent),
              SizedBox(width: tokens.spaceSm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      playlist.name,
                      key: const Key('playlist-name'),
                      style: textTheme.bodyLarge?.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                    SizedBox(height: tokens.spaceXs),
                    Text(
                      countLabel,
                      style: textTheme.bodyMedium?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Semantics(
                key: const Key('playlist-rename'),
                button: true,
                label: 'Renommer la playlist ${playlist.name}',
                child: IconButton(
                  tooltip: 'Renommer la playlist',
                  style: _iconButtonTargetStyle,
                  onPressed: onRename,
                  icon: Icon(Icons.edit_outlined, color: tokens.textSecondary),
                ),
              ),
              Semantics(
                key: const Key('playlist-delete'),
                button: true,
                label: 'Supprimer la playlist ${playlist.name}',
                child: IconButton(
                  tooltip: 'Supprimer la playlist',
                  style: _iconButtonTargetStyle,
                  onPressed: onDelete,
                  icon: Icon(Icons.delete_outline, color: tokens.errorColor),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
