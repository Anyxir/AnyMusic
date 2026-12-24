// Recherche d'artistes et de playlists : format téléphone, échec partiel et
// réponse en retard.
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

const _songs = [
  Song(id: 's0', title: 'Premier titre', artists: ['Routine']),
  Song(id: 's1', title: 'Second titre', artists: ['Routine']),
];

class _Catalog implements CatalogDiscovery {
  Future<Result<List<ArtistSummary>, Failure>> Function(String query) artists =
      (_) async => const Ok([ArtistSummary(id: 'a1', name: 'Routine')]);

  @override
  Future<Result<SearchPage, Failure>> search(
    String query, {
    int page = 0,
  }) async => const Ok(SearchPage(songs: _songs, total: 2, page: 0));

  @override
  Future<Result<List<ArtistSummary>, Failure>> searchArtists(String query) =>
      artists(query);

  @override
  Future<Result<List<PlaylistSummary>, Failure>> searchPlaylists(
    String query,
  ) async => const Ok([PlaylistSummary(id: 'p1', name: 'En route')]);

  @override
  Future<Result<Playlist, Failure>> playlist(String id) async =>
      Ok(Playlist(id: id, name: 'En route', songs: _songs));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> open(WidgetTester t, _Catalog catalog) async {
    t.view
      ..physicalSize = const Size(360, 740)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      appAtWithOverrides('/search', [
        searchRepositoryProvider.overrideWithValue(catalog),
      ]),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('search-field')), 'rout');
    await t.pump(kSearchDebounce);
    await t.pumpAndSettle();
  }

  shellTest('téléphone : filtres, playlist du catalogue et retour', (t) async {
    await open(t, _Catalog());
    expect(find.byType(SongTile), findsNWidgets(2));
    expect(t.takeException(), isNull);

    await t.tap(find.byKey(const Key('search-filter-playlists')));
    await t.pumpAndSettle();
    expect(find.byType(SongTile), findsNothing);
    await t.tap(find.byKey(const Key('search-playlist-p1')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('catalog-playlist-screen')), findsOneWidget);
    expect(find.text('2 morceaux'), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.tap(find.byKey(const Key('catalog-playlist-back')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('catalog-playlist-screen')), findsNothing);
    expect(t.takeException(), isNull);
  });

  shellTest('un échec côté artistes ne masque ni titres ni playlists', (
    t,
  ) async {
    final catalog = _Catalog()
      ..artists = (_) async => const Err(NoConnectionFailure());
    await open(t, catalog);
    expect(find.byType(SongTile), findsNWidgets(2));
    expect(find.byKey(const Key('search-error')), findsNothing);

    await t.tap(find.byKey(const Key('search-filter-artists')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('search-error')), findsOneWidget);
  });

  test('les artistes d une recherche dépassée sont ignorés', () async {
    final late = Completer<Result<List<ArtistSummary>, Failure>>();
    final catalog = _Catalog()
      ..artists = (query) => query == 'ancien'
          ? late.future
          : Future.value(const Ok([ArtistSummary(id: 'n', name: 'Nouveau')]));
    final container = ProviderContainer(
      overrides: [searchRepositoryProvider.overrideWithValue(catalog)],
    );
    addTearDown(container.dispose);
    container.listen(searchControllerProvider, (_, _) {});
    final controller = container.read(searchControllerProvider.notifier);
    const wait = Duration(milliseconds: 300);

    unawaited(controller.query('ancien'));
    await Future<void>.delayed(wait);
    // Les titres s'affichent sans attendre les artistes.
    var results = container.read(searchControllerProvider).value!;
    expect(results.page.songs, hasLength(2));
    expect(results.artists.isLoading, isTrue);

    unawaited(controller.query('nouveau'));
    await Future<void>.delayed(wait);
    late.complete(const Ok([ArtistSummary(id: 'v', name: 'Ancien')]));
    await Future<void>.delayed(Duration.zero);
    results = container.read(searchControllerProvider).value!;
    expect(results.query, 'nouveau');
    expect(results.artists.value!.single.id, 'n');
  });
}
