/// Écran des playlists (Phase D, tâche 5 — décision commanditaire :
/// « écran des playlists : liste, création, renommage, suppression » ;
/// refonte Liquid Glass 2026-10-20, tâche 7).
///
/// Consomme [playlistsControllerProvider] : la liste vient du watch du dépôt
/// (source d'affichage unique), les mutations passent par le contrôleur. Un
/// dépôt **vide après un chargement réussi** est un état vide explicite
/// ([StateView.empty] avec logo, spec §9) — aucun contenu inventé, aucun
/// compteur fabriqué — tandis qu'un **échec de chargement** (flux du dépôt en
/// erreur) est rendu en page d'erreur avec « Réessayer » ([StateView.error]),
/// homogène avec les téléchargements. Tout échec publié ([PlaylistsState
/// .failure]) est rendu, jamais silencieux (bandeau [PlaylistFailureBanner]
/// sur liste non vide).
///
/// **Liked Songs visible d'emblée** (refonte §2 : « Playlists = playlists +
/// Liked Songs ») : au montage, la playlist Liked Songs est demandée au
/// dépôt (`getOrCreateLikedSongs`, idempotent). Sans elle, la liste d'un
/// premier démarrage serait un état vide — la lettre du spec exige la
/// présence du cœur. Le contrôleur lui-même reste pur : la création est
/// déclenchée par l'écran, un seul point, jamais en boucle.
///
/// Overlays en verre (spec §4, tâche 7) : création/renommage via la feuille
/// de nom ([showPlaylistNameSheet], champ opaque standard), suppression via
/// [confirmPlaylistDeletion] ([GlassDialog]). Aucun verre dans verre : les
/// cartes sont des surfaces opaques du design system.
///
/// Sémantique et cibles : création, renommage et suppression sont des rôles
/// `button` avec libellé « action + cible », cible ≥ 44 px ; largeurs
/// 360 / 800 / 1440 px sans débordement (cartes fluides, texte à la largeur
/// du conteneur) ; aucune animation ajoutée — `disableAnimations` laisse
/// l'écran identique.
library;

import 'dart:async';

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/import/presentation/import_sheet.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlists_grid.dart';
import 'package:anymusic/features/playlists/presentation/playlist_delete_confirm.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlist_failure_banner.dart';
import 'package:anymusic/features/playlists/presentation/playlist_messages.dart';
import 'package:anymusic/features/playlists/presentation/playlist_name_dialog.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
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
class PlaylistsScreen extends ConsumerStatefulWidget {
  const PlaylistsScreen({super.key});

  @override
  ConsumerState<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends ConsumerState<PlaylistsScreen> {
  @override
  void initState() {
    super.initState();
    // Liked Songs visible d'emblée (idempotent, côté dépôt) — voir le
    // doc-comment de l'écran. Le résultat n'est pas consommé ici : un échec
    // est publié dans l'état du contrôleur et rendu par l'écran.
    unawaited(ref.read(playlistsControllerProvider.notifier).getLikedSongs());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    // Bureau : la page porte elle-même ses boutons Créer et Importer.
    final showFabs =
        !ref.watch(amDesktopModeProvider) ||
        ref.watch(
          playlistsControllerProvider.select((s) => s.playlists.isEmpty),
        );

    // Chrome T6 : le Scaffold/AppBar ont disparu (ils vivent sur la
    // coquille) — l'écran est un contenu nu (liste + bandeau d'échec) avec
    // ses FAB en overlay (import + créer), comme le faisait le Scaffold.
    // `Material(transparency)` : ancêtre d'encrage des boutons sur le
    // shell en verre comme en montage isolé, sans jamais peindre de fond.
    return Material(
      key: const Key('playlists-screen'),
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(child: _body(context)),
          if (showFabs)
            Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: EdgeInsets.all(tokens.spaceMd),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // Bouton Importer
                    Semantics(
                      key: const Key('playlists-import'),
                      button: true,
                      label: 'Importer une playlist',
                      child: FloatingActionButton(
                        heroTag: 'import-playlist',
                        tooltip: 'Importer une playlist',
                        foregroundColor: tokens.btnPrimaryText,
                        backgroundColor: tokens.btnPrimaryBg,
                        onPressed: () => _showImportSheet(context),
                        child: const AppIcon(MingCuteIcons.downloadLine),
                      ),
                    ),
                    SizedBox(height: tokens.spaceSm),
                    // Bouton Créer
                    Semantics(
                      key: const Key('playlists-create'),
                      button: true,
                      label: 'Créer une playlist',
                      child: FloatingActionButton(
                        heroTag: 'create-playlist',
                        tooltip: 'Créer une playlist',
                        foregroundColor: tokens.btnPrimaryText,
                        backgroundColor: tokens.btnPrimaryBg,
                        onPressed: () => _showNameSheet(
                          context,
                          title: 'Créer une playlist',
                          initialName: '',
                        ),
                        child: const AppIcon(MingCuteIcons.addLine),
                      ),
                    ),
                  ],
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
  Widget _body(BuildContext context) {
    final tokens = context.amTokens;
    final state = ref.watch(playlistsControllerProvider);
    final isDesktop = ref.watch(amDesktopModeProvider);

    if (state.isLoading && state.playlists.isEmpty) {
      return const StateView.loading(label: 'Chargement des playlists…');
    }
    if (state.playlists.isEmpty) {
      final failure = state.failure;
      if (failure is PlaylistFailure &&
          failure.reason == PlaylistFailureReason.unknown) {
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
            artwork: AppLogo(size: AppLogo.sizeTile),
          ),
        ],
      );
    }

    final failure = state.failure;

    // Desktop : grille de cartes ; Mobile : liste existante
    if (isDesktop) {
      return PlaylistsGrid(
        playlists: state.playlists,
        failure: failure,
        onCreate: () => _showNameSheet(
          context,
          title: 'Créer une playlist',
          initialName: '',
        ),
        onImport: () => _showImportSheet(context),
      );
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.all(tokens.spaceMd),
          sliver: SliverList.separated(
            itemCount: state.playlists.length + (failure == null ? 0 : 1),
            separatorBuilder: (_, _) => SizedBox(height: tokens.spaceSm),
            itemBuilder: (context, index) {
              if (failure != null && index == 0) {
                return PlaylistFailureBanner(failure: failure);
              }
              final playlist =
                  state.playlists[index - (failure == null ? 0 : 1)];
              return PlaylistTile(
                playlist: playlist,
                onRename: playlist.isLikedSongs
                    ? null
                    : () => _showNameSheet(
                        context,
                        title: 'Renommer la playlist',
                        initialName: playlist.name,
                        renameId: playlist.id,
                      ),
                onDelete: playlist.isLikedSongs
                    ? null
                    : () => _delete(context, playlist),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Création (sans `renameId`) ou renommage de la playlist [renameId] via
  /// la feuille de nom en verre (champ opaque standard, spec §4).
  Future<void> _showNameSheet(
    BuildContext context, {
    required String title,
    required String initialName,
    String? renameId,
  }) async {
    final notifier = ref.read(playlistsControllerProvider.notifier);
    await showPlaylistNameSheet(
      context,
      title: title,
      initialName: initialName,
      onConfirm: renameId == null
          ? notifier.create
          : (name) => notifier.rename(renameId, name),
    );
  }

  /// Ouvre la feuille d'import de playlist.
  Future<void> _showImportSheet(BuildContext context) async {
    await showImportSheet(context);
  }

  /// Suppression avec confirmation en verre ([GlassDialog]) : la suppression
  /// reste idempotente côté dépôt, mais elle n'est plus déclenchée par un
  /// simple appui — la confirmation nomme la playlist, jamais un accident.
  Future<void> _delete(BuildContext context, Playlist playlist) async {
    final confirmed = await confirmPlaylistDeletion(
      context,
      name: playlist.name,
    );
    if (!confirmed || !mounted) return;
    await ref.read(playlistsControllerProvider.notifier).remove(playlist.id);
  }
}

/// Carte d'une playlist : pochette (cœur-or pour Liked Songs, monogramme
/// sinon), nom, compteur dérivé du dépôt, ouverture par appui, renommage et
/// suppression avec libellé explicite.
class PlaylistTile extends StatelessWidget {
  /// Carte de [playlist] ; [onRename] / [onDelete] — `null` pour Liked Songs
  /// (non renommable et non supprimable côté dépôt : les actions refusées
  /// ne sont jamais montrées, la promesse ne précède jamais le contrat).
  const PlaylistTile({
    super.key,
    required this.playlist,
    required this.onRename,
    required this.onDelete,
  });

  /// Playlist affichée (nom + morceaux, tels que le dépôt les publie).
  final Playlist playlist;

  /// Renomme cette playlist (ouvre la feuille de nom pré-remplie).
  final VoidCallback? onRename;

  /// Supprime cette playlist (après confirmation ; idempotente côté dépôt).
  final VoidCallback? onDelete;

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
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;
    final count = playlist.songs.length;
    final countLabel = count <= 1 ? '$count morceau' : '$count morceaux';

    return Card(
      color: tokens.bgGlass,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(context, playlist.id),
        // Survoll E-16 : `hover:bg-border-alpha-14`.
        hoverColor: tokens.borderWhiteAlpha14,
        child: Padding(
          padding: EdgeInsets.all(tokens.spaceMd),
          child: Row(
            children: [
              PlaylistCover(playlist: playlist, size: tokens.size56),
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
                      key: const Key('playlist-count'),
                      style: textTheme.bodyMedium?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (onRename != null) ...[
                Semantics(
                  key: const Key('playlist-rename'),
                  button: true,
                  label: 'Renommer la playlist ${playlist.name}',
                  child: AmPressScale(
                    child: IconButton(
                      tooltip: 'Renommer la playlist',
                      style: _iconButtonTargetStyle,
                      onPressed: onRename,
                      icon: AppIcon(
                        MingCuteIcons.pencilLine,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
              if (onDelete != null) ...[
                Semantics(
                  key: const Key('playlist-delete'),
                  button: true,
                  label: 'Supprimer la playlist ${playlist.name}',
                  child: AmPressScale(
                    child: IconButton(
                      tooltip: 'Supprimer la playlist',
                      style: _iconButtonTargetStyle,
                      onPressed: onDelete,
                      icon: AppIcon(
                        MingCuteIcons.deleteLine,
                        color: tokens.accentWarning,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Couverture d'une carte de playlist (spec refonte §5) : `coverUrl` du
/// dépôt, sinon la pochette du premier morceau — jamais de case vide :
/// Liked Songs vide affiche un cœur accent, toute autre playlist sans pochette
/// affiche un monogramme du nom (première lettre), rendu sur la même matière
/// de repli que [SongCover] (dégradé des jetons). [SongCover] directe quand
/// une URL existe. Purement décorative : le nom est annoncé par le texte.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({super.key, required this.playlist, this.size});

  /// Playlist affichée.
  final Playlist playlist;

  /// Côté du carré affiché ; `null` → jeton pochette de tuile.
  final double? size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final side = size ?? tokens.size56;
    // `coverUrl` du dépôt, sinon la pochette du premier morceau — la liste
    // est déjà en mémoire (même état que l'affichage), aucune re-lecture.
    final url =
        playlist.coverUrl ??
        (playlist.songs.isEmpty ? null : playlist.songs.first.coverUrl);
    if (url != null && url.isNotEmpty) {
      return SongCover(url: url, size: side);
    }

    // Liked Songs sans pochette → cœur accent (spec §5 : « Liked Songs sans
    // morceau → cœur accent sur dégradé »).
    final child = playlist.isLikedSongs
        ? AppIcon(
            MingCuteIcons.heartFill,
            color: tokens.accentPrimary,
            fontSize: side * 0.45,
          )
        : Text(
            playlist.name.isEmpty ? '' : playlist.name[0].toUpperCase(),
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(color: tokens.accentPrimary),
          );

    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [tokens.bgCanvas, tokens.bgPanel],
            ),
          ),
          child: SizedBox(
            width: side,
            height: side,
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}
