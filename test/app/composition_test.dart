// Intégration production (Phase D, tâche 7) : les features hors-ligne
// doivent être ACCESSIBLES dans l'application réelle — destinations du
// shell + routes + providers de production après composition.
//
// Ce fichier exige l'accessibilité (routes `/downloads` + destination
// playlists depuis la coquille). Aucun réseau, aucun fichier durable :
// le harnais `app()` compose les dépôts réels sur base mémoire + dossier
// temporaire.
//
// Chaque test passe par [shellTest] : démontage `SizedBox.shrink()` +
// `pump(10ms)` dans le corps du test (pattern `uiTest` du T5) — sans lui,
// l'annulation de l'abonnement drift à la fermeture de l'arbre planifie un
// timer zéro que l'invariant « pending timers » du harnais détecte, et
// `database.close()` (addTearDown) attend un timer d'une zone morte.
import 'dart:io';

import 'package:anymusic/app/composition.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/data/downloads/local_first_stream_resolver.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/repositories/stream_resolver_impl.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../helpers/app.dart';
import '../features/player/fake_playback_engine.dart';
import 'responsive_test.dart' show setLogicalSize;

/// [testWidgets] avec nettoyage garanti : le corps est exécuté, puis l'arbre
/// est démonté et les timers drift consommés **dans** le test ; une assertion
/// du corps est re-lancée après nettoyage — rien n'est masqué ni absorbé.
void shellTest(String description, Future<void> Function(WidgetTester t) body) {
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

void main() {
  shellTest('deep link: /downloads ouvre l\'écran des téléchargements', (
    t,
  ) async {
    await t.pumpWidget(appAt('/downloads'));
    await t.pumpAndSettle();
    expect(find.byType(DownloadsScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('deep link: /playlists ouvre l\'écran des playlists', (t) async {
    await t.pumpWidget(appAt('/playlists'));
    await t.pumpAndSettle();
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('la coquille dessert Téléchargements et Playlists', (t) async {
    await t.pumpWidget(app());

    await t.tap(find.byKey(const Key('nav-downloads')));
    await t.pumpAndSettle();
    expect(
      find.byType(DownloadsScreen),
      findsOneWidget,
      reason: 'nav-downloads',
    );

    await t.tap(find.byKey(const Key('nav-playlists')));
    await t.pumpAndSettle();
    expect(
      find.byType(PlaylistsScreen),
      findsOneWidget,
      reason: 'nav-playlists',
    );

    // Retour possible vers l'accueil (branche conservée ailleurs).
    await t.tap(find.byKey(const Key('nav-home')));
    await t.pumpAndSettle();
    expect(find.text('Accueil'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  shellTest(
    'les 6 cibles de navigation font >= 44 px et portent une Semantics',
    (t) async {
      await t.pumpWidget(app());
      const keys = [
        'nav-home',
        'nav-search',
        'nav-library',
        'nav-downloads',
        'nav-playlists',
        'nav-settings',
      ];
      for (final k in keys) {
        final f = find.byKey(Key(k));
        expect(t.getSize(f).height, greaterThanOrEqualTo(44), reason: k);
        expect(t.getSemantics(f), isNotNull, reason: k);
      }
    },
  );

  shellTest('360 px: destinations hors-ligne atteignables, sans débordement', (
    t,
  ) async {
    setLogicalSize(const Size(360, 740));
    await t.pumpWidget(app());
    expect(find.byType(NavigationBar), findsOneWidget);

    await t.tap(find.byKey(const Key('nav-downloads')));
    await t.pumpAndSettle();
    expect(find.byType(DownloadsScreen), findsOneWidget);
    expect(t.takeException(), isNull, reason: 'débordement sur nav-downloads');

    await t.tap(find.byKey(const Key('nav-playlists')));
    await t.pumpAndSettle();
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(t.takeException(), isNull, reason: 'débordement sur nav-playlists');
  });

  // -------------------------------------------------------------------------
  // Montage : après composition, les providers de production sont les vraies
  // implémentations — jamais les placeholders jetables qui lèvent.
  // -------------------------------------------------------------------------
  group('composition de production', () {
    late Directory storage;
    late AppDatabase database;
    late ProviderContainer container;

    /// Même montage que `main()` pour les providers hors-ligne : seuls
    /// l'exécuteur (mémoire ici) et le dossier (temporaire ici) diffèrent ;
    /// le client HTTP est un MockClient qui répond 500 — aucun réseau.
    setUp(() {
      storage = Directory.systemTemp.createTempSync('anymusic-composition');
      database = AppDatabase(memoryConnection());
      final client = MockClient((_) async => http.Response('', 500));
      final apiClient = ListenFreeApiClient(client: client);
      container = ProviderContainer(
        overrides: [
          ...buildDownloadOverrides(
            apiClient: apiClient,
            networkResolver: ListenFreeStreamResolver(apiClient),
            storageDirectory: storage,
          ),
          ...buildPlaylistOverrides(database: database),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await database.close();
      storage.deleteSync(recursive: true);
    });

    test(
      'providers hors-ligne : vraies implémentations, placeholders exclus',
      () {
        expect(
          container.read(downloadsRepositoryProvider),
          isA<LocalDownloadRepository>(),
          reason: 'dépôt téléchargements réel (pas le placeholder qui lève)',
        );
        expect(
          container.read(playlistRepositoryProvider),
          isA<DriftPlaylistRepository>(),
          reason: 'dépôt playlists Drift réel (pas UnimplementedError)',
        );
        expect(
          container.read(streamResolverProvider),
          isA<LocalFirstStreamResolver>(),
          reason: 'résolveur local-d’abord décorant le résolveur réseau',
        );
      },
    );

    test(
      'les dépôts réels répondent : disque + base réels, aucun réseau',
      () async {
        final downloads = container.read(downloadsRepositoryProvider);
        final listed = await downloads.list();
        expect(listed, isA<Ok<List<DownloadedTrack>, Failure>>());
        expect(
          (listed as Ok<List<DownloadedTrack>, Failure>).value,
          isEmpty,
          reason: 'dossier vide → liste vide, jamais d\'invention',
        );

        final playlists = await container
            .read(playlistRepositoryProvider)
            .watchAll()
            .first;
        expect(playlists, isEmpty, reason: 'base fraîche → aucune playlist');

        // Local-d'abord : absent du disque → repli réseau → MockClient 500 →
        // échec **typé**, jamais une exception au-delà de la frontière.
        const song = Song(id: 's-mount', title: 'Titre', artists: ['Artiste']);
        final resolved = await container
            .read(streamResolverProvider)
            .resolve(song);
        expect(resolved, isA<Err<MediaStream, Failure>>());
      },
    );
  });

  // -------------------------------------------------------------------------
  // Smoke : l'application, montée avec la composition de production (moteur
  // seul remplacé par un faux — media_kit natif hors portée des tests),
  // ouvre réellement les deux écrans depuis la coquille.
  // -------------------------------------------------------------------------
  shellTest('smoke: composition de production, les deux écrans s\'ouvrent', (
    t,
  ) async {
    final storage = Directory.systemTemp.createTempSync('anymusic-smoke');
    addTearDown(() => storage.deleteSync(recursive: true));
    final database = AppDatabase(memoryConnection());
    addTearDown(database.close);
    final client = MockClient((_) async => http.Response('', 500));
    final apiClient = ListenFreeApiClient(client: client);

    await t.pumpWidget(
      ProviderScope(
        overrides: [
          ...buildDownloadOverrides(
            apiClient: apiClient,
            networkResolver: ListenFreeStreamResolver(apiClient),
            storageDirectory: storage,
          ),
          ...buildPlaylistOverrides(database: database),
          playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
        ],
        child: const AnymusicApp(key: Key('smoke-app')),
      ),
    );
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('nav-downloads')));
    await t.pumpAndSettle();
    expect(find.byType(DownloadsScreen), findsOneWidget);

    await t.tap(find.byKey(const Key('nav-playlists')));
    await t.pumpAndSettle();
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
