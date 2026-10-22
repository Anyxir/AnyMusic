// Navigation vers le lecteur (plan Phase D, tâche 2) : le tap sur un
// résultat de Recherche démarre la lecture puis ouvre l'écran `/player`.
// Montage complet routé (GoRouter réel) ; moteur, résolveur et repository
// surchargés par les faux — aucun réseau, aucun media_kit.
import 'package:anymusic/app/composition.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/main.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/features/search/presentation/search_screen.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import 'fake_playback_engine.dart';

/// Wrapper de test Drift-compatible (pattern T5, playlists_ui_test) :
/// après le corps du test, on démonte l'arbre (pump SizedBox.shrink) puis
/// on laisse 10 ms pour que les timers Drift (Duration.zero) se résolvent.
/// Toute erreur du corps est relancée après le nettoyage.
void uiTest(String description, Future<void> Function(WidgetTester t) body) {
  testWidgets(description, (t) async {
    Object? bodyError;
    StackTrace? bodyStack;
    try {
      await body(t);
    } catch (error, stack) {
      bodyError = error;
      bodyStack = stack;
    }
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(milliseconds: 10));
    if (bodyError != null) Error.throwWithStackTrace(bodyError, bodyStack!);
  });
}

const Song _skyfall = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

SearchPage _page(List<Song> songs) =>
    SearchPage(songs: songs, total: songs.length, page: 0);

/// Repository de recherche factice : répond immédiatement avec [_page].
class _FakeCatalogRepository implements MusicCatalogRepository {
  final queries = <String>[];

  @override
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) {
    queries.add(query);
    return Future<Result<SearchPage, Failure>>.value(Ok(_page([_skyfall])));
  }

  @override
  Future<Result<Song, Failure>> song(String id) => throw UnimplementedError();

  @override
  Future<Result<List<Song>, Failure>> suggestions(
    String id, {
    int limit = 10,
  }) => throw UnimplementedError();

  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) =>
      throw UnimplementedError();

  @override
  Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0}) =>
      throw UnimplementedError();

  @override
  Future<Result<AlbumDetail, Failure>> album(String id) =>
      throw UnimplementedError();
}

/// L'application complète (shell + routeur), composition de test.
/// Montage de navigation complète (routeur réel) : lecteur, dépôts
/// hors-ligne et téléchargements surchargés — le lecteur enrichi (T9) porte
/// un bouton de téléchargement, le dépôt faux évite tout réseau.
Widget _app({
  required FakePlaybackEngine engine,
  required FakeStreamResolver resolver,
}) {
  final database = AppDatabase(memoryConnection());
  return ProviderScope(
    overrides: [
      searchRepositoryProvider.overrideWithValue(_FakeCatalogRepository()),
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
      ...buildPlaylistOverrides(database: database),
      // Le lecteur enrichi (tâche 9) porte un bouton de téléchargement :
      // dépôt faux, aucun réseau.
      downloadsRepositoryProvider.overrideWithValue(FakeDownloadRepository()),
    ],
    child: const AnymusicApp(key: Key('app'), initialLocation: '/search'),
  );
}

const Duration _debounce = Duration(milliseconds: 250);

/// Recherche remplie jusqu'à l'affichage des résultats.
Future<void> _showResults(WidgetTester t) async {
  await t.enterText(find.byKey(const Key('search-field')), 'adele');
  await t.pump(_debounce);
  await t.pumpAndSettle();
  expect(find.text('Skyfall'), findsOneWidget);
}

/// Pousse la navigation jusqu'à la fin de la transition de page.
///
/// `pumpAndSettle` ne convient pas après un tap : le lecteur affiche son
/// anneau de chargement indéterminé (nouvelle frame en boucle) — on laisse
/// plutôt la transition (≈ 300 ms) s'écouler, frame initiale comprise.
Future<void> _settleRoute(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  uiTest('tap sur un résultat : lecture démarrée + écran joueur ouvert', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_app(engine: engine, resolver: resolver));
    await _showResults(t);

    await t.tap(find.text('Skyfall'));
    await _settleRoute(t);

    expect(find.byType(PlayerScreen), findsOneWidget, reason: '/player ouvert');
    expect(find.byKey(const Key('player-title')), findsOneWidget);
    expect(resolver.resolved, [
      _skyfall,
    ], reason: 'le morceau tapé est soumis au résolveur');
    expect(engine.opened, [
      kFakeStream,
    ], reason: 'le flux résolu est ouvert sur le moteur');
    expect(
      find.byType(CircularProgressIndicator),
      findsOneWidget,
      reason: 'chargement visible (résolution/ouverture en cours)',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('retour depuis le lecteur : de retour sur les résultats', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_app(engine: engine, resolver: resolver));
    await _showResults(t);

    await t.tap(find.text('Skyfall'));
    await _settleRoute(t);
    expect(find.byType(PlayerScreen), findsOneWidget);

    // Barre de retour du lecteur (clé dédiée `player-back`) : la branche
    // recherche est préservée.
    await t.tap(find.byKey(const Key('player-back')));
    await t.pumpAndSettle();

    expect(find.byType(SearchScreen), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SearchScreen),
        matching: find.text('Skyfall'),
      ),
      findsOneWidget,
      reason:
          'résultats conservés (hors mini-lecteur, qui peint le même titre)',
    );
    expect(find.byType(PlayerScreen), findsNothing);
    expect(t.takeException(), isNull);
  });

  uiTest('deep link /player : écran ouvert, invite honnête sans morceau', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          streamResolverProvider.overrideWithValue(resolver),
        ],
        // `AnymusicApp` directement : `appAt` crée son propre
        // `ProviderScope`, qui masquerait ces surcharges.
        child: AnymusicApp(
          key: const ValueKey<String>('/player'),
          initialLocation: '/player',
        ),
      ),
    );
    await t.pumpAndSettle();

    expect(find.byType(PlayerScreen), findsOneWidget);
    expect(find.byKey(const Key('player-idle')), findsOneWidget);
    expect(find.byKey(const Key('player-play-toggle')), findsNothing);
    expect(
      engine.opened,
      isEmpty,
      reason: 'aucune lecture sans morceau choisi',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('l’état lecteur survit à la sortie de l’écran (non autoDispose)', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_app(engine: engine, resolver: resolver));
    await _showResults(t);

    await t.tap(find.text('Skyfall'));
    await _settleRoute(t);
    // Barre de retour du lecteur (clé dédiée `player-back`) : la branche
    // recherche est préservée.
    await t.tap(find.byKey(const Key('player-back')));
    await t.pumpAndSettle();

    // Revenir au lecteur : la lecture ouverte est toujours là (le provider
    // n'est pas autoDispose — changer d'écran n'arrête pas la musique).
    expect(find.byType(PlayerScreen), findsNothing);
    final container = ProviderScope.containerOf(
      t.element(find.byType(SearchScreen)),
    );
    final state = container.read(playerControllerProvider);
    expect(state.song, _skyfall, reason: 'état conservé hors écran');
    expect(
      container.read(playbackEngineProvider),
      same(engine),
      reason: 'moteur unique préservé',
    );
    expect(t.takeException(), isNull);
  });
}
