// Test de migration Drift (transfert T3 + refonte T8 2026-10-20) : les
// entrées de playlist persistent désormais `year` et `artist_ids` — la
// Bibliothèque (aimés) et les playlists relues du disque ne perdent plus ces
// métadonnées à la ré-lecture.
//
// La migration v2 → v3 doit : ouvrir un **fichier préexistant** au schéma v2
// (légué, comblé de données), ajouter les deux colonnes, relire les anciennes
// entrées proprement (`year` → null, `artist_ids` → []) puis cycler
// écriture/relecture des nouvelles colonnes. Pratique projet : base
// **réelle** (`NativeDatabase`, fichier), jamais un DAO mocké.
import 'dart:io';

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:drift/drift.dart'
    show OpeningDetails, QueryExecutor, QueryExecutorUser, Variable;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Base fichier temporaire (WAL inclus) retenue par le test, supprimée à la
/// fin. [file] est prêt à subir le schéma v2 puis la migration.
({Directory directory, File file}) tempDb() {
  final directory = Directory.systemTemp.createTempSync('anymusic-migration-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final file = File('${directory.path}${Platform.pathSeparator}anymusic.db');
  return (directory: directory, file: file);
}

/// Schéma v2 figé (avant le transfert T3) : `playlist_entries` SANS
/// `year`/`artist_ids`. Les instructions sont jouées **après** ensureOpen
/// (l'exécuteur natif n'est utilisable par [runCustom] qu'ouvert).
const _seedStatements = <String>[
  'CREATE TABLE playlists ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, '
      'cover_url TEXT NULL, '
      'is_liked_songs INTEGER NOT NULL DEFAULT 0, '
      'CHECK (length(trim(name)) > 0 AND length(name) <= 100)) STRICT;',
  'CREATE TABLE playlist_entries ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'playlist_id INTEGER NOT NULL REFERENCES playlists (id) '
      'ON DELETE CASCADE, '
      'position INTEGER NOT NULL CHECK (position >= 0), '
      'song_id TEXT NOT NULL, '
      'title TEXT NOT NULL, '
      'artists TEXT NOT NULL, '
      'album_name TEXT NULL, '
      'duration_seconds INTEGER NULL, '
      'cover_url TEXT NULL) STRICT;',
  'CREATE UNIQUE INDEX playlist_entries_playlist_song '
      'ON playlist_entries (playlist_id, song_id);',
  // Personne légale de l'ancien monde : un favori prépersisté au v2, sans
  // année ni identifiant d'artiste (métadonnées pas encore portées).
  "INSERT INTO playlists (id, name, cover_url, is_liked_songs) "
      "VALUES (1, 'Liked Songs', NULL, 1);",
  'INSERT INTO playlist_entries '
      '(id, playlist_id, position, song_id, title, artists, album_name, '
      'duration_seconds, cover_url) '
      "VALUES (1, 1, 0, 'song-legacy', 'Skyfall', '[\"Adele\"]', "
      "'21', 286, NULL);",
  // Marqueur de version : sans lui, la réouverture traiterait le fichier
  // comme une base neuve (et écraserait la donnée au lieu de migrer).
  'PRAGMA user_version = 2;',
];

/// Sème [file] au schéma v2 (création + comblement), le referme.
Future<void> seedLegacyFile(File file) async {
  final legacy = NativeDatabase(file, setup: localSetup());
  try {
    await legacy.ensureOpen(const _LegacyOpener());
    for (final statement in _seedStatements) {
      await legacy.runCustom(statement);
    }
  } finally {
    await legacy.close();
  }
}

/// Utilisateur d'ouverture minimal (pattern de `sqlite_probe_test`).
class _LegacyOpener implements QueryExecutorUser {
  const _LegacyOpener();

  @override
  int get schemaVersion => 2;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

/// Schéma v3 figé (avant la synchro v2) : `playlists` SANS
/// `updated_at`/`updated_by`, `playlist_entries` AVEC `year`/`artist_ids`,
/// aucune table `playlist_tombstones`.
const _seedStatementsV3 = <String>[
  'CREATE TABLE playlists ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'name TEXT NOT NULL, '
      'cover_url TEXT NULL, '
      'is_liked_songs INTEGER NOT NULL DEFAULT 0, '
      'CHECK (length(trim(name)) > 0 AND length(name) <= 100)) STRICT;',
  'CREATE TABLE playlist_entries ('
      'id INTEGER PRIMARY KEY AUTOINCREMENT, '
      'playlist_id INTEGER NOT NULL REFERENCES playlists (id) '
      'ON DELETE CASCADE, '
      'position INTEGER NOT NULL CHECK (position >= 0), '
      'song_id TEXT NOT NULL, '
      'title TEXT NOT NULL, '
      'artists TEXT NOT NULL, '
      'album_name TEXT NULL, '
      'duration_seconds INTEGER NULL, '
      'cover_url TEXT NULL, '
      "year TEXT NULL, "
      "artist_ids TEXT NOT NULL DEFAULT '[]') STRICT;",
  'CREATE UNIQUE INDEX playlist_entries_playlist_song '
      'ON playlist_entries (playlist_id, song_id);',
  "INSERT INTO playlists (id, name, cover_url, is_liked_songs) "
      "VALUES (1, 'Road', NULL, 0);",
  'INSERT INTO playlist_entries '
      '(id, playlist_id, position, song_id, title, artists, album_name, '
      'duration_seconds, cover_url, year, artist_ids) '
      "VALUES (1, 1, 0, 'song-v3', 'Skyfall', '[\"Adele\"]', "
      "'21', 286, NULL, '2012', '[\"art-adele\"]');",
  'PRAGMA user_version = 3;',
];

/// Sème [file] au schéma v3 (création + comblement), le referme.
Future<void> seedV3File(File file) async {
  final legacy = NativeDatabase(file, setup: localSetup());
  try {
    await legacy.ensureOpen(const _V3Opener());
    for (final statement in _seedStatementsV3) {
      await legacy.runCustom(statement);
    }
  } finally {
    await legacy.close();
  }
}

/// Utilisateur d'ouverture minimal au schéma v3.
class _V3Opener implements QueryExecutorUser {
  const _V3Opener();

  @override
  int get schemaVersion => 3;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

void main() {
  test('schemaVersion vaut 4 (migration complète)', () {
    final db = AppDatabase(memoryConnection());
    addTearDown(db.close);
    expect(db.schemaVersion, 4);
  });

  test('fichier v2 : migration 2→3 ajoute les colonnes et relit l ancienne '
      'entrée proprement (year null, artistIds vide)', () async {
    final (:directory, :file) = tempDb();
    await seedLegacyFile(file);

    // Réouverture par le vrai dépôt : la migration s'exécute à l'ouverture.
    final db = AppDatabase(fileConnection(file));
    addTearDown(db.close);
    final repository = DriftPlaylistRepository(db);
    final liked = (await repository.watchAll().first).single;

    expect(liked.isLikedSongs, isTrue);
    expect(liked.songs, hasLength(1));
    final song = liked.songs.single;
    expect(song.id, 'song-legacy');
    expect(song.title, 'Skyfall');
    expect(song.artists, ['Adele']);
    expect(song.year, isNull, reason: 'le v2 ne portait pas d année');
    expect(
      song.artistIds,
      isEmpty,
      reason: 'le v2 ne portait pas d identifiants : repli [] propre',
    );
  });

  test(
    'round-trip : écriture puis relecture de year/artistIds après migration',
    () async {
      final (:directory, :file) = tempDb();
      await seedLegacyFile(file);

      final db = AppDatabase(fileConnection(file));
      addTearDown(db.close);
      final repository = DriftPlaylistRepository(db);
      final liked = (await repository.watchAll().first).single;

      await repository.addSong(
        liked.id,
        const Song(
          id: 'song-new',
          title: 'Rolling in the Deep',
          artists: ['Adele', 'Vinyl Band'],
          artistIds: ['art-adele', 'art-vinyl'],
          albumName: '21',
          durationSeconds: 228,
          coverUrl: 'https://cdn.test/deep.jpg',
          year: '2010',
        ),
      );

      // Relecture **depuis le disque** : ce que la base ressort après écriture
      // doit redonner métadonnées et identifiants, sans perte en chemin.
      final reloaded = (await repository.watchAll().first).single;
      final songs = reloaded.songs;
      expect(songs.map((s) => s.id), contains('song-new'));
      final persisted = songs.firstWhere((s) => s.id == 'song-new');
      expect(persisted.year, '2010');
      expect(persisted.artistIds, ['art-adele', 'art-vinyl']);
    },
  );

  test(
    'base fraîche : création directe au v3, year/artistIds persistés',
    () async {
      final db = AppDatabase(memoryConnection());
      addTearDown(db.close);
      final repository = DriftPlaylistRepository(db);
      final createdResult = await repository.create('Achats');
      final created = switch (createdResult) {
        Ok(value: final playlist) => playlist,
        Err(:final failure) => fail('échec inattendu : ${failure.code}'),
      };
      const song = Song(
        id: 'q1',
        title: 'Baiser Salé',
        artists: ['Bob'],
        artistIds: ['bob-1'],
        year: '1998',
      );
      await repository.addSong(created.id, song);
      final row = (await repository.watchAll().first).single;
      expect(row.songs.single.year, '1998');
      expect(row.songs.single.artistIds, ['bob-1']);
    },
  );

  test(
    'v3_v4_seme_updated_at_et_cree_playlist_tombstones',
    () async {
      final (:directory, :file) = tempDb();
      await seedV3File(file);
      final before = DateTime.now().millisecondsSinceEpoch;

      // Réouverture par le vrai dépôt : la migration 3→4 s'exécute.
      final db = AppDatabase(fileConnection(file));
      addTearDown(db.close);
      final repository = DriftPlaylistRepository(db);
      final playlist = (await repository.watchAll().first).single;
      final after = DateTime.now().millisecondsSinceEpoch;

      expect(playlist.name, 'Road');
      // Colonnes v4 lues en SQL brut : `Playlist.updatedAt` du domaine
      // n'arrive qu'à la tâche 2.
      final row = await db
          .customSelect(
            'SELECT updated_at, updated_by FROM playlists WHERE name = ?',
            variables: [Variable<String>('Road')],
          )
          .getSingle();
      expect(
        row.read<int>('updated_at'),
        inInclusiveRange(before, after),
        reason: 'le seed v3 doit semer updated_at avec le temps de migration',
      );
      expect(
        row.read<String>('updated_by'),
        '',
        reason: 'aucun appareil connu au v3',
      );
      // Le contenu migré reste intact.
      expect(playlist.songs.single.id, 'song-v3');

      // La table de tombstones existe (requête SQL directe : la méthode
      // `putTombstone` du dépôt n'arrive qu'à la tâche suivante).
      final tombstones = await db
          .customSelect('SELECT COUNT(*) AS n FROM playlist_tombstones')
          .getSingle();
      expect(tombstones.read<int>('n'), 0);
    },
  );

  test('v4_reouverture_ne_reseed_pas', () async {
    final (:directory, :file) = tempDb();
    await seedV3File(file);

    Future<({int updatedAt, String updatedBy})> readStamp(
      AppDatabase db,
    ) async {
      final row = await db
          .customSelect('SELECT updated_at, updated_by FROM playlists')
          .getSingle();
      return (
        updatedAt: row.read<int>('updated_at'),
        updatedBy: row.read<String>('updated_by'),
      );
    }

    final first = AppDatabase(fileConnection(file));
    final seeded = await readStamp(first);
    await first.close();

    // Réouverture d'une base déjà v4 : aucun re-seed, stamp inchangé.
    final second = AppDatabase(fileConnection(file));
    addTearDown(second.close);
    final reloaded = await readStamp(second);
    expect(reloaded.updatedAt, seeded.updatedAt);
    expect(reloaded.updatedBy, seeded.updatedBy);
  });
}
