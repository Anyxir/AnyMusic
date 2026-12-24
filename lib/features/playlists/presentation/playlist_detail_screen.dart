/// Écran de détail d'une playlist (Phase D, tâche 5 ; refonte Liquid Glass
/// 2026-10-20, tâche 7).
///
/// Consomme [playlistsControllerProvider] : les entrées affichées viennent du
/// watch du dépôt (source d'affichage unique). La lecture passe par le
/// contrôleur **existant** (`setQueue`) — cet écran ne pilote ni le moteur
/// ni la résolution. Une playlist vide est un **état vide explicite** avec
/// AUCUN bouton de lecture : jamais de promesse de lecture sans morceau,
/// jamais de contenu inventé.
///
/// **Téléchargement en file** (spec §6) : l'en-tête porte « Télécharger la
/// playlist » → [DownloadsNotifier.downloadAll] du contrôleur downloads —
/// file séquentielle, un seul transfert à la fois ; pendant la file, un
/// indicateur d'avancement + « Annuler » ([DownloadsNotifier.cancelQueue]).
/// L'écran lit l'état par `select` (jamais de rebuild global à chaque chunk,
/// spec §10). Le contrôleur playlists ne dépend de downloads pour rien :
/// cet écran est le seul point de contact de la feature détail.
///
/// **En-tête** : pochette ([PlaylistCover] : coverUrl, sinon pochette du
/// premier morceau, cœur-or pour Liked Songs vide), nom + compte.
///
/// **Rangées** : [SongTile] du kit partagé (pochette, artistes cliquables,
/// album/année/durée, bouton de téléchargement individuel) ; le tap de la
/// tuile lance la lecture à la position. Les actions de rangée (monter,
/// descendre, retirer) restent des cibles ≥ 44 px avec sémantique « action +
/// morceau », sur une ligne dédiée ( jamais de débordement à 360 px).
///
/// **Liked Songs** : même en-tête, couverture cœur ; non renommable et non
/// supprimable côté dépôt — les actions refusées ne sont jamais montrées.
///
/// Sémantique et cibles : chaque action est un rôle `button` avec libellé
/// « action + morceau », cible ≥ 44 px ; largeurs 360 / 800 / 1440 px sans
/// débordement ; aucune animation ajoutée.
library;

import 'dart:async';

import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart'
    show PlaylistCover;
import 'package:anymusic/features/playlists/presentation/lucid_playlist_view.dart';
import 'package:anymusic/features/playlists/presentation/playlist_delete_confirm.dart';
import 'package:anymusic/features/playlists/presentation/playlist_failure_banner.dart';
import 'package:anymusic/features/playlists/presentation/playlist_messages.dart';
import 'package:anymusic/features/playlists/presentation/playlist_name_dialog.dart';
import 'package:anymusic/app/am_background_source.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/widgets/am_page_background.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:anymusic/shared/widgets/song_metadata_line.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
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

/// Compte + durée totale du chip d'en-tête : « 3 morceaux · 4:12 ».
/// Chaque segment vient de la source ; la durée n'existe que si AU MOINS un
/// morceau la porte — jamais un total fabriqué.
String _headerMeta(List<Song> songs) {
  final count = songs.length <= 1
      ? '${songs.length} morceau'
      : '${songs.length} morceaux';
  final known = songs.map((song) => song.durationSeconds).nonNulls;
  if (known.isEmpty) return count;
  final total = known.fold<int>(0, (sum, seconds) => sum + seconds);
  return '$count · ${formatSongDuration(total)}';
}

/// Nom de playlist éditable au double-clic : Entrée valide, Échap annule.
class _EditablePlaylistName extends StatefulWidget {
  const _EditablePlaylistName({
    required this.playlist,
    required this.onRename,
    this.style,
  });

  /// Style du nom ; `null` → titre du thème.
  final TextStyle? style;

  final Playlist playlist;
  final Future<void> Function(String name) onRename;

  @override
  State<_EditablePlaylistName> createState() => _EditablePlaylistNameState();
}

class _EditablePlaylistNameState extends State<_EditablePlaylistName> {
  bool _editing = false;
  late TextEditingController _controller;
  late FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.playlist.name);
    _focusNode = FocusNode();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isNotEmpty && name != widget.playlist.name) {
      widget.onRename(name);
    }
    setState(() => _editing = false);
  }

  void _cancel() {
    _controller.text = widget.playlist.name;
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final style =
        widget.style ??
        Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(color: context.amTokens.textPrimary);
    if (!_editing) {
      return GestureDetector(
        onDoubleTap: () => setState(() => _editing = true),
        child: Text(
          widget.playlist.name,
          key: const Key('playlist-detail-name'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      );
    }

    return Focus(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.enter) {
            _submit();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.escape) {
            _cancel();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        key: const Key('playlist-detail-name-field'),
        controller: _controller,
        autofocus: true,
        focusNode: _focusNode,
        style: style,
        maxLines: 2,
        decoration: const InputDecoration(
          isDense: true,
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
        ),
        onSubmitted: (_) => _submit(),
      ),
    );
  }
}

/// Détail de la playlist [playlistId].
class PlaylistDetailScreen extends ConsumerWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  /// Identifiant de la playlist affichée.
  final String playlistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    final state = ref.watch(playlistsControllerProvider);
    // Présence du mini-lecteur : suivi de l'état lecture (spec mini-lecteur
    // 2026-10-25 — partout sauf /player ; sans morceau, pas de barre).
    final hasMini = ref.watch(playerControllerProvider).song != null;
    final playlist = state.byId(playlistId);

    // Bureau : la coquille porte déjà fond, retour et lecteur.
    if (LucidShellScope.isActive(context)) {
      return Material(
        key: const Key('playlist-detail-screen'),
        type: MaterialType.transparency,
        child: _body(context, ref),
      );
    }

    // Écran de HAUT niveau : il porte son propre chrome en verre (refonte
    // T6, spec §3). `Material(transparency)` : ancêtre d'encrage des
    // contrôles standards du corps, sans jamais peindre de fond.
    return Material(
      key: const Key('playlist-detail-screen'),
      type: MaterialType.transparency,
      child: GlassScaffold(
        // `false` (contrairement au défaut du package) : le corps du détail
        // doit commencer SOUS la barre titre — le défaut `true` du package
        // place le corps en `Positioned.fill` derrière la `GlassAppBar`
        // (z-order du Stack), et les actions de la barre (renommer/
        // supprimer) interceptent le tap du bouton « Ajouter » du corps.
        extendBody: false,
        background: AmPageBackground(
          coverUrl: ref.watch(
            amRouteCoverUrlProvider(
              GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration.uri
                      .toString() ??
                  '',
            ),
          ),
        ),
        appBar: GlassAppBar(
          // Contrôles DANS la barre = widgets non réfractifs (pas de verre
          // dans verre, spec §4) : IconButton standards dans un ancêtre
          // `Material` transparent (encrage, sémantique native), jamais un
          // composant en verre du package dans la barre.
          leading: Material(
            type: MaterialType.transparency,
            child: AmPressScale(
              child: IconButton(
                key: const Key('playlist-detail-back'),
                tooltip: 'Retour à la liste des playlists',
                style: _iconButtonTargetStyle,
                onPressed: () => _back(context),
                icon: const AppIcon(MingCuteIcons.arrowLeftLine),
              ),
            ),
          ),
          title: Text(playlist?.name ?? 'Playlist', style: AppText.h3),
          actions: [
            if (playlist != null && !playlist.isLikedSongs) ...[
              Semantics(
                button: true,
                label: 'Renommer la playlist ${playlist.name}',
                child: Material(
                  type: MaterialType.transparency,
                  child: AmPressScale(
                    child: IconButton(
                      key: const Key('playlist-detail-rename'),
                      tooltip: 'Renommer la playlist',
                      style: _iconButtonTargetStyle,
                      onPressed: () => _rename(context, ref, playlist),
                      icon: AppIcon(
                        MingCuteIcons.pencilLine,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ),
              Semantics(
                button: true,
                label: 'Supprimer la playlist ${playlist.name}',
                child: Material(
                  type: MaterialType.transparency,
                  child: AmPressScale(
                    child: IconButton(
                      key: const Key('playlist-detail-delete'),
                      tooltip: 'Supprimer la playlist',
                      style: _iconButtonTargetStyle,
                      onPressed: () => _delete(context, ref, playlist.name),
                      icon: AppIcon(
                        MingCuteIcons.deleteLine,
                        color: tokens.accentWarning,
                      ),
                    ),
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
        //
        // Mini-lecteur présent : le corps s'arrête AU-DESSUS de la barre
        // (pattern rail de la coquille — le mini vit en bas du corps, pas en
        // `bottomBar` : sa hauteur dépend de la largeur, contrairement à un
        // `PreferredSizeWidget`). Son inset bas est alors retiré ici, c'est
        // le mini qui porte la marge de la zone système (sa `SafeArea`).
        body: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: hasMini
              ? Column(
                  children: [
                    Expanded(
                      child: MediaQuery.removePadding(
                        context: context,
                        removeBottom: true,
                        child: SafeArea(child: _body(context, ref)),
                      ),
                    ),
                    const SafeArea(top: false, child: MiniPlayer()),
                  ],
                )
              : SafeArea(child: _body(context, ref)),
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
  /// — si le contrôleur a publié un échec — son **bandeau rendu**, en-tête,
  /// file de téléchargement, actions + entrées, ou **état vide** sans bouton
  /// de lecture.
  Widget _body(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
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
    // File de téléchargement lue par `select` : le rebuild ne se produit que
    // quand l'état de la file change (jamais à chaque chunk, spec §10).
    final queue = ref.watch(
      downloadsControllerProvider.select((state) => state.queue),
    );

    if (LucidShellScope.isActive(context)) {
      final editable = !playlist.isLikedSongs;
      return LucidPlaylistView(
        playlist: playlist,
        title: _EditablePlaylistName(
          playlist: playlist,
          style: LucidPageBanner.titleStyle(playlist.name),
          onRename: (name) => notifier.rename(playlist.id, name),
        ),
        meta: _headerMeta(songs),
        onRename: editable ? () => _rename(context, ref, playlist) : null,
        onDelete: editable ? () => _delete(context, ref, playlist.name) : null,
        notices: [
          if (state.failure != null)
            PlaylistFailureBanner(failure: state.failure!),
          if (queue != null) _QueueIndicator(queue: queue, tokens: tokens),
        ],
      );
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          // Le bas du bloc d'en-tête est porté par la liste réordonnable
          // quand il y a des titres (une seule gouttière, jamais doublée).
          padding: EdgeInsets.fromLTRB(
            tokens.spaceMd,
            tokens.spaceMd,
            tokens.spaceMd,
            songs.isEmpty ? tokens.spaceMd : 0,
          ),
          sliver: SliverList.list(
            children: [
              // Échec publié (réordonnancement, retrait, lecture…) rendu ici :
              // sans ce bandeau, une mutation qui échoue serait silencieuse.
              if (state.failure != null) ...[
                PlaylistFailureBanner(failure: state.failure!),
                SizedBox(height: tokens.spaceMd),
              ],
              // En-tête : pochette (cœur-or pour Liked Songs), nom, compte.
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  PlaylistCover(playlist: playlist, size: tokens.size56),
                  SizedBox(width: tokens.spaceSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _EditablePlaylistName(
                          playlist: playlist,
                          onRename: (newName) =>
                              notifier.rename(playlist.id, newName),
                        ),
                        SizedBox(height: tokens.spaceXs),
                        // Chip métadonnée AnyMusic : compte + durée totale
                        // (somme des durées réelles ; aucun segment sans
                        // source — sans durée, le compte seul).
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: tokens.spaceSm,
                            vertical: tokens.spaceXs / 2,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.bgGlass,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            _headerMeta(songs),
                            key: const Key('playlist-detail-count'),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: tokens.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.spaceMd),
              // File en cours : avancement (fait/total, réel) + annulation.
              if (queue != null) ...[
                _QueueIndicator(queue: queue, tokens: tokens),
                SizedBox(height: tokens.spaceMd),
              ],
              Wrap(
                spacing: tokens.spaceSm,
                runSpacing: tokens.spaceSm,
                children: [
                  if (songs.isNotEmpty) ...[
                    Semantics(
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
                          // Variante `primary` AnyMusic : fond clair, texte
                          // noir — l'accent reste aux états, pas aux
                          // actions de lecture (E-17).
                          backgroundColor: tokens.btnPrimaryBg,
                          foregroundColor: tokens.btnPrimaryText,
                        ),
                        onPressed: () => notifier.playPlaylist(playlistId),
                        icon: const AppIcon(MingCuteIcons.playFill),
                        label: const Text('Tout lire'),
                      ),
                    ),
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
                        foregroundColor: tokens.textSecondary,
                        side: BorderSide(color: tokens.borderPrimary),
                      ),
                      onPressed: () => showAddFromPlayerSheet(
                        context,
                        playlistId: playlistId,
                      ),
                      child: const Text('Ajouter'),
                    ),
                  ),
                  if (songs.isNotEmpty) ...[
                    Semantics(
                      key: const Key('playlist-download'),
                      button: true,
                      enabled: queue == null,
                      label: 'Télécharger la playlist ${playlist.name}',
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          visualDensity: VisualDensity.standard,
                          foregroundColor: tokens.textSecondary,
                          side: BorderSide(color: tokens.borderPrimary),
                        ),
                        // Une seule file à la fois : pendant une file, la
                        // demande est neutralisée (le contrôleur ignore
                        // aussi, mais l'UI rend l'attente explicite).
                        onPressed: queue == null
                            ? () => ref
                                  .read(downloadsControllerProvider.notifier)
                                  .downloadAll(songs)
                            : null,
                        icon: const AppIcon(MingCuteIcons.downloadLine),
                        label: const Text('Télécharger la playlist'),
                      ),
                    ),
                  ],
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
                ),
            ],
          ),
        ),
        // Réordonnancement par poignée de glisser-déposer (retour
        // 2026-10-25) : chaque titre est une tuile autonome avec sa poignée
        // à gauche — la souris sur Windows, le doigt sur mobile, une seule
        // mécanique à toutes les largeurs. `onReorderItem` reçoit les index
        // déjà ajustés (pas de `±1` manuel) et la convention de la
        // commande est celle du dépôt : `reorder(playlistId, from, to)`.
        if (songs.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              tokens.spaceMd,
              0,
              tokens.spaceMd,
              tokens.spaceMd,
            ),
            sliver: SliverReorderableList(
              itemCount: songs.length,
              onReorderItem: (from, to) =>
                  notifier.reorder(playlistId, from, to),
              itemBuilder: (context, position) => Padding(
                key: ValueKey(songs[position].id),
                padding: EdgeInsets.only(top: tokens.spaceMd),
                child: AmEntrance(
                  index: position,
                  id: 'playlist-$playlistId-${songs[position].id}',
                  child: PlaylistSongTile(
                    playlistId: playlistId,
                    song: songs[position],
                    position: position,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Renomme cette playlist via la feuille en verre partagée (reste ouverte
  /// sur échec).
  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Playlist playlist,
  ) async {
    final notifier = ref.read(playlistsControllerProvider.notifier);
    await showPlaylistNameSheet(
      context,
      title: 'Renommer la playlist',
      initialName: playlist.name,
      onConfirm: (name) => notifier.rename(playlistId, name),
    );
  }

  /// Supprime cette playlist **après confirmation en verre** ([GlassDialog])
  /// — la suppression est idempotente, mais la confirmation nomme la
  /// playlist, jamais un accident. Sur succès, l'écran quitte : un détail
  /// sans playlist serait un cul-de-sac ; un échec est publié dans l'état
  /// ET rendu par le bandeau du détail, l'écran reste affiché.
  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    String playlistName,
  ) async {
    // Capturé avant le dialogue : sa lecture ne doit pas dépendre d'un
    // `context` valide après l'asynchrone (gap de confirmation).
    final notifier = ref.read(playlistsControllerProvider.notifier);
    final confirmed = await confirmPlaylistDeletion(
      context,
      name: playlistName,
    );
    if (!confirmed) return;
    final result = await notifier.remove(playlistId);
    switch (result) {
      case Ok<bool, Failure>():
        if (context.mounted) _back(context);
      case Err<bool, Failure>():
        // L'échec est publié dans l'état ET rendu par le bandeau ; rien à
        // fermer.
        break;
    }
  }
}

/// Indicateur de file du téléchargement de playlist : compteurs réels
/// (traités / demandés, jamais de pourcentage inventé) + annulation ≥ 44 px.
class _QueueIndicator extends ConsumerWidget {
  const _QueueIndicator({required this.queue, required this.tokens});

  /// État de la file publie par le contrôleur downloads.
  final DownloadQueueState queue;

  final AmTokens tokens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      key: const Key('playlist-queue'),
      children: [
        AppIcon(
          MingCuteIcons.downloadFill,
          color: tokens.accentPrimary,
          semanticsLabel:
              'Téléchargement en file : '
              '${queue.done} sur ${queue.total}',
        ),
        SizedBox(width: tokens.spaceSm),
        Expanded(
          child: Text(
            'File de téléchargement : ${queue.done} sur ${queue.total}',
            key: const Key('playlist-queue-status'),
            style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
          ),
        ),
        Semantics(
          key: const Key('playlist-queue-cancel-semantics'),
          button: true,
          label: 'Annuler la file de téléchargement de la playlist',
          child: AmPressScale(
            child: IconButton(
              key: const Key('playlist-queue-cancel'),
              tooltip: 'Annuler la file de téléchargement',
              style: _iconButtonTargetStyle,
              onPressed: () =>
                  ref.read(downloadsControllerProvider.notifier).cancelQueue(),
              icon: AppIcon(
                MingCuteIcons.closeCircleLine,
                color: tokens.accentWarning,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Ligne d'une entrée de playlist : la [SongTile] du kit (métadonnées,
/// pochette, artistes cliquables, téléchargement individuel), tap = lecture
/// à la position — et à gauche une **poignée de glisser-déposer** (retour
/// 2026-10-25 : plus de flèches monter/descendre ; la poignée marche à la
/// souris comme au doigt, toutes largeurs, cible 44 px, sémantique
/// « Déplacer {titre} ») avec l'action « retirer » en bout de rangée.
/// Quand la largeur tombe sous [_singleRowMinWidth], la tuile se replie
/// sur deux rangées (la [SongTile] pleine largeur, puis les actions —
/// poignée à gauche, retirer à droite) : décision par contrainte de
/// largeur, jamais par plateforme, et jamais de débordement.
class PlaylistSongTile extends ConsumerWidget {
  const PlaylistSongTile({
    super.key,
    required this.playlistId,
    required this.song,
    required this.position,
  });

  /// Playlist porteuse de l'entrée.
  final String playlistId;

  /// Morceau affiché.
  final Song song;

  /// Position 0-based dans la playlist.
  final int position;

  /// Seuil de la ligne unique, en largeur de contenu (après la marge du
  /// [Card] et sa gouttière) : poignée (44 px jeton) + rangée [SongTile]
  /// à sa largeur intrinsèque (≈ 255 px mesurée en rouge : couverture
  /// 56 + durée + bouton « Télécharger », le titre est élastique) +
  /// retrait (44 px jeton) = 343, arrondi à 360 pour la marge laissée à
  /// la durée (« 99:59 » ≈ +12 px). Sous ce seuil, deux rangées ; au-
  /// dessus, la ligne unique. Jamais de valeur de style ici : c'est une
  /// borne de mise en page tirée des jetons ci-dessus.
  static const double _singleRowMinWidth = 360;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    final notifier = ref.read(playlistsControllerProvider.notifier);

    // Poignée de déplacement : source de glisser immédiate (souris et
    // doigt), jamais une commande fantôme à tap. Toujours lisible —
    // couleur déclarée, jamais le fantôme désactivé de Material.
    final handle = ReorderableDragStartListener(
      index: position,
      child: Semantics(
        key: const Key('song-drag-handle'),
        button: true,
        label: 'Déplacer ${song.title}',
        child: IconButton(
          tooltip: 'Glisser pour déplacer',
          style: _iconButtonTargetStyle.copyWith(
            foregroundColor: WidgetStatePropertyAll<Color>(
              tokens.textSecondary,
            ),
          ),
          onPressed: null,
          icon: AppIcon(ControlIcons.dragHandle, color: tokens.textSecondary),
        ),
      ),
    );
    final tile = SongTile(
      song: song,
      showDownload: true,
      onPlay: () => notifier.playPlaylist(playlistId, startIndex: position),
      // E-24 : clic droit + bouton ⋮, 4 actions reelles.
      onOpenMenu: (position, preferBelow) => openSongRowMenu(
        context,
        song: song,
        position: position,
        preferBelow: preferBelow,
      ),
    );
    final remove = Semantics(
      key: const Key('song-remove'),
      button: true,
      label: 'Retirer ${song.title}',
      child: AmPressScale(
        child: IconButton(
          tooltip: 'Retirer de la playlist',
          style: _iconButtonTargetStyle,
          onPressed: () => notifier.removeSong(playlistId, song.id),
          icon: AppIcon(MingCuteIcons.closeLine, color: tokens.accentWarning),
        ),
      ),
    );

    return Card(
      color: tokens.bgGlass,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(tokens.spaceSm),
        // Décision par contrainte : la ligne unique tient → une rangée ;
        // sinon deux rangées (SongTile pleine largeur, actions dessous,
        // poignée à gauche dans les deux cas).
        child: LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth >= _singleRowMinWidth
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    handle,
                    Expanded(child: tile),
                    remove,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    tile,
                    Row(children: [handle, const Spacer(), remove]),
                  ],
                ),
        ),
      ),
    );
  }
}
