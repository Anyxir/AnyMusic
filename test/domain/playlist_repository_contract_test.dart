// Contrat domaine des playlists (Phase D, tâche 5) — cycle TDD 1.
//
// Le contrat est un objet du domaine : il décrit les opérations en valeurs
// pures et ne peut rien importer de Drift, de `dart:io` ou de Flutter (garde
// `test/architecture/domain_is_pure_test.dart`, étendue au même moment).
// Ce test verrouille la **surface** du contrat (8 opérations, retours
// `Result` typés) : c'est elle que la couche `data/` devra implémenter et
// que les features consommeront.
//
// Le second groupe verrouille la **sémantique** des tombstones de synchro v2
// sur l'implémentation Drift réelle (base mémoire, jamais un DAO mocké).
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// Déballage d'un succès ; un échec inattendu casse le test avec son code.
Future<T> _ok<T>(Future<Result<T, Failure>> source) async {
  final result = await source;
  return switch (result) {
    Ok<T, Failure>(:final value) => value,
    Err<T, Failure>(:final failure) => fail('échec inattendu : ${failure.code}'),
  };
}

/// Dépôt + base mémoire réelle, horloge figée sur [startMs] (les tombstones
/// n'écrivent que des horodatages explicites, la création ne bump que la
/// playlist — inutile de faire avancer l'horloge ici).
({DriftPlaylistRepository repository, AppDatabase database}) _openTombRepo({
  required int startMs,
}) {
  final database = AppDatabase(memoryConnection());
  return (
    repository: DriftPlaylistRepository(
      database,
      clock: () => DateTime.fromMillisecondsSinceEpoch(startMs),
    ),
    database: database,
  );
}

void main() {
  final file = File('lib/domain/repositories/playlist_repository.dart');
  final guard = 'lib/domain/repositories/playlist_repository.dart absent';

  test('le contrat PlaylistRepository existe et expose les 8 opérations', () {
    expect(file.existsSync(), isTrue, reason: guard);
    final src = file.readAsStringSync();
    final members = <String, String>{
      'create': 'Result<Playlist, Failure>> create(',
      'rename': 'Result<Playlist, Failure>> rename(',
      'remove': 'Result<bool, Failure>> remove(',
      'addSong': 'Result<Playlist, Failure>> addSong(',
      'removeSong': 'Result<Playlist, Failure>> removeSong(',
      'reorder': 'Result<Playlist, Failure>> reorder(',
      'watchAll': 'Stream<List<Playlist>> watchAll(',
      'songs': 'Stream<List<Song>> songs(',
    };
    for (final entry in members.entries) {
      expect(
        src.contains(entry.value),
        isTrue,
        reason:
            'PlaylistRepository.${entry.key} : signature attendue '
            '`${entry.value}` absente',
      );
    }
    expect(
      src.contains('abstract interface class PlaylistRepository'),
      isTrue,
      reason: 'le contrat doit être une interface, pas une classe concrète',
    );
  });

  test(
    'le contrat des playlists n\'importe ni drift, ni dart:io, ni Flutter',
    () {
      expect(file.existsSync(), isTrue, reason: guard);
      final src = file.readAsStringSync();
      expect(src.contains('package:drift/'), isFalse, reason: guard);
      expect(src.contains("import 'dart:io'"), isFalse, reason: guard);
      expect(src.contains('package:flutter/'), isFalse, reason: guard);
    },
  );

  group('tombstones de playlist (synchro v2, dépôt Drift réel)', () {
    test('remove_ecrit_une_tombstone', () async {
      final (repository: tombRepo, database: tombDb) = _openTombRepo(
        startMs: 1000,
      );
      addTearDown(tombDb.close);

      final playlist = await _ok(tombRepo.create('Road'));
      await _ok(tombRepo.remove(playlist.id));

      final tombstones = await _ok(tombRepo.listTombstones());
      expect(tombstones, hasLength(1));
      final tomb = tombstones.single;
      expect(tomb.name, 'Road');
      expect(tomb.deletedAt, 1000);
      expect(tomb.deletedBy, '', reason: "suppression locale ≡ ''");
    });

    test('remove_inexistant_n_ecrit_pas_de_tombstone', () async {
      final (repository: tombRepo, database: tombDb) = _openTombRepo(
        startMs: 1000,
      );
      addTearDown(tombDb.close);

      await _ok(tombRepo.remove('9999'));

      expect(await _ok(tombRepo.listTombstones()), isEmpty);
    });

    test('put_tombstone_replace_seulement_si_plus_recent', () async {
      final (repository: tombRepo, database: tombDb) = _openTombRepo(
        startMs: 0,
      );
      addTearDown(tombDb.close);

      expect(await _ok(tombRepo.putTombstone('Road', 1000, 'a')), 1);
      // Plus ancien : écarte (0 = non remplacée).
      expect(await _ok(tombRepo.putTombstone('Road', 500, 'b')), 0);
      expect((await _ok(tombRepo.listTombstones())).single.deletedAt, 1000);
      // Strictement plus récent : remplace.
      expect(await _ok(tombRepo.putTombstone('Road', 2000, 'b')), 1);
      final replaced = (await _ok(tombRepo.listTombstones())).single;
      expect(replaced.deletedAt, 2000);
      expect(replaced.deletedBy, 'b');
    });

    test('purge_avant_le_coup', () async {
      final (repository: tombRepo, database: tombDb) = _openTombRepo(
        startMs: 0,
      );
      addTearDown(tombDb.close);

      await _ok(tombRepo.putTombstone('Vieille', 1000, ''));
      await _ok(tombRepo.putTombstone('Recente', 5000, ''));

      expect(await _ok(tombRepo.purgeTombstonesBefore(3000)), 1);
      final remaining = await _ok(tombRepo.listTombstones());
      expect(remaining.single.name, 'Recente');
    });
  });
}
