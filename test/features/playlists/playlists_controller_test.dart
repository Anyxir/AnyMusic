// Contrôleur de la feature playlists (Phase D, tâche 5 — exigences 4 et 6).
//
// Montage = production : **dépôt Drift réel sur base mémoire réelle**
// (`NativeDatabase.memory()`, jamais un DAO mocké — règle projet, spec §10),
// faux moteur et faux résolveur pour la lecture (aucun réseau, aucun
// media_kit). L'état de la feature n'est jamais reconstruit à la main : il
// suit le watch du dépôt, qui fait foi.
//
// Cycle 6 (TDD) : la lecture d'une playlist recharge la file du contrôleur
// **existant** (`setQueue`), une playlist vide laisse la file intacte (aucun
// contenu inventé), et tout échec CRUD devient une [Failure] publiée en
// valeur — un échec de LECTURE, lui, est porté par l'état du lecteur
// (test de caractérisation en fin de groupe).
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../player/fake_playback_engine.dart';

const Song kSongA = Song(
  id: 'song-a',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);
const Song kSongB = Song(
  id: 'song-b',
  title: 'Rolling in the Deep',
  artists: ['Adele'],
  durationSeconds: 228,
);

/// Harnais : dépôt Drift réel (mémoire) + moteur/résolveur factices.
/// [resolverOverride] permet de piloter la réponse de résolution (tests de
/// caractérisation de l'échec de lecture).
({
  ProviderContainer container,
  AppDatabase database,
  FakePlaybackEngine engine,
  FakeStreamResolver resolver,
})
_harness({FakeStreamResolver? resolverOverride}) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  final engine = FakePlaybackEngine();
  addTearDown(engine.close);
  final resolver =
      resolverOverride ?? FakeStreamResolver.resolving(kFakeStream);
  final container = ProviderContainer(
    overrides: [
      playlistRepositoryProvider.overrideWithValue(
        DriftPlaylistRepository(database),
      ),
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
    ],
  );
  addTearDown(container.dispose);
  return (
    container: container,
    database: database,
    engine: engine,
    resolver: resolver,
  );
}

/// Déballage d'un succès ; un échec inattendu casse le test avec son code.
Future<T> _ok<T>(FutureOr<Result<T, Failure>> source) async {
  final result = await source;
  return switch (result) {
    Ok<T, Failure>(:final value) => value,
    Err<T, Failure>(:final failure) => fail(
      'échec inattendu : ${failure.code}',
    ),
  };
}

/// Déballage d'un échec attendu (l'appelant a déjà `await`é le résultat).
Failure _err<T>(Result<T, Failure> result) => switch (result) {
  Ok<T, Failure>() => fail('succès inattendu'),
  Err<T, Failure>(:final failure) => failure,
};

/// Laisse le flux de `watchAll()` publier la base dans l'état du contrôleur.
///
/// `playPlaylist` construit la file **sur cet état** — le même instantané que
/// celui que l'écran affiche — et ne fait aucune relecture base : l'appelant
/// (un appui sur « Lecture ») ne peut donc intervenir que sur une playlist déjà
/// publiée. Les tests attendent donc explicitement cette publication, comme le
/// fait l'écran en s'affichant.
Future<void> _awaitPublished() => pumpEventQueue();

void main() {
  group('état piloté par le watch du dépôt', () {
    test('dépôt vide → liste vide publiée, chargement terminé', () async {
      final (container: container, database: database, engine: _, resolver: _) =
          _harness();
      expect(
        container.read(playlistsControllerProvider).isLoading,
        isTrue,
        reason: 'avant la première émission, le chargement est en cours',
      );

      await pumpEventQueue();

      final state = container.read(playlistsControllerProvider);
      expect(
        state.playlists,
        isEmpty,
        reason: 'dépôt vide → liste vide, jamais de contenu inventé',
      );
      expect(state.isLoading, isFalse);
      expect(
        await database.select(database.playlists).get(),
        isEmpty,
        reason: 'le dépôt réellement ouvert est vide, pas seulement l état',
      );
    });

    test(
      'création → la playlist est publiée par le watch, pas à la main',
      () async {
        final (
          container: container,
          database: database,
          engine: _,
          resolver: _,
        ) = _harness();
        final notifier = container.read(playlistsControllerProvider.notifier);
        await pumpEventQueue();

        await _ok(notifier.create('  Route  '));
        await pumpEventQueue();

        final state = container.read(playlistsControllerProvider);
        expect(state.playlists, hasLength(1));
        expect(state.playlists.single.name, 'Route', reason: 'nom normalisé');
        expect(state.failure, isNull);
        expect(
          (await database.select(database.playlists).get()).single.name,
          'Route',
          reason: 'la valeur affichée vient bien de la persistance',
        );
      },
    );

    test('renommage, suppression, entrées : l état suit le dépôt', () async {
      final (container: container, database: database, engine: _, resolver: _) =
          _harness();
      final notifier = container.read(playlistsControllerProvider.notifier);
      await pumpEventQueue();

      final playlist = await _ok(notifier.create('Voyage'));
      await _ok(notifier.addSong(playlist.id, kSongA));
      await _ok(notifier.addSong(playlist.id, kSongB));
      await pumpEventQueue();
      expect(
        container.read(playlistsControllerProvider).playlists.single.songs,
        [kSongA, kSongB],
      );

      await _ok(notifier.rename(playlist.id, '  Grand voyage '));
      await _ok(notifier.reorder(playlist.id, 1, 0));
      await _ok(notifier.removeSong(playlist.id, kSongA.id));
      await pumpEventQueue();

      final state = container.read(playlistsControllerProvider);
      expect(state.playlists.single.name, 'Grand voyage');
      expect(state.playlists.single.songs, [
        kSongB,
      ], reason: 'retrait re-densé, lu depuis le dépôt');

      await _ok(notifier.remove(playlist.id));
      await pumpEventQueue();
      expect(container.read(playlistsControllerProvider).playlists, isEmpty);
      expect(
        await database.select(database.playlistEntries).get(),
        isEmpty,
        reason: 'cascade : aucune entrée orpheline',
      );
    });

    test('échec typé publié puis effacé par la mutation suivante', () async {
      final (container: container, database: database, engine: _, resolver: _) =
          _harness();
      final notifier = container.read(playlistsControllerProvider.notifier);
      await pumpEventQueue();

      final invalid = await notifier.create('   ');
      expect(_err(invalid).code, 'playlist_invalid_name');
      expect(
        container.read(playlistsControllerProvider).failure?.code,
        'playlist_invalid_name',
        reason: 'l échec est publié en valeur pour l’UI',
      );
      expect(container.read(playlistsControllerProvider).playlists, isEmpty);

      await _ok(notifier.create('Valide'));
      await pumpEventQueue();

      expect(
        container.read(playlistsControllerProvider).failure,
        isNull,
        reason: 'un succès suivant efface l échec précédent',
      );
      expect(
        await database.select(database.playlists).get(),
        hasLength(1),
        reason: 'la création de relance est bien persistée',
      );
    });
  });

  group('lecture d une playlist par le contrôleur existant', () {
    test(
      'file rechargée avec les morceaux persistés, démarrage au premier',
      () async {
        final (
          container: container,
          database: _,
          engine: engine,
          resolver: resolver,
        ) = _harness();
        final notifier = container.read(playlistsControllerProvider.notifier);
        await pumpEventQueue();
        final playlist = await _ok(notifier.create('Route'));
        await _ok(notifier.addSong(playlist.id, kSongA));
        await _ok(notifier.addSong(playlist.id, kSongB));
        await _awaitPublished();

        final queued = await _ok(notifier.playPlaylist(playlist.id));
        await pumpEventQueue();

        expect(queued, 2, reason: 'nombre de morceaux réellement chargés');
        final player = container.read(playerControllerProvider);
        expect(player.queue, [
          kSongA,
          kSongB,
        ], reason: 'la file du contrôleur existant porte les morceaux');
        expect(player.currentIndex, 0, reason: 'démarrage au premier morceau');
        expect(resolver.resolved, [
          kSongA,
        ], reason: 'résolution réelle du faux résolveur, aucun réseau');
        expect(
          engine.opened,
          hasLength(1),
          reason: 'le faux moteur a ouvert le flux',
        );
      },
    );

    test('lecture à un index donné : file complète, index demandé', () async {
      final (
        container: container,
        database: _,
        engine: engine,
        resolver: resolver,
      ) = _harness();
      final notifier = container.read(playlistsControllerProvider.notifier);
      await pumpEventQueue();
      final playlist = await _ok(notifier.create('Route'));
      await _ok(notifier.addSong(playlist.id, kSongA));
      await _ok(notifier.addSong(playlist.id, kSongB));
      await _awaitPublished();

      await _ok(notifier.playPlaylist(playlist.id, startIndex: 1));
      await pumpEventQueue();

      final player = container.read(playerControllerProvider);
      expect(player.queue, [kSongA, kSongB]);
      expect(player.currentIndex, 1);
      expect(resolver.resolved, [kSongB]);
      expect(engine.opened, hasLength(1));

      final outOfRange = await notifier.playPlaylist(
        playlist.id,
        startIndex: 7,
      );
      expect(_err(outOfRange).code, 'playlist_invalid_index');
      expect(
        container.read(playerControllerProvider).currentIndex,
        1,
        reason: 'un index hors bornes ne touche jamais à la file',
      );
    });

    test(
      'playlist vide : Ok(0), file intacte, aucun contenu inventé',
      () async {
        final (
          container: container,
          database: _,
          engine: engine,
          resolver: resolver,
        ) = _harness();
        final notifier = container.read(playlistsControllerProvider.notifier);
        await pumpEventQueue();
        final playlist = await _ok(notifier.create('Vide'));
        await _awaitPublished();

        final queued = await _ok(notifier.playPlaylist(playlist.id));
        await pumpEventQueue();

        expect(
          queued,
          0,
          reason: 'aucun morceau chargé : la playlist est vide',
        );
        final player = container.read(playerControllerProvider);
        expect(
          player.queue,
          isEmpty,
          reason: 'file jamais garnie de morceaux inventés',
        );
        expect(player.currentIndex, isNull);
        expect(engine.opened, isEmpty, reason: 'aucun appel moteur');
        expect(resolver.resolved, isEmpty, reason: 'aucune résolution lancée');
      },
    );

    test('playlist introuvable → not_found publié, file intacte', () async {
      final (
        container: container,
        database: _,
        engine: engine,
        resolver: resolver,
      ) = _harness();
      final notifier = container.read(playlistsControllerProvider.notifier);
      await pumpEventQueue();

      final missing = await notifier.playPlaylist('4242');

      expect(_err(missing), isA<NotFoundFailure>());
      expect(
        container.read(playlistsControllerProvider).failure,
        isA<NotFoundFailure>(),
        reason: 'échec publié pour l’UI',
      );
      expect(container.read(playerControllerProvider).queue, isEmpty);
      expect(engine.opened, isEmpty);
      expect(resolver.resolved, isEmpty);
    });

    test('échec de résolution : Ok(n) ici, échec porté par l état du lecteur', () async {
      // Caractérisation (vert immédiat — la correction de ce point est
      // documentaire : suppression d'une branche morte + doc alignée) :
      // `setQueue` ne lève JAMAIS `Failure` (le contrôleur lecteur publie
      // ses échecs en valeur), donc `playPlaylist` répond `Ok(n)` dès la
      // file chargée ; l'échec de lecture vit dans `playerControllerProvider`.
      final failing = FakeStreamResolver(
        (_) => const Err<MediaStream, Failure>(
          StreamFailure(StreamFailureReason.network),
        ),
      );
      final (container: container, database: _, engine: engine, resolver: _) =
          _harness(resolverOverride: failing);
      final notifier = container.read(playlistsControllerProvider.notifier);
      await pumpEventQueue();
      final playlist = await _ok(notifier.create('Route'));
      await _ok(notifier.addSong(playlist.id, kSongA));
      await _awaitPublished();

      final queued = await _ok(notifier.playPlaylist(playlist.id));
      await pumpEventQueue();

      expect(
        queued,
        1,
        reason: 'file chargée → Ok(n), jamais un Err de lecture',
      );
      final player = container.read(playerControllerProvider);
      expect(player.status, PlayerStatus.failed);
      expect(
        player.failure,
        isA<StreamFailure>(),
        reason: 'l échec de lecture est porté par l état du lecteur',
      );
      expect(
        container.read(playlistsControllerProvider).failure,
        isNull,
        reason: 'aucun échec playlist publié par la lecture',
      );
      expect(
        engine.opened,
        isEmpty,
        reason: 'aucun flux ouvert malgré l échec',
      );
    });
  });
}
