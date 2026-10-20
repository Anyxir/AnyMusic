// Tests du dépôt de playlists Drift (Phase D, tâche 5) — cycles TDD 2 à 5.
//
// Base **mémoire réelle** (`NativeDatabase.memory()` via [memoryConnection]) :
// jamais un DAO mocké (règle projet, spec §10). Chaque test ouvre sa propre
// base, donc les saboteurs de schéma (trigger d'atomicité) ne contaminent
// aucun autre test.
//
// Groupes = exigences :
// - « persistance » (cycle 2) : CRUD, entrées, positions denses, cascade,
//   idempotence, échecs typés, index de lecture, persistance fichier ;
// - « watch scopé » (cycle 3) : les flux émettent à mutation, bornés à leur
//   périmètre ;
// - « atomicité » (cycle 4) : une mutation qui échoue au milieu ne laisse
//   aucun état partiel ;
// - « connexion » (cycle 5) : pragmas ré-affirmés à chaque ouverture.
import 'dart:async';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:drift/drift.dart' show OrderingTerm, Variable;
import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter_test/flutter_test.dart';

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
  albumName: '21',
  durationSeconds: 228,
);
const Song kSongC = Song(id: 'song-c', title: 'Chandelier', artists: ['Sia']);

/// Dépôt + base mémoire réelle ouverts ensemble ; la base est rendue au test
/// pour ses lectures directes (positions, comptages, plan de requête).
({DriftPlaylistRepository repository, AppDatabase database}) openRepository() {
  final database = AppDatabase(memoryConnection());
  return (repository: DriftPlaylistRepository(database), database: database);
}

/// Déballage d'un succès ; un échec inattendu casse le test avec son code.
Future<T> ok<T>(FutureOr<Result<T, Failure>> source) async {
  final result = await source;
  return switch (result) {
    Ok<T, Failure>(:final value) => value,
    Err<T, Failure>(:final failure) => fail(
      'échec inattendu : ${failure.code}',
    ),
  };
}

/// Déballage d'un échec attendu (l'appelant a déjà `await`é le résultat).
Failure err<T>(Result<T, Failure> result) => switch (result) {
  Ok<T, Failure>() => fail('succès inattendu'),
  Err<T, Failure>(:final failure) => failure,
};

/// Entrées de [playlistId] dans l'ordre de lecture, lues directement.
Future<List<PlaylistEntryRow>> entryRows(AppDatabase db, String playlistId) {
  final id = int.parse(playlistId);
  return (db.select(db.playlistEntries)
        ..where((t) => t.playlistId.equals(id))
        ..orderBy([
          (t) => OrderingTerm.asc(t.position),
          (t) => OrderingTerm.asc(t.id),
        ]))
      .get();
}

/// Positions des entrées : doivent être denses (`0..n-1`).
Future<List<int>> positionsOf(AppDatabase db, String playlistId) async => [
  for (final row in await entryRows(db, playlistId)) row.position,
];

/// Identifiants de morceaux dans l'ordre de lecture.
Future<List<String>> songIdsOf(AppDatabase db, String playlistId) async => [
  for (final row in await entryRows(db, playlistId)) row.songId,
];

/// Nombre de playlists présentes.
Future<int> countPlaylists(AppDatabase db) async =>
    (await db.select(db.playlists).get()).length;

void main() {
  group('persistance Drift (base mémoire réelle)', () {
    test('création : nom normalisé, sans morceau, ligne durable', () async {
      final (repository: repo, database: db) = openRepository();
      addTearDown(db.close);

      final created = await ok(repo.create('  Road trip  '));

      expect(created.name, 'Road trip', reason: 'espaces de bord retirés');
      expect(created.songs, isEmpty, reason: 'aucun morceau inventé');
      expect(created.id, isNotEmpty);
      final rows = await db.select(db.playlists).get();
      expect(rows, hasLength(1), reason: 'la ligne est durable dans la base');
      expect(rows.single.name, 'Road trip');
    });

    test(
      'nom vide ou démesuré → playlist_invalid_name, aucune ligne',
      () async {
        final (repository: repo, database: db) = openRepository();
        addTearDown(db.close);

        for (final invalid in ['', '   ', 'x'.padRight(101, 'x')]) {
          final result = await repo.create(invalid);
          expect(
            err(result).code,
            'playlist_invalid_name',
            reason: 'nom: « $invalid »',
          );
        }
        expect(
          await countPlaylists(db),
          0,
          reason: 'aucune écriture partielle',
        );
      },
    );

    test(
      'renommage : nouvelle valeur persistée ; absente → not_found',
      () async {
        final (repository: repo, database: db) = openRepository();
        addTearDown(db.close);
        final playlist = await ok(repo.create('Avant'));

        final renamed = await ok(repo.rename(playlist.id, '  Après '));
        expect(renamed.name, 'Après');
        expect((await db.select(db.playlists).get()).single.name, 'Après');

        expect(err(await repo.rename('4242', 'x')), isA<NotFoundFailure>());
        expect(
          err(await repo.rename(playlist.id, '  ')).code,
          'playlist_invalid_name',
        );
      },
    );

    test('suppression : Ok(true) puis Ok(false) — idempotente', () async {
      final (repository: repo, database: db) = openRepository();
      addTearDown(db.close);
      final playlist = await ok(repo.create('À jeter'));

      expect(await ok(repo.remove(playlist.id)), isTrue);
      expect(await ok(repo.remove(playlist.id)), isFalse);
      expect(
        await ok(repo.remove('pas-un-id')),
        isFalse,
        reason: 'identifiant illisible → rien à supprimer, jamais une erreur',
      );
      expect(await countPlaylists(db), 0);
    });

    test('suppression en cascade : aucune entrée orpheline', () async {
      final (repository: repo, database: db) = openRepository();
      addTearDown(db.close);
      final playlist = await ok(repo.create('Cascade'));
      await ok(repo.addSong(playlist.id, kSongA));
      await ok(repo.addSong(playlist.id, kSongB));

      expect(await ok(repo.remove(playlist.id)), isTrue);

      expect(await countPlaylists(db), 0);
      expect(
        await db.select(db.playlistEntries).get(),
        isEmpty,
        reason: 'la clé étrangère ON DELETE CASCADE a purgé les entrées',
      );
    });

    test('ajout : en fin de playlist, positions denses 0..n-1', () async {
      final (repository: repo, database: db) = openRepository();
      addTearDown(db.close);
      final playlist = await ok(repo.create('Route'));

      await ok(repo.addSong(playlist.id, kSongA));
      final afterB = await ok(repo.addSong(playlist.id, kSongB));
      await ok(repo.addSong(playlist.id, kSongC));

      expect(afterB.songs, [
        kSongA,
        kSongB,
      ], reason: 'le retour est l’état durable, pas une promesse');
      expect(await positionsOf(db, playlist.id), [0, 1, 2]);
      expect(await songIdsOf(db, playlist.id), [
        kSongA.id,
        kSongB.id,
        kSongC.id,
      ]);
    });

    test(
      'ajout idempotent : deux fois le même morceau → une seule ligne',
      () async {
        final (repository: repo, database: db) = openRepository();
        addTearDown(db.close);
        final playlist = await ok(repo.create('Route'));
        await ok(repo.addSong(playlist.id, kSongA));

        final again = await ok(repo.addSong(playlist.id, kSongA));

        expect(again.songs, [
          kSongA,
        ], reason: 'aucun doublon, aucune re-position');
        expect(await positionsOf(db, playlist.id), [0]);
      },
    );

    test('retrait : positions re-denses, sans trou ni doublon', () async {
      final (repository: repo, database: db) = openRepository();
      addTearDown(db.close);
      final playlist = await ok(repo.create('Route'));
      for (final song in [kSongA, kSongB, kSongC]) {
        await ok(repo.addSong(playlist.id, song));
      }

      final afterRemove = await ok(repo.removeSong(playlist.id, kSongA.id));

      expect(afterRemove.songs, [kSongB, kSongC]);
      expect(await positionsOf(db, playlist.id), [
        0,
        1,
      ], reason: 'B:1→0 puis C:2→1 — aucun trou, aucun doublon');
      expect(
        err(await repo.removeSong(playlist.id, 'inconnu')),
        isA<NotFoundFailure>(),
      );
    });

    test('réordonnancement : déplacement + positions denses ; hors bornes → invalid_index', () async {
      final (repository: repo, database: db) = openRepository();
      addTearDown(db.close);
      final playlist = await ok(repo.create('Route'));
      for (final song in [kSongA, kSongB, kSongC]) {
        await ok(repo.addSong(playlist.id, song));
      }

      final moved = await ok(repo.reorder(playlist.id, 0, 2));
      expect(moved.songs.map((s) => s.id), [
        kSongB.id,
        kSongC.id,
        kSongA.id,
      ], reason: 'A passe en fin de liste');
      expect(await positionsOf(db, playlist.id), [0, 1, 2]);

      final unchanged = await ok(repo.reorder(playlist.id, 1, 1));
      expect(unchanged.songs.map((s) => s.id), [
        kSongB.id,
        kSongC.id,
        kSongA.id,
      ], reason: 'from == to → neutre');

      expect(
        err(await repo.reorder(playlist.id, 0, 5)).code,
        'playlist_invalid_index',
      );
      expect(
        err(await repo.reorder(playlist.id, -1, 0)).code,
        'playlist_invalid_index',
      );
      expect(await songIdsOf(db, playlist.id), [
        kSongB.id,
        kSongC.id,
        kSongA.id,
      ], reason: 'un échec ne laisse aucune écriture');
    });

    test(
      'playlist absente → not_found sur addSong/removeSong/reorder',
      () async {
        final (repository: repo, database: db) = openRepository();
        addTearDown(db.close);

        expect(err(await repo.addSong('9999', kSongA)), isA<NotFoundFailure>());
        expect(
          err(await repo.removeSong('9999', kSongA.id)),
          isA<NotFoundFailure>(),
        );
        expect(err(await repo.reorder('9999', 0, 1)), isA<NotFoundFailure>());
        expect(await countPlaylists(db), 0);
      },
    );

    test(
      'la lecture des entrées d’une playlist passe par l’index unique',
      () async {
        final (repository: _, database: db) = openRepository();
        addTearDown(db.close);

        final plan = await db
            .customSelect(
              'EXPLAIN QUERY PLAN SELECT * FROM playlist_entries WHERE playlist_id = ?',
              variables: [Variable.withInt(1)],
            )
            .get();
        final detail = plan
            .map((row) => row.data['detail'])
            .join(' | ')
            .toLowerCase();
        expect(detail, contains('using index'), reason: 'plan : $detail');
        expect(
          detail,
          isNot(contains('scan')),
          reason: 'aucune table entière balayée : plan : $detail',
        );
      },
    );

    test(
      'persistance fichier : fermer puis rouvrir garde playlists et entrées',
      () async {
        final directory = Directory.systemTemp.createTempSync(
          'anymusic-playlists-',
        );
        addTearDown(() => directory.deleteSync(recursive: true));
        final file = File(
          '${directory.path}${Platform.pathSeparator}anymusic.sqlite',
        );

        final first = AppDatabase(fileConnection(file));
        final firstRepo = DriftPlaylistRepository(first);
        final playlist = await ok(firstRepo.create('Voyage'));
        await ok(firstRepo.addSong(playlist.id, kSongA));
        await first.close();

        final second = AppDatabase(fileConnection(file));
        addTearDown(second.close);
        final secondRepo = DriftPlaylistRepository(second);

        final rows = await second.select(second.playlists).get();
        expect(
          rows.single.name,
          'Voyage',
          reason: 'nom relu après réouverture',
        );
        final entries = await second.select(second.playlistEntries).get();
        expect(
          entries.single.songId,
          kSongA.id,
          reason: 'entrée relue après réouverture',
        );
        expect(entries.single.position, 0);
        expect(await countPlaylists(second), 1);
        expect(secondRepo, isNotNull);
      },
    );
  });

  group('watch scopé', () {
    test(
      'watchAll émet à chaque mutation (création, ajout d’entrée)',
      () async {
        final (repository: repo, database: db) = openRepository();
        addTearDown(db.close);
        final emissions = <List<Playlist>>[];
        final subscription = repo.watchAll().listen(emissions.add);
        addTearDown(subscription.cancel);

        await pumpEventQueue();
        expect(emissions, hasLength(1));
        expect(
          emissions.single,
          isEmpty,
          reason: 'dépôt vide → liste vide, jamais de contenu inventé',
        );

        await ok(repo.create('Route'));
        await pumpEventQueue();
        expect(emissions.last.map((p) => p.name), ['Route']);

        await ok(repo.addSong(emissions.last.single.id, kSongA));
        await pumpEventQueue();
        expect(emissions.last.single.songs, [
          kSongA,
        ], reason: 'mutation d’entrée → nouvelle émission');

        await ok(repo.remove(emissions.last.single.id));
        await pumpEventQueue();
        expect(emissions.last, isEmpty, reason: 'suppression → liste vide');
      },
    );

    test('songs(id) est scopé : les mutations d’une autre playlist n’y touchent pas', () async {
      final (repository: repo, database: db) = openRepository();
      addTearDown(db.close);
      final une = await ok(repo.create('Une'));
      final deux = await ok(repo.create('Deux'));
      final emissions = <List<Song>>[];
      final subscription = repo.songs(deux.id).listen(emissions.add);
      addTearDown(subscription.cancel);

      await pumpEventQueue();
      expect(emissions.last, isEmpty);

      await ok(repo.addSong(une.id, kSongA));
      await pumpEventQueue();
      expect(
        emissions.last,
        isEmpty,
        reason: 'le watch de « Deux » ne voit que « Deux »',
      );

      await ok(repo.addSong(deux.id, kSongB));
      await pumpEventQueue();
      expect(emissions.last, [
        kSongB,
      ], reason: 'sa propre mutation est publiée');

      await ok(repo.removeSong(deux.id, kSongB.id));
      await pumpEventQueue();
      expect(emissions.last, isEmpty);
    });

    test(
      'songs() d’une playlist inconnue → émission d’une liste vide',
      () async {
        final (repository: repo, database: db) = openRepository();
        addTearDown(db.close);

        expect(await repo.songs('9999').first, isEmpty);
      },
    );
  });

  group('atomicité des mutations', () {
    test(
      'mutation qui échoue au milieu → échec typé, aucun état partiel',
      () async {
        final (repository: repo, database: db) = openRepository();
        addTearDown(db.close);
        final playlist = await ok(repo.create('Voyage'));
        for (final song in [kSongA, kSongB, kSongC]) {
          await ok(repo.addSong(playlist.id, song));
        }

        // Sabotage : toute écriture de position est refusée. Le retrait
        // re-dense enchaîne suppression + re-numérotation : la deuxième
        // étape doit échouer, et la première doit être annulée.
        await db.customStatement(
          'CREATE TRIGGER sabotage BEFORE UPDATE ON playlist_entries '
          "FOR EACH ROW BEGIN SELECT RAISE(ABORT, 'sabotage'); END",
        );

        final result = await repo.removeSong(playlist.id, kSongA.id);

        expect(
          err(result).code,
          'playlist_storage',
          reason: 'échec typé, jamais une exception au-delà',
        );
        expect(await songIdsOf(db, playlist.id), [
          kSongA.id,
          kSongB.id,
          kSongC.id,
        ], reason: 'ROLLBACK : le retrait annulé par l’échec a disparu');
        expect(await positionsOf(db, playlist.id), [
          0,
          1,
          2,
        ], reason: 'ROLLBACK : les positions denses d’origine sont intactes');
      },
    );
  });

  group('connexion', () {
    test('foreign_keys actif même sans setup de l’exécuteur', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final rows = await db.customSelect('PRAGMA foreign_keys').get();

      expect(
        rows.single.data['foreign_keys'],
        1,
        reason: 'PRAGMA foreign_keys = ON ré-affirmé à chaque ouverture',
      );
    });

    test('cascade effective sur une base ouverte sans setup', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = DriftPlaylistRepository(db);

      final playlist = await ok(repo.create('Cascade'));
      await ok(repo.addSong(playlist.id, kSongA));
      await ok(repo.remove(playlist.id));

      expect(
        await db.select(db.playlistEntries).get(),
        isEmpty,
        reason: 'le cascade ne dépend pas du setup de l’exécuteur de test',
      );
    });
  });
}
