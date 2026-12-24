/// Fiche artiste (refonte Liquid Glass 2026-10-20, tâche 9) — route
/// `/artist/:id` de haut niveau, son propre chrome en verre.
///
/// Source unique [artistControllerProvider] (famille sur le dépôt du
/// catalogue) : chargement, échec typé (bandeau d'état + « Réessayer » =
/// invalidation de la famille) et fiche réelle. Le contenu n'est JAMAIS
/// inventé : la bio n'est rendue que si le dépôt en porte une ; l'image est
/// repliée sur le logo AnyMusic tant que l'URL manque ou échoue ; aucun
/// « écran Album » n'existe ici (décision commanditaire, spec §8).
///
/// **Chrome** : [GlassScaffold] + [GlassAppBar] avec retour (clé
/// `artist-back`), mêmes mécaniques que le détail de playlist (T7) — les
/// contrôles de barre sont des widgets standards non réfractifs.
///
/// **Morceaux** : la [SongTile] du kit (`showDownload: true`) ; le tap lance
/// la file de la fiche entière (`setQueue(detail.songs, startIndex)`) puis
/// pousse `/player`. L'en-tête porte « Télécharger les morceaux » →
/// [DownloadsNotifier.downloadAll] (file séquentielle + Annulation, pattern
/// du détail playlist) ; l'état de file est lu par `select` — jamais de
/// rebuild global à chaque chunk (spec §10).
///
/// Sémantique et cibles : chaque action est un rôle `button` avec libellé
/// « action + morceau », cible ≥ 44 px (densité standard, pattern du fix T5) ;
/// largeurs 360 / 800 / 1440 px sans débordement ; aucune animation ajoutée.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/artist/artist_controller.dart';
import 'package:anymusic/features/artist/liked_artists_controller.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:anymusic/features/artist/presentation/lucid_artist_view.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart'
    show showAddSongsToPlaylistSheet;

import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/app/am_background_source.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/am_page_background.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Plancher de cible ≥ 44 px des contrôles d'en-tête : sous Windows la
/// densité compacte (−8 px) réduit une icône nue à 40 px mesurés (rouge du
/// round T6) — `minimumSize` + densité standard, pattern des écrans T7.
final ButtonStyle _iconButtonTargetStyle = IconButton.styleFrom(
  minimumSize: const Size(44, 44),
  visualDensity: VisualDensity.standard,
);

/// Fiche de l'artiste [artistId] — route de haut niveau `/artist/:id`.
class ArtistScreen extends ConsumerWidget {
  const ArtistScreen({super.key, required this.artistId});

  /// Identifiant de l'artiste affiché.
  final String artistId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(artistControllerProvider(artistId));
    // Présence du mini-lecteur : suivi de l'état lecture (spec mini-lecteur
    // 2026-10-25 — partout sauf /player ; sans morceau, pas de barre).
    final hasMini = ref.watch(playerControllerProvider).song != null;

    // Bureau : la coquille porte déjà fond, retour et lecteur.
    if (LucidShellScope.isActive(context)) {
      return Material(
        key: const Key('artist-screen'),
        type: MaterialType.transparency,
        child: _Body(artistId: artistId, state: detail),
      );
    }

    // Écran de HAUT niveau : il porte son propre chrome en verre (refonte
    // T6, spec §3). `Material(transparency)` : ancêtre d'encrage des
    // contrôles standards du corps, sans jamais peindre de fond.
    return Material(
      key: const Key('artist-screen'),
      type: MaterialType.transparency,
      child: GlassScaffold(
        // `false` : le corps commence SOUS la barre titre (pattern du détail
        // de playlist T7 — le corps du détail doit être sous la `GlassAppBar`).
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
          leading: Material(
            type: MaterialType.transparency,
            child: AmPressScale(
              child: IconButton(
                key: const Key('artist-back'),
                tooltip: 'Retour',
                style: _iconButtonTargetStyle,
                onPressed: () => _back(context),
                icon: const AppIcon(MingCuteIcons.arrowLeftLine),
              ),
            ),
          ),
          // La barre reste discrète : titre = nom de l'artiste uniquement
          // s'il est connu, jamais un nom de substitution décoratif.
          title: Text(detail.value?.name ?? 'Artiste', style: AppText.h3),
        ),
        // Le corps est positionné par la coquille de pages (hauteur de barre
        // annoncée avec `extendBody: false`) : l'encart `padding.top` de
        // MediaQuery est retiré pour que la `SafeArea` du corps n'ajoute
        // jamais le décalage une seconde fois (pattern du détail de playlist).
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
                        child: SafeArea(
                          child: _Body(artistId: artistId, state: detail),
                        ),
                      ),
                    ),
                    const SafeArea(top: false, child: MiniPlayer()),
                  ],
                )
              : SafeArea(
                  child: _Body(artistId: artistId, state: detail),
                ),
        ),
      ),
    );
  }

  /// Retour vers la branche d'origine : pop quand une page est au-dessus
  /// (recherche, playlists, lecteur…) ; deep link direct → retour honnête à
  /// la liste des playlists, jamais un cul-de-sac (pattern du détail de
  /// playlist, T7).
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
    // Montage sans routeur (harnais de composant) : l'écran a été poussé
    // localement ou rien à dépiler — `maybePop` ne ment jamais.
    Navigator.maybePop(context);
  }
}

/// Corps de la fiche : en-tête (image, nom, bio), file de téléchargement,
/// bouton « Lire / Télécharger les morceaux » et liste des morceaux.
class _Body extends ConsumerWidget {
  const _Body({required this.artistId, required this.state});

  /// Identifiant de l'artiste, pour relire la famille au « Réessayer ».
  final String artistId;

  /// [AsyncValue] de la fiche, à disposition multi-cas.
  final AsyncValue<ArtistDetail> state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;

    // Trois états frontaliers, disjoints dans cet ordre : la fiche (chargée
    // ou conservée pendant un rechargement) d'abord, puis l'échec typé
    // (réessai = invalidation), enfin le premier chargement sans contenu.
    final value = state.value;
    if (value != null) {
      return value.topSongs.isEmpty
          ? const Center(
              child: StateView.empty(
                key: Key('artist-empty'),
                title: 'Aucun morceau',
                message: "Cet artiste n'expose aucun morceau vedette.",
              ),
            )
          : _success(context, ref, value, tokens);
    }
    final error = state.error;
    if (error != null) {
      return Center(
        child: StateView.error(
          key: const Key('artist-error'),
          message: artistErrorMessage(error),
          onRetry: () => ref.invalidate(artistControllerProvider(artistId)),
        ),
      );
    }
    // Premier chargement : aucun contenu qui n'existe pas encore (chargement
    // en état visible, jamais une fausse fiche).
    return const Center(
      child: StateView.loading(
        key: Key('artist-loading'),
        label: "Chargement de l'artiste…",
      ),
    );
  }

  Widget _success(
    BuildContext context,
    WidgetRef ref,
    ArtistDetail detail,
    AmTokens tokens,
  ) {
    final songs = detail.topSongs;
    // File d'attente de téléchargement, lue par `select` : le rebuild ne se
    // produit qu'au changement d'état de la file (jamais à chaque chunk).
    final queue = ref.watch(
      downloadsControllerProvider.select((state) => state.queue),
    );
    final isLiked = ref
        .watch(likedArtistsControllerProvider)
        .any((a) => a.id == detail.id);

    if (LucidShellScope.isActive(context)) {
      return LucidArtistView(
        detail: detail,
        avatar: _ArtistAvatar(
          imageUrl: detail.imageUrl,
          size: LucidPageBanner.artworkSide,
        ),
        notices: [if (queue != null) _QueueIndicator(queue: queue)],
      );
    }

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.all(tokens.spaceMd),
          sliver: SliverList.list(
            children: [
              // En-tête : image (repli logo), nom, bio si fournie.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ArtistAvatar(imageUrl: detail.imageUrl, size: tokens.size56),
                  SizedBox(width: tokens.spaceSm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          detail.name,
                          key: const Key('artist-name'),
                          maxLines: 2,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: tokens.textPrimary),
                        ),
                        SizedBox(height: tokens.spaceXs),
                        Text(
                          songs.length <= 1
                              ? '${songs.length} morceau'
                              : '${songs.length} morceaux',
                          key: const Key('artist-count'),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: tokens.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (detail.bio case final bio? when bio.isNotEmpty) ...[
                SizedBox(height: tokens.spaceMd),
                Text(
                  bio,
                  key: const Key('artist-bio'),
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: tokens.textSecondary),
                ),
              ],
              SizedBox(height: tokens.spaceMd),
              // Rangée d'actions : Lecture, Aléatoire, Ajouter, Cœur.
              SizedBox(height: tokens.spaceMd),
              Wrap(
                spacing: tokens.spaceSm,
                runSpacing: tokens.spaceSm,
                children: [
                  FilledButton.icon(
                    key: const Key('artist-play'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      visualDensity: VisualDensity.standard,
                      backgroundColor: tokens.accentPrimary,
                      foregroundColor: tokens.btnPrimaryText,
                    ),
                    onPressed: () => unawaited(
                      ref
                          .read(playerControllerProvider.notifier)
                          .setQueue(songs),
                    ),
                    icon: const AppIcon(MingCuteIcons.playFill),
                    label: const Text('Lecture'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('artist-shuffle'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      visualDensity: VisualDensity.standard,
                      foregroundColor: tokens.accentPrimary,
                      side: BorderSide(color: tokens.borderPrimary),
                    ),
                    onPressed: () {
                      final shuffled = List<Song>.from(songs)
                        ..shuffle(math.Random());
                      ref
                          .read(playerControllerProvider.notifier)
                          .setShuffle(true);
                      ref
                          .read(playerControllerProvider.notifier)
                          .setQueue(shuffled);
                    },
                    icon: const AppIcon(MingCuteIcons.shuffleLine),
                    label: const Text('Aléatoire'),
                  ),
                  OutlinedButton.icon(
                    key: const Key('artist-add'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      visualDensity: VisualDensity.standard,
                      foregroundColor: tokens.accentPrimary,
                      side: BorderSide(color: tokens.borderPrimary),
                    ),
                    onPressed: () =>
                        showAddSongsToPlaylistSheet(context, songs: songs),
                    icon: const AppIcon(MingCuteIcons.addLine),
                    label: const Text('Ajouter'),
                  ),
                  AmPressScale(
                    child: IconButton(
                      key: const Key('artist-like'),
                      style: IconButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        visualDensity: VisualDensity.standard,
                      ),
                      onPressed: () => ref
                          .read(likedArtistsControllerProvider.notifier)
                          .toggle(
                            LikedArtist(
                              id: detail.id,
                              name: detail.name,
                              imageUrl: detail.imageUrl,
                            ),
                          ),
                      icon: AppIcon(
                        isLiked
                            ? MingCuteIcons.heartFill
                            : MingCuteIcons.heartLine,
                        color: isLiked
                            ? tokens.accentPrimary
                            : tokens.textSecondary,
                      ),
                      tooltip: isLiked
                          ? 'Retirer des artistes aimés'
                          : 'Ajouter aux artistes aimés',
                    ),
                  ),
                ],
              ),
              SizedBox(height: tokens.spaceMd),
              // File en cours : avancement (fait/total réel) + annulation
              // (pattern du détail playlist, T7).
              if (queue != null) ...[
                _QueueIndicator(queue: queue),
                SizedBox(height: tokens.spaceMd),
              ],
              Semantics(
                key: const Key('artist-download-semantics'),
                button: true,
                enabled: queue == null,
                label: 'Télécharger les morceaux de ${detail.name}',
                child: OutlinedButton.icon(
                  key: const Key('artist-download'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    visualDensity: VisualDensity.standard,
                    foregroundColor: tokens.accentPrimary,
                    side: BorderSide(color: tokens.borderPrimary),
                  ),
                  // Une seule file à la fois : pendant une file, la demande
                  // est neutralisée (le contrôleur l'ignore aussi).
                  onPressed: queue == null
                      ? () => ref
                            .read(downloadsControllerProvider.notifier)
                            .downloadAll(songs)
                      : null,
                  icon: const AppIcon(MingCuteIcons.downloadLine),
                  label: const Text('Télécharger les morceaux'),
                ),
              ),
              SizedBox(height: tokens.spaceMd),
              // Titres populaires : 5 premiers + "Tout afficher"
              if (songs.length > 5) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Titres populaires',
                      key: const Key('artist-popular-header'),
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(color: tokens.textPrimary),
                    ),
                    TextButton(
                      key: const Key('artist-show-all'),
                      onPressed: () {
                        // TODO: navigation vers liste complète
                      },
                      child: Text('Tout afficher'),
                    ),
                  ],
                ),
                for (var index = 0; index < 5; index++)
                  AmEntrance(
                    index: index,
                    id: 'artist-top-${songs[index].id}',
                    child: _ArtistSongTile(
                      song: songs[index],
                      position: index,
                      songs: songs,
                    ),
                  ),
              ] else ...[
                for (var index = 0; index < songs.length; index++)
                  AmEntrance(
                    index: index,
                    id: 'artist-all-${songs[index].id}',
                    child: _ArtistSongTile(
                      song: songs[index],
                      position: index,
                      songs: songs,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Tuile d'un morceau vedette : le tap lance la fiche entière en file
/// (`setQueue(detail.songs, startIndex: position)`) puis pousse `/player` —
/// la lecture commence avant la navigation, comme de la recherche (tâche 7).
class _ArtistSongTile extends StatelessWidget {
  const _ArtistSongTile({
    required this.song,
    required this.position,
    required this.songs,
  });

  final Song song;
  final int position;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    return Consumer(
      builder: (context, ref, _) {
        return SongTile(
          song: song,
          showDownload: true,
          onPlay: () {
            unawaited(
              ref
                  .read(playerControllerProvider.notifier)
                  .setQueue(songs, startIndex: position),
            );
            if (GoRouter.maybeOf(context) != null) {
              context.pushNamed('player');
            }
          },
          // E-24 : clic droit + bouton ⋮, 4 actions reelles.
          onOpenMenu: (position, preferBelow) => openSongRowMenu(
            context,
            song: song,
            position: position,
            preferBelow: preferBelow,
          ),
        );
      },
    );
  }
}

/// Indicateur de file du téléchargement de la fiche : compteurs réels
/// (traités / demandés) + annulation ≥ 44 px — pattern du détail playlist.
class _QueueIndicator extends ConsumerWidget {
  const _QueueIndicator({required this.queue});

  final DownloadQueueState queue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    return Row(
      key: const Key('artist-queue'),
      children: [
        AppIcon(
          MingCuteIcons.downloadFill,
          color: tokens.accentPrimary,
          semanticsLabel:
              'Téléchargement en file : ${queue.done} sur ${queue.total}',
        ),
        SizedBox(width: tokens.spaceSm),
        Expanded(
          child: Text(
            'File de téléchargement : ${queue.done} sur ${queue.total}',
            key: const Key('artist-queue-status'),
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: tokens.textSecondary),
          ),
        ),
        Semantics(
          key: const Key('artist-queue-cancel-semantics'),
          button: true,
          label: 'Annuler la file de téléchargement des morceaux',
          child: AmPressScale(
            child: IconButton(
              key: const Key('artist-queue-cancel'),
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

/// Avatar de l'artiste : `Image.network` décodée à la taille affichée
/// (`cacheWidth`), repli logo AnyMusic en chargement ou en erreur — jamais
/// une case blanche, jamais d'invention. Purement décoratif
/// ([ExcludeSemantics]) : le nom est affiché à côté.
class _ArtistAvatar extends StatelessWidget {
  const _ArtistAvatar({required this.imageUrl, required this.size});

  final String? imageUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final fallback = AppLogo(size: size);
    return ExcludeSemantics(
      child: KeyedSubtree(
        key: const Key('artist-image'),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(tokens.radiusSm),
          child: SizedBox(
            width: size,
            height: size,
            // Étirement honnête : l'image (carrée débordante) est contractée
            // en covers pleines.
            child: (imageUrl == null || imageUrl!.isEmpty)
                ? fallback
                : Image.network(
                    imageUrl!,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    cacheWidth: _cacheWidth(size, dpr),
                    filterQuality: FilterQuality.medium,
                    loadingBuilder: (context, child, progress) =>
                        progress == null ? child : fallback,
                    errorBuilder: (context, error, stackTrace) => fallback,
                  ),
          ),
        ),
      ),
    );
  }

  /// Largeur de décodage : au-delà des pixels réellement affichés, inutile
  /// de sur-échantillonner (même règle que le kit [SongCover]).
  static int _cacheWidth(double size, double devicePixelRatio) =>
      math.max((size * devicePixelRatio).round(), 1);
}

/// Message lisible d'un échec de fiche artiste — la table propre à
/// l'écran (comme `searchErrorMessage` en Recherche) : chaque [Failure]
/// typée a sa libellé déclarée, le repli ne cache jamais le code et
/// AUCUN libellé n'est construit hors de cette table.
@visibleForTesting
String artistErrorMessage(Object error) => switch (error) {
  NotFoundFailure() => 'Cet artiste est introuvable.',
  NoConnectionFailure() =>
    'Aucune connexion réseau. Vérifiez votre accès internet puis réessayez.',
  TimeoutFailure() => 'Le serveur ne répond pas. Réessayez dans un instant.',
  RateLimitedFailure() =>
    'Trop de requêtes. Patientez un instant avant de réessayer.',
  HttpFailure(:final status) =>
    'Erreur du serveur (HTTP $status). Réessayez plus tard.',
  InvalidJsonFailure() => 'Réponse illisible du serveur. Réessayez plus tard.',
  IncompleteDataFailure() =>
    'Réponse incomplète du serveur. Réessayez plus tard.',
  _ => 'Une erreur est survenue. Réessayez.',
};
