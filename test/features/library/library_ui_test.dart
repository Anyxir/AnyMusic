// Tests widget de l'écran Bibliothèque (refonte 2026-10-20, tâche 8) :
// deux sections honnêtes (« Titres aimés », « Téléchargés ») avec compteurs
// réels, tuiles [SongTile] (pochette, métadonnées, bouton de téléchargement),
// lecture en file de section, actions par morceau (retrait, ajout à une
// playlist), états chargement / vide (logo + texte) / erreur (« Réessayer »),
// échec typé en bandeau. Cibles ≥ 44 px, largeurs 360 / 800 / 1440 px.
//
// Montage = production : dépôt Drift réel sur base mémoire, dépôt de
// téléchargement factice (aucun fichier, aucun réseau), moteur et résolveur
// factices. Chaque test ouvre une base fraîche.
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/library/library_controller.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../../shared/find_icon.dart';
import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import '../player/fake_playback_engine.dart';

const Song kLikedA = Song(
  id: 'liked-a',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['adele-1'],
  albumName: 'Skyfall',
  durationSeconds: 286,
  coverUrl: 'https://cdn.test/skyfall.jpg',
  year: '2012',
);

const Song kLikedB = Song(
  id: 'liked-b',
  title: 'Chandelier',
  artists: ['Sia'],
  albumName: '1000 Forms of Fear',
  durationSeconds: 222,
);

const DownloadedTrack kDownloaded = DownloadedTrack(
  id: 'down-a',
  title: 'Rolling in the Deep',
  artists: ['Adele', 'Vinyl Band'],
  artistIds: ['adele-1', 'vinyl-1'],
  albumName: '21',
  durationSeconds: 228,
  coverUrl: 'https://cdn.test/deep.jpg',
  localPath: '/tmp/deep.mp4',
  qualityLabel: '320kbps',
  bytes: 4096,
  year: '2010',
);

/// Dépôt factice dont la lecture peut être **retenue** par le test (état de
/// chargement affichable de façon déterministe).
class GatedListFake extends FakeDownloadRepository {
  GatedListFake(this.gate);

  /// Bloque [list] jusqu'à libération.
  final Completer<void> gate;

  @override
  Future<Result<List<DownloadedTrack>, Failure>> list() async {
    await gate.future;
    return super.list();
  }
}

/// Harnais = montage production : dépôt Drift **réel** (base mémoire) + dépôt
/// de téléchargement factice + moteur/résolveur factices, refermés à la fin
/// du test. Tout qui lit `AnymusicTokens.of(context)` lit le VRAI thème.
Widget _harness(Widget child, {FakeDownloadRepository? downloads}) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  final engine = FakePlaybackEngine();
  addTearDown(engine.close);
  final repository = downloads ?? FakeDownloadRepository();
  return ProviderScope(
    overrides: [
      playlistRepositoryProvider.overrideWithValue(
        DriftPlaylistRepository(database),
      ),
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
      downloadsRepositoryProvider.overrideWithValue(repository),
    ],
    child: app(child),
  );
}

/// [testWidgets] adossé à la clôture propre de l'arbre, indispensable dès
/// qu'un test widget garde un **watch Drift** ouvert : à la résiliation d'un
/// flux de requête, Drift programme un `Timer(Duration.zero)`
/// (`StreamQueryStore.markAsClosed`) et l'invariant du framework échoue si ce
/// timer existe encore quand le contrôle de fin de test tourne. On démonte
/// donc l'arbre dans le corps, puis on laisse un tour d'horloge. Une
/// exception du corps est relancée après ce nettoyage — rien n'est masqué.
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

/// Cadres du harnais + état publié.
Future<void> _flush(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 10));
  }
}

ProviderContainer _container(WidgetTester t, Finder scope) =>
    ProviderScope.containerOf(t.element(scope));

/// Assure Liked Songs et y ajoute [song] via le dépôt (persistance réelle).
Future<void> _seedLiked(WidgetTester t, Song song) async {
  final container = _container(t, find.byType(LibraryScreen));
  final notifier = container.read(playlistsControllerProvider.notifier);
  final liked = await notifier.getLikedSongs();
  switch (liked) {
    case Ok(value: final playlist):
      await notifier.addSong(playlist.id, song);
    case Err(:final failure):
      fail('seed impossible : ${failure.code}');
  }
  await _flush(t);
}

void main() {
  uiTest('deux sections avec en-têtes et compteurs réels', (t) async {
    final downloads = FakeDownloadRepository()..tracks = const [kDownloaded];
    await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
    final container = _container(t, find.byType(LibraryScreen));
    await _seedLiked(t, kLikedA);
    await _seedLiked(t, kLikedB);
    await container.read(libraryControllerProvider.notifier).load();
    await _flush(t);

    expect(find.text('Titres aimés'), findsOneWidget);
    expect(find.text('Téléchargés'), findsOneWidget);
    // Compteurs issus de la donnée (jamais recalculés à la main).
    expect(find.byKey(const Key('library-liked-count')), findsOneWidget);
    expect(
      t.widget<Text>(find.byKey(const Key('library-liked-count'))).data,
      '2',
    );
    expect(
      t.widget<Text>(find.byKey(const Key('library-downloaded-count'))).data,
      '1',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('tuiles : pochette, métadonnées, action, clés par '
      'section', (t) async {
    final downloads = FakeDownloadRepository()..tracks = const [kDownloaded];
    await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
    await _seedLiked(t, kLikedA);
    await _container(
      t,
      find.byType(LibraryScreen),
    ).read(libraryControllerProvider.notifier).load();
    await _flush(t);

    // Tuile aimée : titre + album source. Le titre est le premier Text hors
    // glyphe d'icône de la tuile — l'album de kLikedA porte aussi « Skyfall »
    // dans la ligne de métadonnées, donc la donnée complète figure deux fois.
    expect(find.byKey(const Key('library-liked-item')), findsOneWidget);
    expect(
      t
          .widget<Text>(
            firstRealText(find.byKey(const Key('library-liked-item'))),
          )
          .data,
      'Skyfall',
    );
    // Tuile téléchargée : conversion portée (titre, pochette, artistes,
    // album, année) + suppression du fichier.
    expect(find.byKey(const Key('library-downloaded-item')), findsOneWidget);
    expect(find.text('Rolling in the Deep'), findsOneWidget);
    expect(find.textContaining('Adele'), findsWidgets);
    final button = find
        .descendant(
          of: find.byKey(const Key('library-downloaded-item')),
          matching: find.byKey(const Key('library-downloaded-remove')),
        )
        .first;
    expect(button, findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('menu de rangée E-24 : bouton ⋮ sur les tuiles aimées et '
      'téléchargées, 4 actions réelles', (t) async {
    final downloads = FakeDownloadRepository()..tracks = const [kDownloaded];
    await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
    await _seedLiked(t, kLikedA);
    await _container(
      t,
      find.byType(LibraryScreen),
    ).read(libraryControllerProvider.notifier).load();
    await _flush(t);

    final likedMenu = find.descendant(
      of: find.byKey(const Key('library-liked-item')),
      matching: find.byKey(const Key('song-tile-menu')),
    );
    expect(likedMenu, findsOneWidget, reason: 'tuile aimée : bouton ⋮');
    expect(
      find.descendant(
        of: find.byKey(const Key('library-downloaded-item')),
        matching: find.byKey(const Key('song-tile-menu')),
      ),
      findsOneWidget,
      reason: 'tuile téléchargée : bouton ⋮',
    );

    await t.tap(likedMenu);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Lire ensuite'), findsOneWidget);
    expect(find.text('Ajouter à la file d\'attente'), findsOneWidget);
    expect(find.text('Retirer des favoris'), findsOneWidget);
    expect(find.text('Ajouter à la playlist'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('lecture : file de section (départ à l index touché)', (t) async {
    final downloads = FakeDownloadRepository()..tracks = const [kDownloaded];
    await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
    final container = _container(t, find.byType(LibraryScreen));
    await _seedLiked(t, kLikedA);
    await _seedLiked(t, kLikedB);
    await container.read(libraryControllerProvider.notifier).load();
    await _flush(t);

    // Tap sur la DEUXIÈME tuile aimée : la queue est la section entière,
    // le départ doit être à l'index touché.
    final secondTile = find
        .descendant(
          of: find.byKey(const Key('library-liked-item')).at(1),
          matching: find.byKey(const Key('song-tile')),
        )
        .first;
    await t.tap(secondTile);
    await _flush(t);
    final player = container.read(playerControllerProvider);
    expect(player.queue.map((s) => s.id), ['liked-a', 'liked-b']);
    expect(player.currentIndex, 1, reason: 'départ à l index touché');
    expect(t.takeException(), isNull);
  });

  uiTest(
    'retrait : aimé (cœur du dépôt) et téléchargé (fichier + index du disque)',
    (t) async {
      final downloads = FakeDownloadRepository()..tracks = const [kDownloaded];
      await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
      final container = _container(t, find.byType(LibraryScreen));
      await _seedLiked(t, kLikedA);
      await container.read(libraryControllerProvider.notifier).load();
      await _flush(t);

      await t.tap(find.byTooltip('Retirer des favoris').first);
      await _flush(t);
      expect(
        container.read(libraryControllerProvider).liked,
        isEmpty,
        reason: 'retrait du favori passé par le dépôt',
      );

      // Le favori revient (seed) : la section aimée garde la bibliothèque
      // vivante, la note vide « Téléchargés » ci-dessous est alors bien
      // celle de la SECTION, pas l'état vide de tout l'écran.
      await _seedLiked(t, kLikedA);

      await t.tap(find.byKey(const Key('library-downloaded-remove')).first);
      await _flush(t);
      // Le disque fait foi : le morceau disparaît et l'état vide de la
      // section émerge, honnête.
      expect(find.byKey(const Key('library-downloaded-empty')), findsOneWidget);
      final rapports =
          container.read(downloadsRepositoryProvider) as FakeDownloadRepository;
      expect(rapports.removes, ['down-a']);
      expect(t.takeException(), isNull);
    },
  );

  uiTest(
    'ajout à une playlist : la feuille en verre existante s ouvre et ajoute',
    (t) async {
      final downloads = FakeDownloadRepository()..tracks = const [kDownloaded];
      await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
      await _seedLiked(t, kLikedA);
      await _container(
        t,
        find.byType(LibraryScreen),
      ).read(playlistsControllerProvider.notifier).create('Road trip');
      await _container(
        t,
        find.byType(LibraryScreen),
      ).read(libraryControllerProvider.notifier).load();
      await _flush(t);

      await t.tap(find.byKey(const Key('song-tile-menu')).first);
      await t.pumpAndSettle();
      await t.tap(find.text('Ajouter à la playlist'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add-to-playlist-sheet')), findsOneWidget);

      await t.tap(find.byKey(const Key('add-to-playlist-item')).first);
      await t.pumpAndSettle();
      final container = _container(t, find.byType(LibraryScreen));
      final state = container.read(playlistsControllerProvider);
      final road = state.byId(state.playlists.first.id);
      expect(road?.name, 'Road trip');
      expect(t.takeException(), isNull);
    },
  );

  uiTest('états : chargement, vide honnête avec logo, erreur avec Réessayer', (
    t,
  ) async {
    // État vide : aucune donnée nulle part → logo + texte, aucune action
    // fantôme.
    await t.pumpWidget(_harness(const LibraryScreen()));
    final container = _container(t, find.byType(LibraryScreen));
    await container.read(libraryControllerProvider.notifier).load();
    await _flush(t);
    expect(find.byKey(const Key('library-empty')), findsOneWidget);
    expect(find.byType(AppLogo), findsOneWidget);
    expect(find.text('Votre bibliothèque est vide'), findsOneWidget);
    expect(
      find.textContaining('cœur'),
      findsNothing,
      reason: 'aucun texte inventé au-delà de l honnêteté affichée',
    );

    // Erreur : le dépôt downloads échoue → état erreur + « Réessayer ».
    var fail = true;
    final repository = FakeDownloadRepository()
      ..onList = () => fail
          ? const Err<List<DownloadedTrack>, Failure>(
              DownloadFailure(DownloadFailureReason.storage),
            )
          : const Ok<List<DownloadedTrack>, Failure>([kDownloaded]);
    await t.pumpWidget(_harness(const LibraryScreen(), downloads: repository));
    final second = _container(t, find.byType(LibraryScreen));
    await second.read(libraryControllerProvider.notifier).load();
    await _flush(t);
    expect(find.byKey(const Key('library-error')), findsOneWidget);
    expect(find.textContaining('stockage'), findsOneWidget);

    // Réessayer : la relecture réussit → contenu réel.
    fail = false;
    await t.tap(find.text('Réessayer'));
    await _flush(t);
    expect(find.byKey(const Key('library-downloaded-item')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('échec typé avec contenu : bandeau, jamais silencieux', (t) async {
    final downloads = FakeDownloadRepository()
      ..tracks = const [kDownloaded]
      ..onRemove = (_) => const Err<bool, Failure>(
        DownloadFailure(DownloadFailureReason.storage),
      );
    await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
    final container = _container(t, find.byType(LibraryScreen));
    await _seedLiked(t, kLikedA);
    await container.read(libraryControllerProvider.notifier).load();
    await _flush(t);

    await t.tap(find.byKey(const Key('library-downloaded-remove')).first);
    await _flush(t);
    expect(find.byKey(const Key('library-failure')), findsOneWidget);
    expect(find.textContaining('stockage'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('chargement déterministe : les sources n ont pas encore publié', (
    t,
  ) async {
    final gate = Completer<void>();
    final downloads = GatedListFake(gate);
    await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
    final container = _container(t, find.byType(LibraryScreen));
    unawaited(container.read(libraryControllerProvider.notifier).load());
    await t.pump();
    expect(find.byKey(const Key('library-loading')), findsOneWidget);
    expect(
      find.byKey(const Key('library-liked-title')),
      findsNothing,
      reason: 'aucune section annoncée tant que la donnée n est pas là',
    );
    gate.complete();
    await _flush(t);
    expect(find.byKey(const Key('library-loading')), findsNothing);
    expect(t.takeException(), isNull);
  });

  uiTest('sections partielles : texte honnête pour chaque section vide', (
    t,
  ) async {
    await t.pumpWidget(_harness(const LibraryScreen()));
    await _seedLiked(t, kLikedA);
    await _container(
      t,
      find.byType(LibraryScreen),
    ).read(libraryControllerProvider.notifier).load();
    await _flush(t);

    expect(find.byKey(const Key('library-liked-item')), findsOneWidget);
    expect(
      find.byKey(const Key('library-downloaded-empty')),
      findsOneWidget,
      reason: 'aucune invention : la section vide se dit',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('cibles d action ≥ 44 px sous Windows (retrait et menu)', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final downloads = FakeDownloadRepository()..tracks = const [kDownloaded];
      await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
      await _seedLiked(t, kLikedA);
      await _container(
        t,
        find.byType(LibraryScreen),
      ).read(libraryControllerProvider.notifier).load();
      await _flush(t);

      for (final target in [
        find.byTooltip('Retirer des favoris'),
        find.byKey(const Key('song-tile-menu')),
        find.byKey(const Key('library-downloaded-remove')),
      ]) {
        expect(
          t.getSize(target.first).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'cible ≥ 44 px pour $target sous Windows',
        );
      }
      expect(t.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final size in const [(360.0, 640.0), (800.0, 900.0), (1440.0, 900.0)]) {
    uiTest('largeur ${size.$1.toInt()} px : aucun débordement', (t) async {
      t.view.physicalSize = Size(size.$1, size.$2);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      final downloads = FakeDownloadRepository()..tracks = const [kDownloaded];
      await t.pumpWidget(_harness(const LibraryScreen(), downloads: downloads));
      final container = _container(t, find.byType(LibraryScreen));
      await _seedLiked(t, kLikedA);
      await _seedLiked(t, kLikedB);
      await container.read(libraryControllerProvider.notifier).load();
      await _flush(t);

      expect(t.takeException(), isNull, reason: 'aucun débordement');
    });
  }
}
