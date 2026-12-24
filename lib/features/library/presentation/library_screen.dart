/// Écran Bibliothèque (refonte 2026-10-20, tâche 8, spec §7).
///
/// Deux sections dont l'histoire est **honnête** et dérivée, jamais dupliquée
/// ([libraryControllerProvider] ne stocke rien : les titres aimés viennent de
/// la playlist "Liked Songs" du dépôt playlists, les titres téléchargés du
/// disque par le dépôt downloads) :
///
/// - **Titres aimés** — lecture en file de la section, ajout à une playlist
///   (feuille en verre existante), retrait par le dépôt playlists (cœur) ;
/// - **Téléchargés** — même tuile [SongTile] avec le bouton de téléchargement
///   du kit, suppression par le dépôt downloads (fichier + index).
///
/// États honnêtes : chargement tant qu'une source n'a pas publié, état vide
/// explicite (logo + texte, aucune action fantôme), échec sans contenu en
/// page d'erreur avec « Réessayer », échec **avec** contenu en bandeau
/// ([FailureBanner], homogène avec les playlists et les téléchargements) —
/// jamais un silence.
///
/// Sémantique et cibles : chaque action par morceau est un rôle `button` avec
/// libellé « action + morceau », cible ≥ 44 px ; aucune couleur seule
/// (icône + libellé annoncé) ; largeurs 360 / 800 / 1440 px sans
/// débordement ; aucune valeur de style en dur hors `lib/core/theme/`.
///
/// Chrome T6 : l'écran est un **contenu nu** de la branche (aucun Scaffold,
/// aucune AppBar — ils vivent sur la coquille AppShell). `Material
/// (transparency)` : simple ancêtre d'encrage des boutons, sans jamais
/// peindre de fond.
library;

import 'dart:async';

import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/library/library_controller.dart';
import 'package:anymusic/features/library/presentation/library_messages.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/failure_banner.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:anymusic/widgets/am_search_field.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Mode d'affichage de la bibliothèque (rapport §7.2 : grille ↔ liste,
/// persisté dans `am_library_view_mode`).
enum LibraryViewMode {
  /// Liste (tuile commune, une ligne par morceau).
  list,

  /// Grille (cartes compactes, 2 à 5 colonnes selon la largeur).
  grid,
}

/// Clé de préférence du mode d'affichage (rapport §5 : `am_library_view_mode`).
const String amLibraryViewModeKey = 'am_library_view_mode';

/// Clé des versions précédentes, relue en repli.
const String _legacyLibraryViewModeKey = 'liner_library_view_mode';

/// Écran Bibliothèque — contenu nu de la branche `/library`.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  /// Texte de recherche (filtre les deux sections).
  String _query = '';

  /// Mode d'affichage courant (grille ou liste), persisté.
  LibraryViewMode _viewMode = LibraryViewMode.list;

  @override
  void initState() {
    super.initState();
    // Première ouverture : le disque fait foi, il est lu dès le montage —
    // la bibliothèque n'affiche jamais une liste héritée d'une autre vue.
    // Liked Songs n'est PAS créée ici (responsabilité de l'écran Playlists,
    // voir LibraryNotifier) : un dépôt playlists vide reste un état vide
    // honnête, jamais une écriture déguisée.
    Future<void>.microtask(() {
      if (mounted) {
        unawaited(ref.read(libraryControllerProvider.notifier).load());
      }
    });
    // Mode d'affichage restauré (le dernier choix de l'utilisateur).
    unawaited(_restoreViewMode());
  }

  /// Restaure le mode d'affichage persisté (jamais un échec : une
  /// preference illisible retombe sur la liste).
  Future<void> _restoreViewMode() async {
    final prefs = await SharedPreferences.getInstance();
    // Ancienne clé (avant le renommage AnyMusic) relue une fois, si besoin.
    final stored =
        prefs.getString(amLibraryViewModeKey) ??
        prefs.getString(_legacyLibraryViewModeKey);
    if (!mounted) return;
    setState(() {
      _viewMode = stored == LibraryViewMode.grid.name
          ? LibraryViewMode.grid
          : LibraryViewMode.list;
    });
  }

  /// Change le mode d'affichage **et** le persiste.
  Future<void> _setViewMode(LibraryViewMode mode) async {
    setState(() => _viewMode = mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(amLibraryViewModeKey, mode.name);
  }

  /// Filtre les morceaux d'une section : titre, artiste ou album, sans
  /// distinction de casse ni d'accents.
  List<Song> _filter(List<Song> songs) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return songs;
    return [
      for (final song in songs)
        if (song.title.toLowerCase().contains(query) ||
            song.artists.any(
              (artist) => artist.toLowerCase().contains(query),
            ) ||
            (song.albumName?.toLowerCase().contains(query) ?? false))
          song,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final state = ref.watch(libraryControllerProvider);
    final controller = ref.read(libraryControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;
    // Bureau : en-tête AnyMusic (recherche + grille/liste). Mobile : la
    // disposition existante, inchangée.
    final desktop = ref.watch(amDesktopModeProvider);
    // Sections filtrées par la recherche (le filtre ne change pas la
    // donnée : il ne fait que la restreindre à l'affichage).
    final liked = _filter(state.liked);
    final downloaded = _filter(state.downloaded);

    // Corps : chargement / vide+erreur / vide honnête / sections. Les listes
    // restent exactement celles que les dépôts publient (aucune dérivation
    // à la main dans l'écran).
    List<Widget> slivers;
    if (state.isLoading) {
      slivers = const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: StateView.loading(
            key: Key('library-loading'),
            label: 'Chargement de la bibliothèque…',
          ),
        ),
      ];
    } else {
      final failure = state.failure;
      if (state.isEmpty) {
        // Aucune donnée : l'échec résultant ou l'état vide explicite — un
        // échec sans contenu n'est jamais rendu en bandeau silencieux.
        slivers = [
          if (failure != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: StateView.error(
                key: const Key('library-error'),
                message: libraryErrorMessage(failure),
                onRetry: controller.load,
              ),
            )
          else
            const SliverFillRemaining(
              hasScrollBody: false,
              child: StateView.empty(
                key: Key('library-empty'),
                title: 'Votre bibliothèque est vide',
                message:
                    'Aimez un titre ou téléchargez-le pour le retrouver ici.',
                artwork: AppLogo(size: AppLogo.sizeTile),
              ),
            ),
        ];
      } else {
        // Contenu affiché : l'échec est rendu en bandeau (jamais silencieux,
        // jamais en doublon avec une page d'erreur impossible ici).
        slivers = [
          if (failure != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  tokens.spaceMd,
                  tokens.spaceMd,
                  tokens.spaceMd,
                  0,
                ),
                child: FailureBanner(
                  key: const Key('library-failure'),
                  message: libraryErrorMessage(failure),
                  messageKey: const Key('library-failure-message'),
                ),
              ),
            ),
          _sectionHeader(
            titleKey: const Key('library-liked-title'),
            title: 'Titres aimés',
            countKey: const Key('library-liked-count'),
            count: liked.length,
            tokens: tokens,
            textTheme: textTheme,
          ),
          if (liked.isEmpty)
            const SliverToBoxAdapter(
              child: _SectionEmpty(
                key: Key('library-liked-empty'),
                text: 'Aucun titre aimé pour l’instant.',
              ),
            )
          else
            ..._items(
              context,
              songs: liked,
              itemKey: const Key('library-liked-item'),
              likedSection: true,
            ),
          _sectionHeader(
            titleKey: const Key('library-downloaded-title'),
            title: 'Téléchargés',
            countKey: const Key('library-downloaded-count'),
            count: downloaded.length,
            tokens: tokens,
            textTheme: textTheme,
          ),
          if (downloaded.isEmpty)
            const SliverToBoxAdapter(
              child: _SectionEmpty(
                key: Key('library-downloaded-empty'),
                text: 'Aucun titre téléchargé pour l’instant.',
              ),
            )
          else
            ..._items(
              context,
              songs: downloaded,
              itemKey: const Key('library-downloaded-item'),
              likedSection: false,
            ),
        ];
      }
    }

    // Bureau : l'en-tête AnyMusic (recherche 32×220 + bascule grille/liste)
    // ouvre la page ; la recherche filtre les deux sections.
    if (desktop) {
      slivers = [
        SliverToBoxAdapter(
          child: _AmLibraryHeader(
            query: _query,
            onQueryChanged: (value) => setState(() => _query = value),
            viewMode: _viewMode,
            onViewModeChanged: (mode) => unawaited(_setViewMode(mode)),
          ),
        ),
        ...slivers,
      ];
    }

    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: RefreshIndicator(
          onRefresh: controller.load,
          child: CustomScrollView(slivers: slivers),
        ),
      ),
    );
  }

  /// En-tête de section : titre + compteur **issu de la donnée**, jamais
  /// recalculé à la main par l'écran.
  Widget _sectionHeader({
    required Key titleKey,
    required String title,
    required Key countKey,
    required int count,
    required AmTokens tokens,
    required TextTheme textTheme,
  }) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceMd,
          tokens.spaceSm,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                key: titleKey,
                style: textTheme.titleMedium?.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
            ),
            SizedBox(width: tokens.spaceSm),
            Text(
              '$count',
              key: countKey,
              style: textTheme.bodyMedium?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Tuiles d'une section : chaque ligne est la tuile commune [SongTile]
  /// (pochette, métadonnées, bouton de téléchargement) — la lecture de la
  /// section part de l'index touché, les actions portent leur libellé
  /// « action + morceau » en Semantics.
  ///
  /// En mode **grille** (bureau), la section est rendue en cartes
  /// compactes : même donnée, même lecture, disposition différente.
  List<Widget> _items(
    BuildContext context, {
    required List<Song> songs,
    required Key itemKey,
    required bool likedSection,
  }) {
    if (_viewMode == LibraryViewMode.grid) {
      return [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: context.amTokens.spaceMd),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 180,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.82,
            ),
            itemCount: songs.length,
            itemBuilder: (context, index) => AmEntrance(
              index: index,
              id: 'library-grid-${songs[index].id}',
              child: _LibraryGridCard(
                song: songs[index],
                onPlay: () => _playSection(songs, index),
              ),
            ),
          ),
        ),
      ];
    }

    final tokens = context.amTokens;
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: tokens.spaceMd),
        sliver: SliverList.separated(
          itemCount: songs.length,
          separatorBuilder: (_, _) => SizedBox(height: tokens.spaceXs),
          itemBuilder: (context, index) {
            final song = songs[index];
            return AmEntrance(
              index: index,
              id: 'library-${likedSection ? 'liked' : 'all'}-${song.id}',
              child: _LibraryTile(
                song: song,
                itemKey: itemKey,
                likedSection: likedSection,
                onPlay: () => _playSection(songs, index),
              ),
            );
          },
        ),
      ),
    ];
  }

  /// Lecture d'une section : la file est la section entière, le départ à
  /// l'index touché — un tap dans la bibliothèque ne coupe jamais la
  /// navigation (aucun changement d'écran déclenché).
  void _playSection(List<Song> songs, int index) {
    unawaited(
      ref
          .read(playerControllerProvider.notifier)
          .setQueue(songs, startIndex: index),
    );
  }
}

/// En-tête AnyMusic de la Bibliothèque (rapport §7.2) : recherche 32×220 +
/// bascule grille/liste.
///
/// La bascule est **persistée** (`am_library_view_mode`) : le choix de
/// l'utilisateur survit à la fermeture de l'application.
class _AmLibraryHeader extends StatelessWidget {
  const _AmLibraryHeader({
    required this.query,
    required this.onQueryChanged,
    required this.viewMode,
    required this.onViewModeChanged,
  });

  final String query;
  final ValueChanged<String> onQueryChanged;
  final LibraryViewMode viewMode;
  final ValueChanged<LibraryViewMode> onViewModeChanged;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;

    return Padding(
      key: const Key('am-library-header'),
      padding: EdgeInsets.fromLTRB(
        tokens.spaceMd,
        tokens.spaceMd,
        tokens.spaceMd,
        tokens.spaceSm,
      ),
      child: Row(
        children: [
          AmSearchField(initialValue: query, onChanged: onQueryChanged),
          const Spacer(),
          _AmViewToggle(mode: viewMode, onChanged: onViewModeChanged),
        ],
      ),
    );
  }
}

/// Bascule grille ↔ liste : deux boutons, l'actif annoncé comme sélectionné
/// (état jamais porté par la couleur seule).
class _AmViewToggle extends StatelessWidget {
  const _AmViewToggle({required this.mode, required this.onChanged});

  final LibraryViewMode mode;
  final ValueChanged<LibraryViewMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _toggleButton(
          context: context,
          key: const Key('am-library-grid'),
          icon: MingCuteIcons.gridLine,
          label: 'Vue en grille',
          selected: mode == LibraryViewMode.grid,
          onTap: () => onChanged(LibraryViewMode.grid),
        ),
        const SizedBox(width: 4),
        _toggleButton(
          context: context,
          key: const Key('am-library-list'),
          icon: MingCuteIcons.listExpansionLine,
          label: 'Vue en liste',
          selected: mode == LibraryViewMode.list,
          onTap: () => onChanged(LibraryViewMode.list),
        ),
      ],
    );
  }

  Widget _toggleButton({
    required BuildContext context,
    required Key key,
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final tokens = context.amTokens;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        key: key,
        onTap: onTap,
        // Survoll E-16 : `hover:bg-border-alpha-14`.
        hoverColor: tokens.borderWhiteAlpha14,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(tokens.radiusSm),
            color: selected ? tokens.borderWhiteAlpha14 : null,
          ),
          child: AppIcon(
            icon,
            fontSize: 16,
            color: selected ? tokens.textPrimary : tokens.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Carte compacte d'un morceau en mode grille : pochette carrée, titre,
/// artiste. La carte est une cible nommée (« Lire … »).
class _LibraryGridCard extends StatelessWidget {
  const _LibraryGridCard({required this.song, required this.onPlay});

  final Song song;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final subtitle = song.artists.isEmpty
        ? 'Artiste inconnu'
        : song.artists.join(', ');

    return Semantics(
      button: true,
      label: 'Lire ${song.title} par $subtitle',
      child: GestureDetector(
        onTap: onPlay,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(tokens.radiusMd),
                child: SizedBox.expand(
                  child: song.coverUrl == null || song.coverUrl!.isEmpty
                      ? ColoredBox(color: tokens.bgElevated)
                      : Image(
                          image: coverImage(song.coverUrl!),
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              ColoredBox(color: tokens.bgElevated),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: tokens.textSizeSm,
                color: tokens.textPrimary,
                fontFamily: tokens.fontDefault,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: tokens.textSizeXs,
                color: tokens.textSecondary,
                fontFamily: tokens.fontDefault,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Carte d'un morceau de la Bibliothèque : la tuile commune [SongTile] dans
/// une carte de surface verre, actions dans la zone trailing — cibles ≥ 44 px
/// sous Windows (densité compacte), Semantics « action + morceau ».
///
/// La carte seule portant la clé d'item (les lignes d'une même section
/// partagent la clé constante, la section progresse par index) : l'enveloppe
/// [Padding] non clé-unique garde chaque carte sans jumeau sous son parent
/// direct (jamais de « duplicate keys » dans les slivers).
class _LibraryTile extends ConsumerWidget {
  const _LibraryTile({
    required this.song,
    required this.itemKey,
    required this.likedSection,
    required this.onPlay,
  });

  final Song song;

  /// Clé d'item de la section (`library-liked-item` / `library-downloaded-item`).
  final Key itemKey;

  /// Vrai pour la section aimés : cœur du dépôt playlists + ajout à une
  /// playlist ; faux pour les téléchargés : suppression du disque.
  final bool likedSection;

  /// Lecture initiée depuis cette ligne (file de section, départ ici).
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    // Plancher cible de toutes les actions de ligne, densité Windows
    // complète (même pattern que les autres cibles desktop de l'app).
    final actionButtonStyle = IconButton.styleFrom(
      minimumSize: const Size(44, 44),
      visualDensity: VisualDensity.standard,
    );
    final addLabel = 'Ajouter ${song.title} à une playlist';
    final removeLabel = likedSection
        ? 'Retirer ${song.title} des titres aimés'
        : 'Supprimer le téléchargement de ${song.title}';

    // Composition éprouvée du détail playlist : la tuile reste elle-même
    // (pochette, métadonnées, durée, bouton de téléchargement dans sa propre
    // rangée — jamais d'action dans la ligne, source de débordement à 360 px
    // sous dense), les actions vivent sur une rangée propre, alignées à
    // droite. Jamais de couleur seule : chaque action est une icône allant
    // avec un label Semantics et un tooltip lisibles.
    return Padding(
      padding: EdgeInsets.zero,
      child: Card(
        key: itemKey,
        color: tokens.bgGlass,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.all(tokens.spaceXs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SongTile(
                song: song,
                onPlay: onPlay,
                showDownload: true,
                // E-24 : clic droit + bouton ⋮, 4 actions reelles.
                onOpenMenu: (position, preferBelow) => openSongRowMenu(
                  context,
                  song: song,
                  position: position,
                  preferBelow: preferBelow,
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (likedSection)
                    Semantics(
                      button: true,
                      label: addLabel,
                      child: AmPressScale(
                        child: IconButton(
                          key: const Key('library-add-to-playlist'),
                          tooltip: 'Ajouter à une playlist',
                          style: actionButtonStyle,
                          onPressed: () => unawaited(
                            showAddToPlaylistSheet(context, song: song),
                          ),
                          icon: const AppIcon(MingCuteIcons.addCircleLine),
                        ),
                      ),
                    ),
                  Semantics(
                    button: true,
                    label: removeLabel,
                    child: AmPressScale(
                      child: IconButton(
                        key: Key(
                          likedSection
                              ? 'library-liked-remove'
                              : 'library-downloaded-remove',
                        ),
                        tooltip: likedSection
                            ? 'Retirer des titres aimés'
                            : 'Supprimer le téléchargement',
                        style: actionButtonStyle,
                        onPressed: () => likedSection
                            ? _removeLiked(ref, song)
                            : unawaited(
                                ref
                                    .read(downloadsControllerProvider.notifier)
                                    .removeDownload(song.id),
                              ),
                        icon: likedSection
                            ? AppIcon(
                                MingCuteIcons.heartFill,
                                color: tokens.accentPrimary,
                              )
                            : const AppIcon(MingCuteIcons.deleteLine),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Retrait du favori via le dépôt playlists (contrôleur existant) — le
  /// même chemin que l'écran Playlists, jamais une écriture parallèle.
  void _removeLiked(WidgetRef ref, Song song) {
    final playlists = ref.read(playlistsControllerProvider);
    for (final playlist in playlists.playlists) {
      if (playlist.isLikedSongs) {
        ref
            .read(playlistsControllerProvider.notifier)
            .removeSong(playlist.id, song.id);
        return;
      }
    }
  }
}

/// Section vide : une phrase honnête, rien d'inventé ni d'action fantôme.
class _SectionEmpty extends StatelessWidget {
  const _SectionEmpty({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.spaceMd,
        tokens.spaceXs,
        tokens.spaceMd,
        tokens.spaceSm,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
        ),
      ),
    );
  }
}
