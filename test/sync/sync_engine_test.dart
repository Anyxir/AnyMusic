import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/sync/engine/sync_engine.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_test_support.dart';

const _version = RecordVersion(deviceId: 'dev-test', counter: 0, timestamp: 1);

SyncDomainPayload payload(List<SyncOperation> operations) => SyncDomainPayload(
  operations: operations,
  deviceId: 'dev-test',
  timestamp: 1,
);

void main() {
  late AppDatabase database;
  late DriftPlaylistRepository playlists;
  late FakeDownloadRepository downloads;
  late SyncEngine engine;

  setUp(() {
    database = AppDatabase(memoryConnection());
    playlists = DriftPlaylistRepository(database);
    downloads = FakeDownloadRepository();
    engine = SyncEngine(playlistRepo: playlists, downloadRepo: downloads);
  });

  tearDown(() => database.close());

  group('push — playlists', () {
    test('créer une playlist par son nom, puis union idempotente', () async {
      final create = CreateOperation(
        entityType: 'playlist',
        entityId: 'Road trip',
        timestamp: 1,
        version: _version,
        payload: {
          'name': 'Road trip',
          'songs': [songToJson(song('s1')), songToJson(song('s2'))],
        },
      );

      final first = await engine.processDomain('playlists', payload([create]));
      expect(first.errors, isEmpty);
      expect(first.accepted, ['playlist:Road trip']);

      final second = await engine.processDomain('playlists', payload([create]));
      expect(second.errors, isEmpty);

      final stored = (await playlists.watchAll().first).single;
      expect(stored.name, 'Road trip');
      expect(stored.songs.map((s) => s.id), ['s1', 's2']);
    });

    test('mettre à jour ajoute et retire des morceaux', () async {
      await engine.processDomain(
        'playlists',
        payload([
          CreateOperation(
            entityType: 'playlist',
            entityId: 'Mix',
            timestamp: 1,
            version: _version,
            payload: {
              'name': 'Mix',
              'songs': [songToJson(song('s1'))],
            },
          ),
        ]),
      );

      final update = await engine.processDomain(
        'playlists',
        payload([
          UpdateOperation(
            entityType: 'playlist',
            entityId: 'Mix',
            timestamp: 2,
            version: _version,
            patch: {
              'addSongs': [songToJson(song('s2'))],
              'removeSongs': ['s1'],
            },
          ),
        ]),
      );
      expect(update.errors, isEmpty);

      final stored = (await playlists.watchAll().first).single;
      expect(stored.songs.map((s) => s.id), ['s2']);
    });

    test('une mise à jour sans création préalable crée la playlist', () async {
      final update = await engine.processDomain(
        'playlists',
        payload([
          UpdateOperation(
            entityType: 'playlist',
            entityId: 'Orpheline',
            timestamp: 2,
            version: _version,
            patch: {
              'addSongs': [songToJson(song('s9'))],
              'removeSongs': ['absent'],
            },
          ),
        ]),
      );

      expect(update.errors, isEmpty);
      final stored = (await playlists.watchAll().first).single;
      expect(stored.name, 'Orpheline');
      expect(stored.songs.map((s) => s.id), ['s9']);
    });

    test('supprimer une playlist par son nom ; absente = idempotent', () async {
      await playlists.create('À jeter');
      final name = (await playlists.watchAll().first).single.name;

      final deleted = await engine.processDomain(
        'playlists',
        payload([
          DeleteOperation(
            entityType: 'playlist',
            entityId: name,
            timestamp: 3,
            version: _version,
          ),
        ]),
      );
      expect(deleted.errors, isEmpty);
      expect(await playlists.watchAll().first, isEmpty);

      final again = await engine.processDomain(
        'playlists',
        payload([
          DeleteOperation(
            entityType: 'playlist',
            entityId: name,
            timestamp: 4,
            version: _version,
          ),
        ]),
      );
      expect(again.errors, isEmpty);
    });

    test('Liked Songs n est ni créable ni supprimable via playlists', () async {
      final create = await engine.processDomain(
        'playlists',
        payload([
          CreateOperation(
            entityType: 'playlist',
            entityId: kLikedSongsName,
            timestamp: 1,
            version: _version,
            payload: {'name': kLikedSongsName, 'songs': <Object>[]},
          ),
        ]),
      );
      expect(create.errors.values, [
        'sync_protocol_liked_songs_is_not_a_playlist',
      ]);

      final remove = await engine.processDomain(
        'playlists',
        payload([
          DeleteOperation(
            entityType: 'playlist',
            entityId: kLikedSongsName,
            timestamp: 2,
            version: _version,
          ),
        ]),
      );
      expect(remove.errors.values, ['sync_protocol_liked_songs_not_deletable']);
    });
  });

  group('push — favoris', () {
    test('ajouter puis retirer un favori, deux fois (idempotent)', () async {
      final create = CreateOperation(
        entityType: 'favorite',
        entityId: 's1',
        timestamp: 1,
        version: _version,
        payload: songToJson(song('s1')),
      );

      expect(
        (await engine.processDomain('favorites', payload([create]))).errors,
        isEmpty,
      );
      expect(
        (await engine.processDomain('favorites', payload([create]))).errors,
        isEmpty,
      );

      var liked = await playlists.getOrCreateLikedSongs();
      expect((liked as Ok).value.songs.map((s) => s.id), ['s1']);

      final delete = DeleteOperation(
        entityType: 'favorite',
        entityId: 's1',
        timestamp: 2,
        version: _version,
      );
      expect(
        (await engine.processDomain('favorites', payload([delete]))).errors,
        isEmpty,
      );
      expect(
        (await engine.processDomain('favorites', payload([delete]))).errors,
        isEmpty,
      );

      liked = await playlists.getOrCreateLikedSongs();
      expect((liked as Ok).value.songs, isEmpty);
    });
  });

  group('push — bibliothèque', () {
    test('une création de fichier distant est refusée explicitement', () async {
      final response = await engine.processDomain(
        'library',
        payload([
          CreateOperation(
            entityType: 'library',
            entityId: 's1',
            timestamp: 1,
            version: _version,
            payload: songToJson(song('s1')),
          ),
        ]),
      );
      expect(response.accepted, isEmpty);
      expect(
        response.errors['library:s1'],
        'sync_protocol_library_transfer_out_of_scope',
      );
    });

    test('une suppression se propage au dépôt', () async {
      downloads = FakeDownloadRepository(['s1']);
      engine = SyncEngine(playlistRepo: playlists, downloadRepo: downloads);

      final response = await engine.processDomain(
        'library',
        payload([
          DeleteOperation(
            entityType: 'library',
            entityId: 's1',
            timestamp: 1,
            version: _version,
          ),
        ]),
      );
      expect(response.errors, isEmpty);
      expect(downloads.removed, ['s1']);
    });
  });

  group('pull — instantané et fusion', () {
    test('l instantané sépare Liked Songs des playlists utilisateur', () async {
      final liked = await playlists.getOrCreateLikedSongs();
      await playlists.addSong((liked as Ok).value.id, song('s1'));
      await playlists.create('Mix');

      final snapshot = await engine.snapshot(deviceId: 'dev-a');
      final value = (snapshot as Ok<SyncSnapshot, Failure>).value;

      expect(value.deviceId, 'dev-a');
      expect(value.likedSongs.map((s) => s.id), ['s1']);
      expect(value.playlists.single.name, 'Mix');
    });

    test('appliquer un instantané fait l union, sans doublon', () async {
      await playlists.create('Existe déjà');
      final existing = (await playlists.watchAll().first).single;
      await playlists.addSong(existing.id, song('local'));

      final remote = SyncSnapshot(
        deviceId: 'dev-b',
        generatedAt: 1,
        likedSongs: [song('s1'), song('s2')],
        playlists: [
          SyncPlaylistState(name: 'Existe déjà', songs: [song('remote')]),
          SyncPlaylistState(name: 'Nouvelle', songs: [song('s3')]),
        ],
      );

      final first = await engine.applySnapshot(remote);
      final summary = (first as Ok<SyncApplySummary, Failure>).value;
      expect(summary.likedSongsAdded, 2);
      expect(summary.playlistsCreated, 1);
      expect(summary.songsAdded, 2);

      final second = await engine.applySnapshot(remote);
      expect((second as Ok<SyncApplySummary, Failure>).value.isEmpty, isTrue);

      final all = await playlists.watchAll().first;
      final byName = {for (final p in all) p.name: p};
      expect(byName.keys, containsAll(['Existe déjà', 'Nouvelle']));
      expect(byName['Existe déjà']!.songs.map((s) => s.id), [
        'local',
        'remote',
      ]);
      expect(byName['Nouvelle']!.songs.map((s) => s.id), ['s3']);
    });
  });
}
