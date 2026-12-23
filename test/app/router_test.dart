// Tests du routeur T6 (refonte Liquid Glass) : cinq branches, démarrage sur
// Playlists, `/` redirigé, 404 ramenant aux playlists, branche conservée,
// route de haut niveau `/playlist/:id` passée par le routeur (plus de
// `Navigator.push` local) avec retour par la barre de navigation.
// T9 : route `/artist/:id` de haut niveau — deep link, navigation réelle
// depuis un lien artiste (aucun stub), retour contextuel (pop si canPop,
// sinon la branche d'origine).
import 'dart:async';

import 'package:anymusic/app/composition.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/artist/presentation/artist_screen.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/search/presentation/search_screen.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/features/settings/presentation/settings_screen.dart';
import 'package:anymusic/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../features/downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import '../features/player/fake_playback_engine.dart';
import '../helpers/app.dart';

void main() {
  shellTest('démarre sur Playlists, cinq destinations, plus d Accueil', (
    t,
  ) async {
    await t.pumpWidget(app());
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(find.byKey(const Key('nav-home')), findsNothing);
    for (final key in const [
      'nav-search',
      'nav-library',
      'nav-playlists',
      'nav-downloads',
      'nav-settings',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
  });

  shellTest('navigation entre les 5 branches conserve la branche', (t) async {
    await t.pumpWidget(app());
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    await t.tap(find.byKey(const Key('nav-library')));
    await t.pumpAndSettle();
    expect(find.byType(LibraryScreen), findsOneWidget);
    await t.tap(find.byKey(const Key('nav-playlists')));
    await t.pumpAndSettle();
    // Retour possible, branche conservée.
    expect(find.byType(PlaylistsScreen), findsOneWidget);
  });

  shellTest('`/` redirige vers `/playlists`', (t) async {
    await t.pumpWidget(appAt('/'));
    await t.pumpAndSettle();
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('route inconnue -> 404 lisible + retour playlists', (t) async {
    await t.pumpWidget(appAt('/route-inconnue'));
    expect(find.text('Page introuvable'), findsOneWidget);
    await t.tap(find.byKey(const Key('back-home')));
    await t.pumpAndSettle();
    expect(find.byType(PlaylistsScreen), findsOneWidget);
  });

  shellTest(
    'sous Windows : le retour du 404 « Retour aux playlists » >= 44 px',
    (t) async {
      // Fix-round T6 : `tapTargetSize: padded` seul mesure 40 px sous Windows
      // (densité compacte −8), sous le plancher de 44 — même défaut que le
      // bouton « Réessayer » du StateView (rouge : t6fix-cycle1-red.txt).
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await t.pumpWidget(appAt('/route-inconnue'));
        expect(
          t.getSize(find.byKey(const Key('back-home'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'retour aux playlists ≥ 44 px sous Windows',
        );
        expect(t.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  shellTest('les 5 cibles du rail font >= 44 px et portent une Semantics', (
    t,
  ) async {
    await t.pumpWidget(app());
    for (final k in const [
      'nav-search',
      'nav-library',
      'nav-playlists',
      'nav-downloads',
      'nav-settings',
    ]) {
      final f = find.byKey(Key(k));
      expect(t.getSize(f).height, greaterThanOrEqualTo(44), reason: k);
      expect(t.getSemantics(f), isNotNull, reason: k);
    }
  });

  shellTest('les 5 branches sont atteignables, sans débordement', (t) async {
    await t.pumpWidget(app());
    final targets = <String, Type>{
      'nav-search': SearchScreen,
      'nav-library': LibraryScreen,
      'nav-playlists': PlaylistsScreen,
      'nav-downloads': DownloadsScreen,
      'nav-settings': SettingsScreen,
    };
    for (final target in targets.entries) {
      await t.tap(find.byKey(Key(target.key)));
      await t.pumpAndSettle();
      expect(find.byType(target.value), findsOneWidget, reason: target.key);
      expect(
        t.takeException(),
        isNull,
        reason: 'débordement sur ${target.key}',
      );
    }
  });

  shellTest(
    'les 5 libellés de navigation sont annoncés en entier (rail >= 600 px)',
    (t) async {
      // Rail compact : libellé court affiché sous l'icône, nom complet
      // toujours annoncé au lecteur d'écran (et en info-bulle).
      await t.pumpWidget(app());
      for (final label in const [
        'Recherche',
        'Bibliothèque',
        'Playlists',
        'Téléchargements',
        'Réglages',
      ]) {
        expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
      }
    },
  );

  shellTest('deep link: chaque chemin (et `/`) ouvre directement son écran', (
    t,
  ) async {
    final routes = <String, Type>{
      '/': PlaylistsScreen, // `/` redirigé vers /playlists
      '/search': SearchScreen,
      '/library': LibraryScreen,
      '/playlists': PlaylistsScreen,
      '/downloads': DownloadsScreen,
      '/settings': SettingsScreen,
    };
    for (final route in routes.entries) {
      await t.pumpWidget(appAt(route.key));
      await t.pumpAndSettle();
      expect(find.byType(route.value), findsOneWidget, reason: route.key);
      expect(t.takeException(), isNull, reason: route.key);
    }
  });

  group('route /playlist/:id (haut niveau, hors coquille)', () {
    Future<void> seedPlaylist(WidgetTester t) async {
      await t.pumpWidget(appAt('/playlists'));
      await t.pumpAndSettle();
      final container = ProviderScope.containerOf(
        t.element(find.byKey(const Key('playlists-screen'))),
      );
      final result = await container
          .read(playlistsControllerProvider.notifier)
          .create('Fruits');
      expect(result, isA<Ok>());
      await t.pumpAndSettle();
    }

    shellTest('la carte pousse la route nommée, la barre fait retour', (
      t,
    ) async {
      await seedPlaylist(t);
      await t.tap(find.text('Fruits'));
      await t.pumpAndSettle();

      expect(find.byType(PlaylistDetailScreen), findsOneWidget);

      // Retour par la barre (mécanique GlassAppBar, clé dédiée).
      await t.tap(find.byKey(const Key('playlist-detail-back')));
      await t.pumpAndSettle();
      expect(find.byType(PlaylistDetailScreen), findsNothing);
      expect(find.byType(PlaylistsScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    shellTest('deep link du détail : écran de haut niveau rendu', (t) async {
      await t.pumpWidget(appAt('/playlist/inconnue'));
      await t.pumpAndSettle();
      expect(find.byType(PlaylistDetailScreen), findsOneWidget);
      // La playlist n'existe pas dans la base : état d'erreur explicite,
      // jamais un écran blanc.
      expect(t.takeException(), isNull);
    });
  });

  group('route /artist/:id (haut niveau, T9)', () {
    shellTest(
      'deep link /artist/a1 : la fiche artiste est rendue (catalogue réel '
      'surchargé)',
      (t) async {
        final repo = _FakeCatalogForRouter()
          ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(
            _kRouterDetail,
          );
        await t.pumpWidget(_routedRouterApp(t, '/artist/a1', repo));
        await t.pumpAndSettle();

        expect(find.byType(ArtistScreen), findsOneWidget);
        expect(find.byKey(const Key('artist-screen')), findsOneWidget);
        expect(find.byKey(const Key('artist-name')), findsOneWidget);
        expect(find.text('Adele'), findsWidgets, reason: 'nom + liens tuiles');
        expect(t.takeException(), isNull);
      },
    );

    shellTest(
      'lien artiste depuis une tuile de recherche : la route réelle est '
      'poussée, aucun stub',
      (t) async {
        final repo = _FakeCatalogForRouter()
          ..searchResult = const Ok<SearchPage, Failure>(
            SearchPage(songs: [_kRouterSong], total: 1, page: 0),
          )
          ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(
            _kRouterDetail,
          );
        await t.pumpWidget(_routedRouterApp(t, '/search', repo));
        await t.pumpAndSettle();

        await t.enterText(find.byKey(const Key('search-field')), 'adele');
        await t.pump(_kRouterDebounce);
        await t.pumpAndSettle();
        expect(find.text('Skyfall'), findsOneWidget);

        await t.tap(find.byKey(const Key('artist-link-Adele')));
        await t.pumpAndSettle();
        expect(find.byType(ArtistScreen), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    shellTest(
      'retour contextuel : pop si une page est poussée (branche intacte), '
      'sinon retour honnête aux playlists',
      (t) async {
        final repo = _FakeCatalogForRouter()
          ..searchResult = const Ok<SearchPage, Failure>(
            SearchPage(songs: [_kRouterSong], total: 1, page: 0),
          )
          ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(
            _kRouterDetail,
          );
        await t.pumpWidget(_routedRouterApp(t, '/search', repo));
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const Key('search-field')), 'adele');
        await t.pump(_kRouterDebounce);
        await t.pumpAndSettle();

        await t.tap(find.byKey(const Key('artist-link-Adele')));
        await t.pumpAndSettle();
        expect(find.byType(ArtistScreen), findsOneWidget);
        // Une page au-dessus : le retour fait pop — la recherche est intacte.
        await t.tap(find.byKey(const Key('artist-back')));
        await t.pumpAndSettle();
        expect(find.byType(SearchScreen), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(SearchScreen),
            matching: find.text('Skyfall'),
          ),
          findsOneWidget,
          reason: 'résultats conservés',
        );

        // Deep link sans page au-dessus : pas de pop, retour aux playlists.
        final deepRepo = _FakeCatalogForRouter()
          ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(
            _kRouterDetail,
          );
        await t.pumpWidget(_routedRouterApp(t, '/artist/a1', deepRepo));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('artist-back')));
        await t.pumpAndSettle();
        expect(find.byType(PlaylistsScreen), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  });
}

const Duration _kRouterDebounce = Duration(milliseconds: 250);

const Song _kRouterSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
  durationSeconds: 286,
);

const ArtistDetail _kRouterDetail = ArtistDetail(
  id: 'a1',
  name: 'Adele',
  topSongs: [_kRouterSong],
);

/// Faux catalogue du groupe `/artist/:id` : `search` et `artist` répondent
/// selon les cartes posées, les autres opérations sont hors propos.
class _FakeCatalogForRouter implements MusicCatalogRepository {
  Map<String, Result<ArtistDetail, Failure>> artistResults = {};

  Result<SearchPage, Failure>? searchResult;

  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) => Future.value(
    artistResults[id] ?? Err<ArtistDetail, Failure>(NotFoundFailure(id)),
  );

  @override
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) {
    final result = searchResult;
    if (result == null) {
      return Completer<Result<SearchPage, Failure>>().future;
    }
    return Future.value(result);
  }

  @override
  Future<Result<Song, Failure>> song(String id) => throw UnimplementedError();

  @override
  Future<Result<List<Song>, Failure>> suggestions(
    String id, {
    int limit = 10,
  }) => throw UnimplementedError();

  @override
  Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0}) =>
      throw UnimplementedError();

  @override
  Future<Result<AlbumDetail, Failure>> album(String id) =>
      throw UnimplementedError();
}

/// L'application complète (routeur réel) avec catalogue, moteur, résolveur et
/// dépôts hors-ligne surchargés — même composition qu'en production, données
/// de test uniquement. La base et le moteur sont fermés en teardown.
Widget _routedRouterApp(
  WidgetTester t,
  String initialLocation,
  MusicCatalogRepository catalog,
) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  final engine = FakePlaybackEngine();
  addTearDown(engine.close);
  return ProviderScope(
    overrides: [
      searchRepositoryProvider.overrideWithValue(catalog),
      playbackEngineProvider.overrideWithValue(engine),
      likedArtistsRepositoryProvider.overrideWithValue(
        FakeLikedArtistsRepository(),
      ),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
      ...buildPlaylistOverrides(database: database),
      downloadsRepositoryProvider.overrideWithValue(FakeDownloadRepository()),
    ],
    child: AnymusicApp(
      key: ValueKey<String>('router-$initialLocation'),
      initialLocation: initialLocation,
    ),
  );
}
