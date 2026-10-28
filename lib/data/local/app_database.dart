/// Base de données AnyMusic (Phase D, tâche 5) : socle Drift du projet,
/// tables `playlists` + `playlist_entries` + `playlist_tombstones` (spec §7).
///
/// `schemaVersion` vaut 4 :
/// - v1 → v2 : colonne `is_liked_songs` sur `playlists` (playlist spéciale
///   "Liked Songs") ;
/// - v2 → v3 (refonte 2026-10-20, transfert T3) : colonnes `year` et
///   `artist_ids` sur `playlist_entries` — les métadonnées du domaine
///   ([Song.year] / [Song.artistIds]) persistent avec les entrées ; les
///   lignes v2 migrées repartent avec `year = NULL` et `artist_ids = '[]'` ;
/// - v3 → v4 (synchro v2 « le plus récent gagne », 2026-10-28) : colonnes
///   `updated_at` / `updated_by` sur `playlists` (arbitrage LWW par playlist,
///   bumps uniquement sur le contenu) + table `playlist_tombstones` (les
///   suppressions voyagent explicitement). Les lignes v3 migrées sont
///   **semées** avec l'heure de migration et `updated_by = ''` (aucun
///   appareil n'est l'auteur connu) : ce seed donne au premier cycle de
///   synchro un état « tout changé depuis zéro » qui fait **union** — c'est
///   ce qui restaure les titres perdus sans jamais en écraser.
library;

import 'package:drift/drift.dart';

import 'tables/playlist_tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [Playlists, PlaylistEntries, PlaylistTombstones])
class AppDatabase extends _$AppDatabase {
  /// Base sur n'importe quel exécuteur Drift (mémoire, fichier, isolat).
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 4;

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
    // - v3 → v4 : colonnes `updated_at` (INTEGER NOT NULL DEFAULT 0) et
    //   `updated_by` (TEXT NOT NULL DEFAULT '') sur `playlists`, table
    //   `playlist_tombstones`, puis seed des lignes migrées avec l'heure de
    //   migration (voir ci-dessus : le seed est la garantie d'union au
    //   premier cycle, donc de non-perte).
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(playlists, playlists.isLikedSongs);
      }
      if (from < 3) {
        await m.addColumn(playlistEntries, playlistEntries.year);
        await m.addColumn(playlistEntries, playlistEntries.artistIds);
      }
      if (from < 4) {
        await m.addColumn(playlists, playlists.updatedAt);
        await m.addColumn(playlists, playlists.updatedBy);
        await m.createTable(playlistTombstones);
        // Seed : chaque playlist léguée « change depuis ce moment » (l'heure
        // de migration) et « écrite par personne » ('' ≡ local). Sans ce
        // seed, `updated_at = 0` la ferait passer pour immémoriale et la
        // moindre édition distante plus récente l'écraserait.
        await customStatement(
          'UPDATE playlists SET updated_at = ?, updated_by = ?',
          [DateTime.now().millisecondsSinceEpoch, ''],
        );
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
