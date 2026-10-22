/// Tables du socle playlists (Phase D, tâche 5) — premier schéma Drift du
/// projet (spec §7 : `playlists` + `playlist_entries` avec `position`).
///
/// Ce fichier est le **seul** de `lib/domain/`… non : le seul, avec
/// `app_database.dart`, à dépendre de `package:drift` côté définition. Les
/// invariants du stockage sont portés par le schéma lui-même, pas par des
/// garde-fous d'appelant :
/// - tables `STRICT` (aucune coercition silencieuse de type) ;
/// - `CHECK` sur le nom (jamais vide après trim, borné) et la position
///   (jamais négative) ;
/// - clé étrangère `ON DELETE CASCADE` : supprimer une playlist supprime ses
///   entrées — aucune orpheline possible ;
/// - index **unique** `(playlist_id, song_id)` : un morceau ne figure qu'une
///   fois par playlist, et son préfixe gauche sert la lecture scopée.
library;

import 'package:drift/drift.dart';

/// Playlist locale : nom choisi par l'utilisateur, pochette éventuelle.
@DataClassName('PlaylistRow')
class Playlists extends Table {
  /// Identifiant auto-incrémenté : ordre de création stable, sans horloge.
  IntColumn get id => integer().autoIncrement()();

  /// Nom affiché ; borné par le `CHECK` ci-dessous.
  TextColumn get name => text()();

  /// URL d'une éventuelle pochette, jamais fabriquée.
  TextColumn get coverUrl => text().nullable()();

  /// Indique si c'est la playlist spéciale "Liked Songs" (une seule par utilisateur,
  /// non supprimable, non renommable). Gérée par l'application, pas par l'utilisateur.
  BoolColumn get isLikedSongs => boolean().withDefault(const Constant(false))();

  @override
  bool get isStrict => true;

  @override
  List<String> get customConstraints => const [
    'CHECK (length(trim(name)) > 0 AND length(name) <= 100)',
  ];
}

/// Entrée d'une playlist : le morceau **dénormalisé** (jamais de jointure
/// vers un catalogue distant qui peut disparaître) et sa position.
///
/// Un seul morceau par playlist — c'est l'index unique ci-dessous (et pas un
/// contrôle d'appelant) qui rend l'ajout idempotent au stockage. Son préfixe
/// gauche `playlist_id` sert aussi la lecture scopée : vérifié par
/// `EXPLAIN QUERY PLAN` dans les tests.
@DataClassName('PlaylistEntryRow')
@TableIndex(
  name: 'playlist_entries_playlist_song',
  columns: {#playlistId, #songId},
  unique: true,
)
class PlaylistEntries extends Table {
  /// Identifiant auto-incrémenté de l'entrée (stable sous réordonnancement).
  IntColumn get id => integer().autoIncrement()();

  /// Playlist propriétaire ; suppression de la playlist → suppression ici.
  IntColumn get playlistId =>
      integer().references(Playlists, #id, onDelete: KeyAction.cascade)();

  /// Position de lecture, dense (`0..n-1`) — jamais négative (`CHECK`).
  IntColumn get position => integer()();

  /// Identifiant du morceau côté source (le même que `Song.id`).
  TextColumn get songId => text()();

  /// Titre du morceau au moment de l'ajout.
  TextColumn get title => text()();

  /// Artistes encodés en tableau JSON (`["Adele","…"]`) — valeur canonique,
  /// jamais une chaîne d'affichage composée.
  TextColumn get artists => text()();

  /// Album d'appartenance si connu.
  TextColumn get albumName => text().nullable()();

  /// Durée en secondes si connue (durée de catalogue, jamais fabriquée).
  IntColumn get durationSeconds => integer().nullable()();

  /// URL de la pochette si connue.
  TextColumn get coverUrl => text().nullable()();

  /// Année de sortie du morceau au moment de l'ajout (métadonnée **réelle**
  /// portée du catalogue / de l'index téléchargements, jamais dérivée).
  /// `null` pour les entrées prépersistées au schéma v2 — repli propre,
  /// jamais de valeur inventée. Ajoutée par la migration v2 → v3 (transfert
  /// T3 de la refonte 2026-10-20 : équité métadonnées entre sessions).
  TextColumn get year => text().nullable()();

  /// Identifiants source des artistes (`["a1","a2"]`), **alignés par index**
  /// sur `artists`, encodés en tableau JSON comme les noms. Liste vide quand
  /// la source ne les fournit pas (entrées v2 migrées incluses) — conforme à
  /// la règle des données **réelles** : un nom sans identifiant n'est pas
  /// cliquable, jamais un id inventé.
  TextColumn get artistIds => text().withDefault(const Constant('[]'))();

  @override
  bool get isStrict => true;

  @override
  List<String> get customConstraints => const ['CHECK (position >= 0)'];
}
