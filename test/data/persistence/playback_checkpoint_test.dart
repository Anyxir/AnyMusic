/// Tests du point de reprise de lecture (spec D4, plan T4) : la persistance
/// JSON versionnée de la file d'attente. Un checkpoint corrompu, absent ou
/// d'une autre version rend `null` — jamais une exception, jamais une lecture
/// fantôme.
library;

import 'dart:convert';

import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un morceau entièrement renseigné (tous les champs de domaine persistés).
const Song kFullSong = Song(
  id: 'a',
  title: 'Titre A',
  artists: ['Artiste A', 'Artiste B'],
  albumName: 'Album A',
  durationSeconds: 201,
  coverUrl: 'https://img.example/a.jpg',
  year: '2024',
  artistIds: ['ar1', ''],
);

/// Un morceau minimal (champs optionnels tous `null`).
const Song kMinimalSong = Song(
  id: 'b',
  title: 'Titre B',
  artists: ['Artiste C'],
);

const PlaybackCheckpoint kCheckpoint = PlaybackCheckpoint(
  queue: [kFullSong, kMinimalSong],
  currentIndex: 1,
  position: Duration(seconds: 42),
  repeatMode: RepeatMode.all,
  shuffle: true,
  updatedAt: 1730000000000,
);

void main() {
  group('PlaybackCheckpoint — JSON', () {
    test('aller-retour JSON complet (queue, index, position, modes)', () {
      final restored = PlaybackCheckpoint.fromJson(kCheckpoint.toJson());

      expect(restored, isNotNull);
      expect(restored, kCheckpoint);
      expect(restored!.queue, [kFullSong, kMinimalSong]);
      expect(restored.currentIndex, 1);
      expect(restored.position, const Duration(seconds: 42));
      expect(restored.repeatMode, RepeatMode.all);
      expect(restored.shuffle, isTrue);
      expect(restored.updatedAt, 1730000000000);
    });

    test('le flux résolu n\'est pas persisté (re-résolu au réveil)', () {
      const resolved = Song(
        id: 'c',
        title: 'Titre C',
        artists: ['Artiste C'],
        resolvedStream: MediaStream(
          url: 'https://stream.example/c.mp4',
          qualityLabel: '320kbps',
          bitrateKbps: 320,
          container: 'mp4',
        ),
      );
      const checkpoint = PlaybackCheckpoint(
        queue: [resolved],
        currentIndex: 0,
        position: Duration.zero,
        repeatMode: RepeatMode.off,
        shuffle: false,
        updatedAt: 1,
      );

      final restored = PlaybackCheckpoint.fromJson(checkpoint.toJson());

      expect(restored!.queue.single.resolvedStream, isNull);
      expect(restored.queue.single.id, 'c');
      expect(restored.queue.single.title, 'Titre C');
    });

    test('la forme attend exactement la version 1', () {
      expect(PlaybackCheckpoint.kVersion, 1);
      expect(kCheckpoint.toJson()['version'], PlaybackCheckpoint.kVersion);
    });

    test('JSON sans version → null', () {
      expect(PlaybackCheckpoint.fromJson(<String, Object?>{}), isNull);
    });

    test('ancienne forme (version différente) → null', () {
      expect(
        PlaybackCheckpoint.fromJson(<String, Object?>{'version': 0}),
        isNull,
      );
      expect(
        PlaybackCheckpoint.fromJson(<String, Object?>{'version': 2}),
        isNull,
      );
    });

    test('forme v1 mais champs illisibles → null (pas d\'exception)', () {
      expect(
        PlaybackCheckpoint.fromJson(<String, Object?>{
          'version': 1,
          'queue': 'pas une liste',
        }),
        isNull,
      );
      expect(
        PlaybackCheckpoint.fromJson(<String, Object?>{
          'version': 1,
          'queue': <Object?>[],
          'currentIndex': 'pas un entier',
        }),
        isNull,
      );
    });
  });

  group('PlaybackCheckpoint — SharedPreferences', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('checkpoint absent → null (jamais d\'exception)', () async {
      final prefs = await SharedPreferences.getInstance();

      expect(PlaybackCheckpoint.load(prefs), isNull);
    });

    test('save écrit UNE valeur JSON sous kPrefKey, load relit égal', () async {
      final prefs = await SharedPreferences.getInstance();

      await kCheckpoint.save(prefs);

      expect(prefs.getKeys(), {PlaybackCheckpoint.kPrefKey});
      final raw = prefs.getString(PlaybackCheckpoint.kPrefKey);
      expect(raw, isNotNull);
      final decoded = jsonDecode(raw!);
      expect(decoded, isA<Map<Object?, Object?>>());
      expect(
        (decoded as Map<Object?, Object?>)['version'],
        PlaybackCheckpoint.kVersion,
      );
      expect(PlaybackCheckpoint.load(prefs), kCheckpoint);
    });

    test('valeur corrompu au stockage → null (pas d\'exception)', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        PlaybackCheckpoint.kPrefKey: '{"version": 1, "queue": ',
      });
      final prefs = await SharedPreferences.getInstance();

      expect(PlaybackCheckpoint.load(prefs), isNull);
    });

    test(
      'écrire un second checkpoint remplace le premier (une seule clé)',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await kCheckpoint.save(prefs);
        final second = PlaybackCheckpoint(
          queue: const [kMinimalSong],
          currentIndex: 0,
          position: const Duration(seconds: 7),
          repeatMode: RepeatMode.off,
          shuffle: false,
          updatedAt: kCheckpoint.updatedAt + 1,
        );

        await second.save(prefs);

        expect(prefs.getKeys(), {PlaybackCheckpoint.kPrefKey});
        expect(PlaybackCheckpoint.load(prefs), second);
      },
    );
  });
}
