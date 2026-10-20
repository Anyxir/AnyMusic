/// Base de données AnyMusic (Phase D, tâche 5) : premier socle Drift du
/// projet, tables `playlists` + `playlist_entries` (spec §7).
///
/// `schemaVersion` vaut 2 : migration v1→v2 ajoute la colonne `is_liked_songs`
/// sur `playlists` pour la playlist spéciale "Liked Songs".
library;

import 'package:drift/drift.dart';

import 'tables/playlist_tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [Playlists, PlaylistEntries])
class AppDatabase extends _$AppDatabase {
  /// Base sur n'importe quel exécuteur Drift (mémoire, fichier, isolat).
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    // Schéma neuf : création simple, aucun seed (jamais de contenu inventé).
    onCreate: (m) async => m.createAll(),

    // Migration v1 → v2 : ajoute la colonne `is_liked_songs` (bool, défaut false)
    // pour la playlist "Liked Songs".
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(playlists, playlists.isLikedSongs);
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
