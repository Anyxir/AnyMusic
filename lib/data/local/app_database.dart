/// Base de données AnyMusic (Phase D, tâche 5) : premier socle Drift du
/// projet, tables `playlists` + `playlist_entries` (spec §7).
///
/// `schemaVersion` vaut 3 :
/// - v1 → v2 : colonne `is_liked_songs` sur `playlists` (playlist spéciale
///   "Liked Songs") ;
/// - v2 → v3 (refonte 2026-10-20, transfert T3) : colonnes `year` et
///   `artist_ids` sur `playlist_entries` — les métadonnées du domaine
///   ([Song.year] / [Song.artistIds]) persistent avec les entrées ; les
///   lignes v2 migrées repartent avec `year = NULL` et `artist_ids = '[]'`.
library;

import 'package:drift/drift.dart';

import 'tables/playlist_tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [Playlists, PlaylistEntries])
class AppDatabase extends _$AppDatabase {
  /// Base sur n'importe quel exécuteur Drift (mémoire, fichier, isolat).
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    // Schéma neuf : création simple, aucun seed (jamais de contenu inventé).
    onCreate: (m) async => m.createAll(),

    // Migrations cumulées :
    // - v1 → v2 : colonne `is_liked_songs` (bool, défaut false) pour la
    //   playlist "Liked Songs" ;
    // - v2 → v3 : colonnes `year` (TEXT, nullable) et `artist_ids` (TEXT NOT
    //   NULL DEFAULT '[]', tableau JSON) sur `playlist_entries` — l'ALTER
    //   TABLE remplit les anciennes lignes avec les valeurs par défaut
    //   (repli propre, aucune donnée dérivée ni inventée).
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(playlists, playlists.isLikedSongs);
      }
      if (from < 3) {
        await m.addColumn(playlistEntries, playlistEntries.year);
        await m.addColumn(playlistEntries, playlistEntries.artistIds);
      }
    },

    // Pragmas ré-affirmés **à chaque ouverture** : ils sont par connexion et
    // non écrits dans le fichier, donc une connexion sans `DatabaseSetup`
    // (exécuteur de test, futur exécuteur isolat) doit les recevoir ici.
    // C'est ce qui rend le `ON DELETE CASCADE` fiable : sans
    // `foreign_keys = ON`, SQLite supprime la playlist et laisse ses entrées
    // orphelines — en silence.
    beforeOpen: (details) async {
      await customStatement('PRAGMA journal_mode = WAL;');
      await customStatement('PRAGMA synchronous = FULL;');
      await customStatement('PRAGMA foreign_keys = ON;');
      await customStatement('PRAGMA busy_timeout = 5000;');
    },
  );
}
