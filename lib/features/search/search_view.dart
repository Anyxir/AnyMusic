/// Recherche : un champ, des filtres (titres, artistes, playlists) et les
/// résultats en sections. « Tout » montre un aperçu de chaque type.
///
/// Les playlists de l'utilisateur dont le nom correspond passent avant
/// celles du catalogue.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/core/utils/search_text.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/features/search/search_history.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:anymusic/shared/widgets/lucid_song_table.dart';
import 'package:anymusic/shared/widgets/playlist_mosaic.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Morceaux montrés dans l'aperçu « Tout ».
const int _songPreview = 5;

enum _Filter {
  all('Tout', 'Aucun résultat'),
  songs('Titres', 'Aucun titre'),
  artists('Artistes', 'Aucun artiste'),
  playlists('Playlists', 'Aucune playlist');

  const _Filter(this.label, this.emptyTitle);

  final String label;
  final String emptyTitle;
}

class SearchView extends ConsumerStatefulWidget {
  const SearchView({super.key});

  @override
  ConsumerState<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends ConsumerState<SearchView> {
  final TextEditingController _field = TextEditingController();
  _Filter _filter = _Filter.all;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _query(String value) {
    unawaited(ref.read(searchControllerProvider.notifier).query(value));
    setState(() {});
  }

  void _clear() {
    _field.clear();
    _query('');
  }

  void _searchAgain(String value) {
    _field.text = value;
    _query(value);
    _remember();
  }

  /// Retient la recherche une fois validée ou suivie d'un choix, pas à
  /// chaque lettre tapée.
  void _remember() =>
      ref.read(searchHistoryProvider.notifier).add(_field.text).ignore();

  void _show(_Filter filter) => setState(() => _filter = filter);

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: TextField(
                  key: const Key('search-field'),
                  controller: _field,
                  onChanged: _query,
                  onSubmitted: (_) => _remember(),
                  textInputAction: TextInputAction.search,
                  style: AppText.body,
                  decoration: InputDecoration(
                    hintText: 'Titre, artiste ou playlist',
                    // `Icon` (et non `AppIcon`, simple texte) : centré dans
                    // l'emplacement du préfixe.
                    prefixIcon: const Icon(MingCuteIcons.search2Line, size: 20),
                    suffixIcon: _field.text.isEmpty
                        ? null
                        : IconButton(
                            key: const Key('search-clear'),
                            tooltip: 'Effacer',
                            onPressed: _clear,
                            icon: const Icon(MingCuteIcons.closeLine, size: 18),
                          ),
                  ),
                ),
              ),
            ),
          ),
          if (_field.text.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                0,
              ),
              child: Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final filter in _Filter.values)
                    _FilterChip(
                      key: Key('search-filter-${filter.name}'),
                      label: filter.label,
                      selected: filter == _filter,
                      onTap: () => _show(filter),
                    ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          Expanded(
            child: ref
                .watch(searchControllerProvider)
                .when(
                  data: _results,
                  loading: () =>
                      const StateView.loading(label: 'Recherche en cours…'),
                  error: (error, _) => _error(error),
                ),
          ),
        ],
      ),
    );
  }

  Widget _error(Object error) => StateView.error(
    key: const Key('search-error'),
    message: searchErrorMessage(error),
    onRetry: () => ref.read(searchControllerProvider.notifier).retry(),
  );

  Widget _results(SearchResults results) {
    if (results.query.isEmpty) {
      final history = ref.watch(searchHistoryProvider).value ?? const [];
      if (history.isNotEmpty) {
        return _History(history, onSearch: _searchAgain);
      }
      return const StateView.empty(
        title: 'Que voulez-vous écouter ?',
        message: 'Cherchez un titre, un artiste ou une playlist.',
        artwork: AppLogo(size: AppLogo.sizeTile),
      );
    }
    final all = _filter == _Filter.all;
    final showSongs = all || _filter == _Filter.songs;
    final showArtists = all || _filter == _Filter.artists;
    final showPlaylists = all || _filter == _Filter.playlists;

    final songs = showSongs ? results.page.songs : const <Song>[];
    final artists = showArtists
        ? results.artists.value ?? const <ArtistSummary>[]
        : const <ArtistSummary>[];
    final own = showPlaylists
        ? ref
              .watch(playlistsControllerProvider.select((s) => s.playlists))
              .where((p) => matchesSearch(results.query, [p.name]))
              .toList()
        : const <Playlist>[];
    final playlists = showPlaylists
        ? results.playlists.value ?? const <PlaylistSummary>[]
        : const <PlaylistSummary>[];

    if (songs.isEmpty && artists.isEmpty && own.isEmpty && playlists.isEmpty) {
      final remote = <AsyncValue<Object>>[
        if (showArtists) results.artists,
        if (showPlaylists) results.playlists,
      ];
      if (remote.any((r) => r.isLoading)) {
        return const StateView.loading(label: 'Recherche en cours…');
      }
      final failed = remote.where((r) => r.hasError).firstOrNull;
      if (failed != null) return _error(failed.error!);
      return StateView.empty(
        key: const Key('search-empty'),
        title: _filter.emptyTitle,
        message: 'Rien ne correspond à « ${results.query} ».',
        artwork: const AppLogo(size: AppLogo.sizeTile),
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth - 2 * AppSpacing.lg;
        // Mêmes cartes d'environ 190 px que la page Playlists.
        final columns = math.max(2, (width / 190).floor());
        final cardWidth = (width - (columns - 1) * AppSpacing.md) / columns;
        // Aperçu : une rangée, deux sur téléphone.
        final preview = columns == 2 ? 4 : columns;
        int shown(int count) => all ? math.min(count, preview) : count;

        Widget cards(int count, Widget Function(int i) card) => SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverGrid.builder(
            itemCount: shown(count),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisExtent: cardWidth + LucidMediaCard.textHeight,
              crossAxisSpacing: AppSpacing.md,
              mainAxisSpacing: AppSpacing.md,
            ),
            itemBuilder: (context, i) => card(i),
          ),
        );

        final playlistCount = own.length + playlists.length;
        return CustomScrollView(
          key: ValueKey((_filter, results.query)),
          slivers: [
            if (songs.isNotEmpty) ...[
              if (all)
                _Heading(
                  'Titres',
                  onShowAll: songs.length > _songPreview
                      ? () => _show(_Filter.songs)
                      : null,
                ),
              _songList(
                context,
                all ? songs.take(_songPreview).toList() : songs,
              ),
            ],
            if (artists.isNotEmpty) ...[
              if (all)
                _Heading(
                  'Artistes',
                  onShowAll: artists.length > preview
                      ? () => _show(_Filter.artists)
                      : null,
                ),
              cards(artists.length, (i) => _artistCard(artists[i], i)),
            ],
            if (playlistCount > 0) ...[
              if (all)
                _Heading(
                  'Playlists',
                  onShowAll: playlistCount > preview
                      ? () => _show(_Filter.playlists)
                      : null,
                ),
              cards(
                playlistCount,
                (i) => i < own.length
                    ? _ownPlaylistCard(own[i], i)
                    : _playlistCard(playlists[i - own.length], i),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
          ],
        );
      },
    );
  }

  Widget _songList(BuildContext context, List<Song> songs) {
    if (LucidShellScope.isActive(context)) {
      return LucidSongTable(
        sliver: SliverFixedExtentList.builder(
          itemExtent: LucidSongRow.height,
          itemCount: songs.length,
          itemBuilder: (context, i) => LucidSongRow(
            key: ValueKey(songs[i].id),
            song: songs[i],
            index: i,
            entranceId: 'search-${songs[i].id}',
            onPlay: () => _playSong(songs[i], openPlayer: false),
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      sliver: SliverList.builder(
        itemCount: songs.length,
        itemBuilder: (context, i) => AmEntrance(
          index: i,
          id: 'search-${songs[i].id}',
          child: SongTile(
            song: songs[i],
            onPlay: () => _playSong(songs[i], openPlayer: true),
            showDownload: true,
            onOpenMenu: (anchor) =>
                openSongRowMenu(context, song: songs[i], anchor: anchor),
          ),
        ),
      ),
    );
  }

  Widget _artistCard(ArtistSummary artist, int index) => AmEntrance(
    index: index,
    id: 'search-artist-${artist.id}',
    child: LucidMediaCard(
      key: Key('search-artist-${artist.id}'),
      artwork: (side) => ClipOval(
        child: SongCover(url: artist.imageUrl, size: side, radius: side / 2),
      ),
      title: artist.name,
      subtitle: 'Artiste',
      onTap: () {
        _remember();
        openArtistPage(context, artist.id);
      },
    ),
  );

  Widget _ownPlaylistCard(Playlist playlist, int index) => AmEntrance(
    index: index,
    id: 'search-own-${playlist.id}',
    child: LucidMediaCard(
      key: Key('search-own-playlist-${playlist.id}'),
      artwork: (side) => PlaylistMosaic(playlist: playlist, size: side),
      title: playlist.name,
      subtitle: 'Votre playlist',
      onTap: () {
        _remember();
        context.pushNamed('playlist', pathParameters: {'id': playlist.id});
      },
    ),
  );

  Widget _playlistCard(PlaylistSummary playlist, int index) => AmEntrance(
    index: index,
    id: 'search-playlist-${playlist.id}',
    child: LucidMediaCard(
      key: Key('search-playlist-${playlist.id}'),
      artwork: (side) => SongCover(url: playlist.coverUrl, size: side),
      title: playlist.name,
      subtitle: 'Playlist',
      onTap: () {
        _remember();
        context.pushNamed(
          'catalog-playlist',
          pathParameters: {'id': playlist.id},
        );
      },
    ),
  );

  /// La lecture démarre avant l'ouverture du lecteur (téléphone) : son
  /// chargement est visible tout de suite. En bureau, la barre du lecteur
  /// suffit.
  void _playSong(Song song, {required bool openPlayer}) {
    _remember();
    unawaited(ref.read(playerControllerProvider.notifier).playSong(song));
    if (openPlayer && GoRouter.maybeOf(context) != null) {
      unawaited(context.pushNamed('player'));
    }
  }
}

/// Recherches récentes, à la place de l'invite quand le champ est vide.
class _History extends ConsumerWidget {
  const _History(this.queries, {required this.onSearch});

  final List<String> queries;
  final ValueChanged<String> onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.read(searchHistoryProvider.notifier);
    return CustomScrollView(
      key: const Key('search-history'),
      slivers: [
        _Heading(
          'Recherches récentes',
          actionLabel: 'Tout effacer',
          onShowAll: () => history.clear().ignore(),
        ),
        SliverList.builder(
          itemCount: queries.length,
          itemBuilder: (context, i) => ListTile(
            key: ValueKey('search-history-${queries[i]}'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
            ),
            leading: const Icon(MingCuteIcons.search2Line, size: 20),
            title: Text(
              queries[i],
              style: AppText.body,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: 'Retirer « ${queries[i]} »',
              onPressed: () => history.remove(queries[i]).ignore(),
              icon: const Icon(MingCuteIcons.closeLine, size: 18),
            ),
            onTap: () => onSearch(queries[i]),
          ),
        ),
      ],
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: Pressable(
      onTap: onTap,
      // Cible de 44 px, pastille de 36.
      builder: (context, highlighted) => SizedBox(
        height: AppSizes.minTarget,
        child: Center(
          widthFactor: 1,
          child: AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.normal),
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            decoration: BoxDecoration(
              color: selected
                  ? AppPalette.gold
                  : highlighted
                  ? AppPalette.goldSubtle
                  : const Color(0x17F5F2EC),
              borderRadius: AppRadius.brSm,
              border: Border.all(
                color: selected
                    ? AppPalette.gold
                    : highlighted
                    ? AppGlass.rimHighlighted
                    : AppGlass.rim,
              ),
            ),
            // Pas d'`alignment` : la pastille prendrait toute la largeur.
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: AppText.label.copyWith(
                  color: selected
                      ? AppPalette.textOnGold
                      : AppPalette.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(
    this.title, {
    this.onShowAll,
    this.actionLabel = 'Tout afficher',
  });

  final String title;
  final String actionLabel;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.lg,
      AppSpacing.md,
      AppSpacing.lg,
      AppSpacing.md,
    ),
    sliver: SliverToBoxAdapter(
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: AppText.h2),
            ),
          ),
          if (onShowAll != null)
            TextButton(onPressed: onShowAll, child: Text(actionLabel)),
        ],
      ),
    ),
  );
}

/// Message d'erreur lisible pour un échec typé ; repli générique pour tout
/// objet non classé — le code du `Failure` n'est jamais inventé ni caché.
String searchErrorMessage(Object error) => switch (error) {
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
  NotFoundFailure() => 'Ressource introuvable.',
  SearchCancelledFailure() => 'Recherche annulée.',
  _ => 'Une erreur est survenue. Réessayez.',
};
