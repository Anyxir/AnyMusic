import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_test_support.dart';

void main() {
  group('sérialisation', () {
    test('un morceau fait un aller-retour sans perte', () {
      final original = song('s1');
      final restored = songFromJson(songToJson(original));

      expect(restored, isNotNull);
      expect(restored!.id, original.id);
      expect(restored.title, original.title);
      expect(restored.artists, original.artists);
      expect(restored.albumName, original.albumName);
      expect(restored.durationSeconds, original.durationSeconds);
      expect(restored.coverUrl, original.coverUrl);
    });

    test('un morceau incomplet est refusé, jamais inventé', () {
      expect(songFromJson({'id': 's1'}), isNull);
      expect(songFromJson({'id': '', 'title': 'x', 'artists': []}), isNull);
      expect(
        songFromJson({
          'id': 's1',
          'title': 'x',
          'artists': [1],
        }),
        isNull,
      );
    });

    test('la liste de morceaux ignore les entrées invalides', () {
      final songs = songsFromJson([
        songToJson(song('a')),
        {'id': 'broken'},
        songToJson(song('b')),
      ]);
      expect(songs.map((s) => s.id), ['a', 'b']);
    });
  });

  group('FullSyncPayload', () {
    FullSyncPayload payload() => FullSyncPayload(
      library: const SyncDomainPayload(
        operations: [
          DeleteOperation(
            entityType: 'library',
            entityId: 'd1',
            timestamp: 10,
            version: RecordVersion(
              deviceId: 'dev-a',
              counter: 0,
              timestamp: 10,
            ),
          ),
        ],
        deviceId: 'dev-a',
        timestamp: 10,
      ),
      playlists: SyncDomainPayload(
        operations: [
          CreateOperation(
            entityType: 'playlist',
            entityId: 'Road trip',
            timestamp: 11,
            version: const RecordVersion(
              deviceId: 'dev-a',
              counter: 0,
              timestamp: 11,
            ),
            payload: {
              'name': 'Road trip',
              'coverUrl': null,
              'songs': [songToJson(song('s1'))],
            },
          ),
        ],
        deviceId: 'dev-a',
        timestamp: 11,
      ),
      favorites: SyncDomainPayload(
        operations: [
          CreateOperation(
            entityType: 'favorite',
            entityId: 's2',
            timestamp: 12,
            version: const RecordVersion(
              deviceId: 'dev-a',
              counter: 0,
              timestamp: 12,
            ),
            payload: songToJson(song('s2')),
          ),
        ],
        deviceId: 'dev-a',
        timestamp: 12,
      ),
      deviceId: 'dev-a',
      timestamp: 12,
    );

    test('aller-retour JSON complet', () {
      final decoded = deserializeFromJson(
        jsonEncode(payload().toJson()),
        FullSyncPayload.fromJson,
      );
      expect(decoded, isA<Ok<FullSyncPayload, Failure>>());
      final value = (decoded as Ok<FullSyncPayload, Failure>).value;

      expect(value.deviceId, 'dev-a');
      expect(value.library.operations.single, isA<DeleteOperation>());
      final create = value.playlists.operations.single as CreateOperation;
      expect(create.entityId, 'Road trip');
      expect((create.payload['songs'] as List).length, 1);
      expect(value.favorites.operations.single.entityId, 's2');
      expect(value.isEmpty, isFalse);
    });

    test('un payload vide est signalé comme vide', () {
      const empty = FullSyncPayload(
        library: SyncDomainPayload(
          operations: [],
          deviceId: 'dev-a',
          timestamp: 0,
        ),
        playlists: SyncDomainPayload(
          operations: [],
          deviceId: 'dev-a',
          timestamp: 0,
        ),
        favorites: SyncDomainPayload(
          operations: [],
          deviceId: 'dev-a',
          timestamp: 0,
        ),
        deviceId: 'dev-a',
        timestamp: 0,
      );
      expect(empty.isEmpty, isTrue);
    });

    test('un type d opération inconnu lève un échec de protocole typé', () {
      expect(
        () => SyncOperation.fromJson({
          'kind': 'teleport',
          'entityType': 'favorite',
          'entityId': 'x',
          'timestamp': 0,
          'version': const RecordVersion(
            deviceId: 'd',
            counter: 0,
            timestamp: 0,
          ).toJson(),
        }),
        throwsA(isA<SyncProtocolFailure>()),
      );
    });
  });

  group('SyncSnapshot', () {
    test('aller-retour JSON', () {
      final snapshot = SyncSnapshot(
        deviceId: 'dev-b',
        generatedAt: 42,
        likedSongs: [song('s1')],
        playlists: [
          SyncPlaylistState(
            name: 'Chill',
            coverUrl: 'https://example.test/cover.jpg',
            songs: [song('s2'), song('s3')],
          ),
        ],
      );

      final decoded = SyncSnapshot.fromJson(
        jsonDecode(jsonEncode(snapshot.toJson())) as Map<String, Object?>,
      );

      expect(decoded.deviceId, 'dev-b');
      expect(decoded.generatedAt, 42);
      expect(decoded.likedSongs.single.id, 's1');
      expect(decoded.playlists.single.name, 'Chill');
      expect(decoded.playlists.single.songs.map((s) => s.id), ['s2', 's3']);
    });
  });

  group('bornes de payload', () {
    test('un payload de plus de 256 Ko est refusé', () {
      final huge = 'x' * (kMaxPayloadBytes + 1);
      final result = serializeToJson({'data': huge});

      expect(result, isA<Err<String, Failure>>());
      final failure = (result as Err<String, Failure>).failure;
      expect(failure, isA<SyncValidationFailure>());
      expect(failure.code, contains('payload_too_large'));
    });

    test('un JSON non-objet est refusé à la désérialisation', () {
      final result = deserializeFromJson('[1,2,3]', (json) => json);
      expect(result, isA<Err<Object, Failure>>());
    });
  });

  group('protocole v2 — états et tombstones', () {
    test('version_est_2', () {
      expect(kSyncProtocolVersion, 2);
      expect(kSyncProtocolVersionError, 'protocol_version');
    });

    test('etat_playlists_aller_retour', () {
      final state = SyncPlaylistState(
        name: 'Road trip',
        coverUrl: 'https://example.test/c.jpg',
        songs: [song('s1'), song('s2')],
        updatedAt: 1700000000000,
        updatedBy: 'device-b',
      );

      final decoded = SyncPlaylistState.fromJson(
        jsonDecode(jsonEncode(state.toJson())) as Map<String, Object?>,
      );

      expect(decoded, state, reason: 'égalité de valeur, stamps inclus');
      expect(decoded.updatedAt, 1700000000000);
      expect(decoded.updatedBy, 'device-b');
    });

    test('etat_sans_stamps_recoit_les_defauts', () {
      // Un état v1 (sans stamps) doit déchiffrer en « immémorial » (0/''),
      // jamais lever : la tolérance est au niveau du message, pas de l'état.
      final decoded = SyncPlaylistState.fromJson({
        'name': 'Road',
        'songs': <Object?>[],
      });
      expect(decoded.updatedAt, 0);
      expect(decoded.updatedBy, '');
    });

    test('tombstone_aller_retour', () {
      const tomb = SyncTombstone(
        name: 'Chill',
        deletedAt: 1700000001000,
        deletedBy: 'device-a',
      );

      final decoded = SyncTombstone.fromJson(
        jsonDecode(jsonEncode(tomb.toJson())) as Map<String, Object?>,
      );

      expect(decoded, tomb);
    });

    test('message_aller_retour', () {
      final message = SyncStateMessage(
        protocolVersion: kSyncProtocolVersion,
        deviceId: 'dev-a',
        timestamp: 99,
        states: [
          SyncPlaylistState(
            name: 'Road',
            songs: [song('s1')],
            updatedAt: 5,
            updatedBy: '',
          ),
        ],
        tombstones: const [
          SyncTombstone(name: 'Chill', deletedAt: 7, deletedBy: 'dev-a'),
        ],
      );

      final decoded = SyncStateMessage.fromJson(
        jsonDecode(jsonEncode(message.toJson())) as Map<String, Object?>,
      );

      expect(decoded, message);
      expect(decoded.protocolVersion, 2);
      expect(decoded.states.single.name, 'Road');
      expect(decoded.tombstones.single.name, 'Chill');
    });

    test('ancien_format_ops_rejete', () {
      // Un corps v1 (ni `protocolVersion`, ni `states`) doit être refusé à la
      // porte : un pair v1 n'a pas la notion d'état.
      expect(
        () => SyncStateMessage.fromJson({
          'deviceId': 'dev-a',
          'timestamp': 0,
          'library': <Object?>[],
        }),
        throwsA(isA<SyncProtocolFailure>()),
      );
    });

    test('reponse_porte_les_failures', () {
      final response = SyncStateResponse(
        protocolVersion: kSyncProtocolVersion,
        deviceId: 'dev-b',
        timestamp: 10,
        failures: const [
          SyncError(
            entityType: 'playlist',
            entityId: 'Road',
            code: 'invalid_name',
            message: 'invalid_name',
          ),
        ],
      );

      final decoded = SyncStateResponse.fromJson(
        jsonDecode(jsonEncode(response.toJson())) as Map<String, Object?>,
      );

      expect(decoded, response);
      expect(decoded.failures.single.code, 'invalid_name');
    });
  });
}
