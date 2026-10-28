import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/sync/config/sync_config.dart';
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

  // ---------------------------------------------------------------------------
  // Synchro v2 « le plus récent gagne » (spec §5-§7) : fusion LWW par playlist,
  // renommages détectés, tombstones. Harnais SyncDevice (horloge pilotable).
  // ---------------------------------------------------------------------------
  group('fusion v2 — le plus récent gagne', () {
    late SyncDevice device;

    setUp(() {
      device = SyncDevice.create(deviceId: 'dev-a', nowMs: 1000);
    });

    tearDown(() => device.close());

    test(
      'sans_baseline_les_deux_cotes_ont_change_union_restaure_les_44',
      () async {
        final localIds = [
          for (var i = 1; i <= 44; i++) 'l${i.toString().padLeft(2, '0')}',
        ];
        final remoteIds = localIds.sublist(15); // 29 titres présents ailleurs.
        await device.create('Mix', songIds: localIds);

        final summary = await device.apply(
          remoteSnapshot([
            remoteState('Mix', remoteIds, updatedAt: 5000, updatedBy: 'dev-b'),
          ]),
        );

        final ids = await device.idsOf('Mix');
        expect(ids, hasLength(44));
        // Union ordonnée : le côté le plus récent d'abord, puis les manquants.
        expect(ids, [...remoteIds, ...localIds.sublist(0, 15)]);
        expect(summary.statesWritten, 1);
        expect(summary.mergedContents['Mix'], hasLength(44));
      },
    );

    test('local_inchange_distant_gagne_la_suppression_se_propage', () async {
      final baseline = SyncBaseline(
        playlistSongIds: {
          'Road': {'a', 'b'},
        },
      );
      await device.create('Road', songIds: ['a', 'b']);

      final summary = await device.apply(
        remoteSnapshot([
          remoteState('Road', ['b'], updatedAt: 5000, updatedBy: 'dev-b'),
        ]),
        baseline: baseline,
      );

      expect(await device.idsOf('Road'), ['b']);
      expect(summary.statesWritten, 1);
    });

    test('local_change_distant_inchange_local_gagne', () async {
      final baseline = SyncBaseline(
        playlistSongIds: {
          'Road': {'a', 'b'},
        },
      );
      await device.create('Road', songIds: ['a', 'b', 'x']);

      final summary = await device.apply(
        remoteSnapshot([
          remoteState('Road', ['a', 'b'], updatedAt: 500, updatedBy: 'dev-b'),
        ]),
        baseline: baseline,
      );

      expect(await device.idsOf('Road'), ['a', 'b', 'x']);
      expect(summary.isEmpty, isTrue);
    });

    test(
      'les_deux_ont_change_union_ordre_plus_premier_et_entite_locale',
      () async {
        await device.create('Road', songIds: ['a', 'b']);
        final remoteA = Song(
          id: 'a',
          title: 'Autre titre',
          artists: const ['Autre'],
          durationSeconds: 1,
        );
        final remote = SyncPlaylistState(
          name: 'Road',
          songs: [remoteA, song('c')],
          updatedAt: 2000,
          updatedBy: 'dev-b',
        );

        final summary = await device.apply(remoteSnapshot([remote]));

        expect(await device.idsOf('Road'), ['a', 'c', 'b']);
        final local = await device.byName('Road');
        expect(local!.songs.first.title, 'Titre a'); // entité locale conservée.
        expect(summary.statesWritten, 1);
      },
    );

    test('etat_identique_aucune_ecriture_deuxieme_application', () async {
      final snapshot = remoteSnapshot([
        remoteState('Road', ['a', 'b'], updatedAt: 2000, updatedBy: 'dev-b'),
      ]);
      final first = await device.apply(snapshot);
      expect(first.statesWritten, 1);

      var emissions = 0;
      final subscription = device.playlists.watchAll().listen(
        (_) => emissions++,
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final before = emissions;

      final second = await device.apply(snapshot);
      expect(second.isEmpty, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(emissions, before); // Aucune écriture → aucun flux re-déclenché.
      await subscription.cancel();
    });

    test('stamps_distant_plus_recents_seulement_adopte', () async {
      // a) distant plus récent → adoption.
      await device.create('Road', songIds: ['a']);
      await device.apply(
        remoteSnapshot([
          remoteState('Road', ['a'], updatedAt: 2000, updatedBy: 'dev-b'),
        ]),
      );
      final adopted = await device.byName('Road');
      expect(adopted!.updatedAt, 2000);
      expect(adopted.updatedBy, 'dev-b');
      expect(adopted.songs.map((s) => s.id), ['a']);

      // b) distant plus ancien → stamps locaux intacts.
      final other = SyncDevice.create(deviceId: 'dev-c', nowMs: 1000);
      addTearDown(other.close);
      await other.create('Road', songIds: ['a']);
      final summary = await other.apply(
        remoteSnapshot([
          remoteState('Road', ['a'], updatedAt: 500, updatedBy: 'dev-b'),
        ]),
      );
      final kept = await other.byName('Road');
      expect(kept!.updatedAt, 1000);
      expect(kept.updatedBy, '');
      expect(summary.isEmpty, isTrue);
    });

    test('renommage_simple_par_baseline', () async {
      final baseline = SyncBaseline(
        playlistSongIds: {
          'Road': {'a', 'b'},
        },
      );
      await device.create('Road', songIds: ['a', 'b']);

      await device.apply(
        remoteSnapshot([
          remoteState(
            'Road trip',
            ['a', 'b'],
            updatedAt: 2000,
            updatedBy: 'dev-b',
          ),
        ]),
        baseline: baseline,
      );

      expect(await device.names(), ['Road trip']);
      expect(await device.idsOf('Road trip'), ['a', 'b']);
      final renamed = await device.byName('Road trip');
      expect(renamed!.updatedAt, 2000); // max(1000, 2000) du renommage.
    });

    test('renommage_signale_l_ancien_nom_pour_la_baseline', () async {
      // L'ancien nom doit sortir dans `removedNames` : la baseline se
      // re-cléfée sous le nom adopté, sans clé fantôme (spec §9.4).
      final baseline = SyncBaseline(
        playlistSongIds: {
          'Road': {'a', 'b'},
        },
      );
      await device.create('Road', songIds: ['a', 'b']);

      final summary = await device.apply(
        remoteSnapshot([
          remoteState(
            'Road trip',
            ['a', 'b'],
            updatedAt: 2000,
            updatedBy: 'dev-b',
          ),
        ]),
        baseline: baseline,
      );

      expect(summary.removedNames, contains('Road'));
      expect(summary.mergedContents['Road trip'], {'a', 'b'});
    });

    test('renommage_par_egalite_sans_baseline_candidat_unique', () async {
      await device.create('Road', songIds: ['a', 'b']);

      await device.apply(
        remoteSnapshot([
          remoteState(
            'Road trip',
            ['a', 'b'],
            updatedAt: 2000,
            updatedBy: 'dev-b',
          ),
        ]),
      );

      expect(await device.names(), ['Road trip']);
      expect(await device.idsOf('Road trip'), ['a', 'b']);
    });

    test('renommage_sur_contenu_vide_cree_un_doublon_sans_perte', () async {
      await device.create('Road');

      final summary = await device.apply(
        remoteSnapshot([
          remoteState(
            'Road trip',
            const [],
            updatedAt: 2000,
            updatedBy: 'dev-b',
          ),
        ]),
      );

      expect(await device.names(), containsAll(['Road', 'Road trip']));
      expect(await device.idsOf('Road'), isEmpty);
      expect(summary.playlistsCreated, 1);
    });

    test('etat_inchange_vs_baseline_sans_match_local_ignore', () async {
      final baseline = SyncBaseline(
        playlistSongIds: {
          'Road': {'a', 'b'},
        },
      );
      await device.create('Autre', songIds: ['z']);

      final summary = await device.apply(
        remoteSnapshot([
          remoteState(
            'Road trip',
            ['a', 'b'],
            updatedAt: 5000,
            updatedBy: 'dev-b',
          ),
        ]),
        baseline: baseline,
      );

      expect(await device.names(), ['Autre']);
      expect(summary.isEmpty, isTrue);
    });

    test('renommage_edition_concurrente_duplique_sans_perte', () async {
      final baseline = SyncBaseline(
        playlistSongIds: {
          'Road': {'a', 'b'},
        },
      );
      await device.create('Road', songIds: ['a', 'b', 'x']);

      final summary = await device.apply(
        remoteSnapshot([
          remoteState(
            'Road trip',
            ['a', 'b', 'c'],
            updatedAt: 5000,
            updatedBy: 'dev-b',
          ),
        ]),
        baseline: baseline,
      );

      expect(await device.idsOf('Road'), ['a', 'b', 'x']);
      expect(await device.idsOf('Road trip'), ['a', 'b', 'c']);
      expect(summary.playlistsCreated, 1);
    });

    test('liked_songs_distant_s_applique_sur_getOrCreate', () async {
      final summary = await device.apply(
        remoteSnapshot([
          remoteState(
            kLikedSongsName,
            ['a', 'b'],
            updatedAt: 2000,
            updatedBy: 'dev-b',
          ),
        ]),
      );

      final liked = await device.byName(kLikedSongsName);
      expect(liked, isNotNull);
      expect(
        liked!.isLikedSongs,
        isTrue,
      ); // Création paresseuse, pas générique.
      expect(liked.songs.map((s) => s.id), ['a', 'b']);
      expect(liked.updatedAt, 2000);
      expect(liked.updatedBy, 'dev-b');
      expect(summary.statesWritten, 1);
    });

    test('liked_songs_jamais_renommee_par_le_pair', () async {
      final liked =
          (await device.playlists.getOrCreateLikedSongs() as Ok).value;
      await device.playlists.addSong(liked.id, song('a'));
      await device.playlists.addSong(liked.id, song('b'));

      final summary = await device.apply(
        remoteSnapshot([
          remoteState('Road', ['a', 'b'], updatedAt: 5000, updatedBy: 'dev-b'),
        ]),
      );

      final localLiked = await device.byName(kLikedSongsName);
      expect(localLiked!.isLikedSongs, isTrue);
      expect(localLiked.songs.map((s) => s.id), ['a', 'b']);
      // Jamais candidate de renommage : l'état distant devient une playlist.
      expect(await device.idsOf('Road'), ['a', 'b']);
      expect(summary.playlistsCreated, 1);
    });

    test('tombstone_supprime_si_local_inchange', () async {
      final baseline = SyncBaseline(
        playlistSongIds: {
          'Road': {'a', 'b'},
        },
      );
      await device.create('Road', songIds: ['a', 'b']);

      final summary = await device.apply(
        remoteSnapshot(
          const [],
          tombstones: [
            SyncTombstone(name: 'Road', deletedAt: 5000, deletedBy: 'dev-b'),
          ],
        ),
        baseline: baseline,
      );

      expect(await device.byName('Road'), isNull);
      expect(summary.tombstonesApplied, 1);
      expect(summary.removedNames, contains('Road'));
    });

    test('tombstone_rejete_survit_et_adopte_le_stamp', () async {
      final deletedAt = DateTime.now().millisecondsSinceEpoch;
      final baseline = SyncBaseline(
        playlistSongIds: {
          'Road': {'a', 'b'},
        },
      );
      await device.create('Road', songIds: ['a', 'b', 'x']); // Local changé.

      final summary = await device.apply(
        remoteSnapshot(
          const [],
          tombstones: [
            SyncTombstone(
              name: 'Road',
              deletedAt: deletedAt,
              deletedBy: 'dev-b',
            ),
          ],
        ),
        baseline: baseline,
      );

      final local = await device.byName('Road');
      expect(local, isNotNull);
      expect(local!.songs.map((s) => s.id), ['a', 'b', 'x']);
      expect(local.updatedAt, deletedAt);
      expect(local.updatedBy, 'dev-b');
      expect(summary.tombstonesApplied, 0);
      expect(summary.mergedContents['Road'], containsAll(['a', 'b', 'x']));
      final stored = (await device.playlists.listTombstones() as Ok).value;
      expect(
        stored.map((t) => t.name),
        contains('Road'),
      ); // Stockée quand même.
    });

    test('tombstone_egale_le_stamp_locale_survit', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      device.setNow(now);
      await device.create('Road', songIds: ['a']);

      final summary = await device.apply(
        remoteSnapshot(
          const [],
          tombstones: [
            SyncTombstone(name: 'Road', deletedAt: now, deletedBy: 'dev-b'),
          ],
        ),
      );

      expect(
        await device.byName('Road'),
        isNotNull,
      ); // Égalité stricte : survit.
      expect(summary.tombstonesApplied, 0);
    });

    test('tombstone_sur_liked_songs_ignoree', () async {
      final deletedAt = DateTime.now().millisecondsSinceEpoch;
      final liked =
          (await device.playlists.getOrCreateLikedSongs() as Ok).value;
      await device.playlists.addSong(liked.id, song('a'));

      final summary = await device.apply(
        remoteSnapshot(
          const [],
          tombstones: [
            SyncTombstone(
              name: kLikedSongsName,
              deletedAt: deletedAt,
              deletedBy: 'dev-b',
            ),
          ],
        ),
      );

      final localLiked = await device.byName(kLikedSongsName);
      expect(localLiked, isNotNull);
      expect(localLiked!.songs, hasLength(1));
      expect(summary.tombstonesApplied, 0);
      final stored = (await device.playlists.listTombstones() as Ok).value;
      expect(stored.map((t) => t.name), contains(kLikedSongsName));
    });

    test('etat_plus_ancien_que_la_tombstone_locale_ignore', () async {
      device.setNow(5000);
      await device.create('Road', songIds: ['a']);
      final local = await device.byName('Road');
      final removed = await device.playlists.remove(local!.id);
      expect((removed as Ok).value, isTrue); // Tombe locale (5000, '').

      final summary = await device.apply(
        remoteSnapshot([
          remoteState('Road', ['a'], updatedAt: 3000, updatedBy: 'dev-b'),
        ]),
      );

      expect(await device.byName('Road'), isNull); // §7.0 : aucune création.
      expect(summary.isEmpty, isTrue);
    });

    test('process_state_renvoie_les_failures', () async {
      final response = await device.process(
        remoteMessage([
          const SyncPlaylistState(name: '   ', songs: []),
          remoteState('Valide', ['a'], updatedAt: 5000, updatedBy: 'dev-b'),
        ]),
      );

      expect(response.protocolVersion, kSyncProtocolVersion);
      expect(response.failures, hasLength(1));
      expect(response.failures.single.code, 'invalid_name');
      // Cycle comptable : l'état valide s'applique malgré l'échec typé.
      expect(await device.idsOf('Valide'), ['a']);
    });

    test(
      'snapshot_porte_tous_les_etats_incluant_liked_songs_et_les_tombstones',
      () async {
        final liked =
            (await device.playlists.getOrCreateLikedSongs() as Ok).value;
        await device.playlists.addSong(liked.id, song('a'));
        await device.create('Road', songIds: ['b']);
        await device.create('Mix', songIds: ['c']);
        device.setNow(6000);
        final victim = await device.byName('Road');
        await device.playlists.remove(victim!.id);

        final snapshot = await device.export();

        expect(snapshot.protocolVersion, kSyncProtocolVersion);
        expect(snapshot.deviceId, 'dev-a');
        expect(snapshot.states, hasLength(2)); // Liked Songs + Mix.
        final byName = {for (final s in snapshot.states) s.name: s};
        expect(byName[kLikedSongsName], isNotNull);
        expect(byName['Mix']!.songs.single.id, 'c');
        expect(
          byName['Mix']!.updatedBy,
          'dev-a', // '' local substitué à la frontière.
        );
        expect(snapshot.tombstones.single.name, 'Road');
        expect(snapshot.tombstones.single.deletedAt, 6000);
        expect(snapshot.tombstones.single.deletedBy, 'dev-a');
      },
    );

    test('purge_des_tombstones_de_plus_de_30_jours', () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      const dayMs = 24 * 60 * 60 * 1000;
      await device.playlists.putTombstone('Vieille', now - 31 * dayMs, 'dev-b');
      await device.playlists.putTombstone('Recente', now - 2 * dayMs, 'dev-b');

      await device.apply(remoteSnapshot(const []));

      final stored = (await device.playlists.listTombstones() as Ok).value;
      expect(stored.map((t) => t.name), isNot(contains('Vieille')));
      expect(stored.map((t) => t.name), contains('Recente'));
    });
  });
}
