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

import 'package:anymusic/core/theme/app_tokens.dart';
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
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Écran Bibliothèque — contenu nu de la branche `/library`.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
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
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final state = ref.watch(libraryControllerProvider);
    final controller = ref.read(libraryControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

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
            count: state.liked.length,
            tokens: tokens,
            textTheme: textTheme,
          ),
          if (state.liked.isEmpty)
            const SliverToBoxAdapter(
              child: _SectionEmpty(
                key: Key('library-liked-empty'),
                text: 'Aucun titre aimé pour l’instant.',
              ),
            )
          else
            ..._tiles(
              context,
              songs: state.liked,
              itemKey: const Key('library-liked-item'),
              likedSection: true,
            ),
          _sectionHeader(
            titleKey: const Key('library-downloaded-title'),
            title: 'Téléchargés',
            countKey: const Key('library-downloaded-count'),
            count: state.downloaded.length,
            tokens: tokens,
            textTheme: textTheme,
          ),
          if (state.downloaded.isEmpty)
            const SliverToBoxAdapter(
              child: _SectionEmpty(
                key: Key('library-downloaded-empty'),
                text: 'Aucun titre téléchargé pour l’instant.',
              ),
            )
          else
            ..._tiles(
              context,
              songs: state.downloaded,
              itemKey: const Key('library-downloaded-item'),
              likedSection: false,
            ),
        ];
      }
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
    required AnymusicTokens tokens,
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
  List<Widget> _tiles(
    BuildContext context, {
    required List<Song> songs,
    required Key itemKey,
    required bool likedSection,
  }) {
    final tokens = AnymusicTokens.of(context);
    return [
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: tokens.spaceMd),
        sliver: SliverList.separated(
          itemCount: songs.length,
          separatorBuilder: (_, _) => SizedBox(height: tokens.spaceXs),
          itemBuilder: (context, index) {
            final song = songs[index];
            return _LibraryTile(
              song: song,
              itemKey: itemKey,
              likedSection: likedSection,
              onPlay: () => _playSection(songs, index),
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
    final tokens = AnymusicTokens.of(context);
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
        color: tokens.surfaceGlass,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.all(tokens.spaceXs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SongTile(song: song, onPlay: onPlay, showDownload: true),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (likedSection)
                    Semantics(
                      button: true,
                      label: addLabel,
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
                  Semantics(
                    button: true,
                    label: removeLabel,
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
                              color: tokens.goldAccent,
                            )
                          : const AppIcon(MingCuteIcons.deleteLine),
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
    final tokens = AnymusicTokens.of(context);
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
