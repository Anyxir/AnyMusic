/// Dépôt de playlists SQLite (Phase D, tâche 5) : implémentation Drift du
/// contrat [PlaylistRepository].
///
/// Toute la donnée Drift reste dans `lib/data/local/` : au-delà de cette
/// frontière, le dépôt ne renvoie que des valeurs du domaine ([Playlist],
/// [Song]) et des [Result] typés — jamais d'exception, jamais de symbole de
/// persistence.
///
/// Invariants portés ici (et non par l'appelant) :
/// - positions **denses** `0..n-1` : chaque mutation re-numérote ;
/// - une **seule** transaction par mutation (cycle 4) : un échec au milieu
///   ne laisse aucun état partiel ;
/// - `addSong` idempotent (l'index unique `(playlist_id, song_id)` est le
///   filet de sécurité, le contrôle d'existence est le chemin normal) ;
/// - les flux sont **scopés** et dédoublonnés : une re-exécution qui renvoie
///   le même contenu ne rebâtit pas l'interface (cycle 3).
library;

import 'dart:async';
import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/playlist_repository.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart' show SqliteException;

/// Contrôle de flux : playlist introuvable (jamais une exception publique).
class _NotFound implements Exception {
  const _NotFound(this.id);

  /// Identifiant (texte du domaine) cherché.
  final String id;
}

/// Contrôle de flux : index de réordonnancement hors des bornes.
class _InvalidIndex implements Exception {
  const _InvalidIndex();
}

/// Dépôt playlists adossé à [AppDatabase].
class DriftPlaylistRepository implements PlaylistRepository {
  /// Dépôt opérant sur la base [database].
  ///
  /// [clock] : horloge injectable (tests déterministes). Elle ne sert qu'aux
  /// bumps de **contenu** (`updatedAt`) — les mutations « forme »
  /// (renommage, réordonnancement) ne l'appellent jamais (spec §2).
  DriftPlaylistRepository(this._database, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Base sous-jacente (jamais exposée au-delà de `lib/data/local/`).
  final AppDatabase _database;

  /// Horloge des bumps de contenu (défaut : temps réel).
  final DateTime Function() _clock;

  /// Longueur maximale d'un nom, bornée aussi par le `CHECK` du schéma.
  static const int _maxNameLength = 100;

  /// Horodatage Unix ms courant (bump de contenu).
  int _nowMs() => _clock().millisecondsSinceEpoch;

  /// Colonne d'horodatage de contenu à écrire pour un bump local :
  /// `updated_at` = maintenant, `updated_by` = '' (≡ appareil local, le
  /// dépôt ignore le réseau — la substitution du deviceId réel se fait aux
  /// frontières de synchro, spec §3.1).
  static PlaylistsCompanion _contentBump(int nowMs) => PlaylistsCompanion(
    updatedAt: Value(nowMs),
    updatedBy: const Value(''),
  );

  // -------------------------------------------------------------------------
  // Contrat — écritures
  // -------------------------------------------------------------------------

  @override
  Future<Result<Playlist, Failure>> create(String name) async {
    final normalized = _normalizeName(name);
    if (normalized == null) {
      return const Err(PlaylistFailure(PlaylistFailureReason.invalidName));
    }
    return _guard(() async {
      final id = await _database
          .into(_database.playlists)
          .insert(
            PlaylistsCompanion.insert(
              name: normalized,
              updatedAt: Value(_nowMs()),
            ),
          );
      return _loadPlaylistRow(id);
    });
  }

  @override
  Future<Result<Playlist, Failure>> rename(String id, String name) async {
    final normalized = _normalizeName(name);
    if (normalized == null) {
      return const Err(PlaylistFailure(PlaylistFailureReason.invalidName));
    }
    return _guard(() async {
      final row = await _requirePlaylist(id);
      await (_database.update(_database.playlists)
            ..where((t) => t.id.equals(row.id)))
          .write(PlaylistsCompanion(name: Value(normalized)));
      return _loadPlaylistRow(row.id);
    });
  }

  @override
  Future<Result<bool, Failure>> remove(String id) => _guard(() async {
    final numeric = int.tryParse(id);
    if (numeric == null) return false;
    // Nom lu **avant** suppression (même transaction) : c'est lui qui porte
    // l'identité de la tombstone (les ids locaux ne voyagent pas, spec §6).
    final row = await (_database.select(
      _database.playlists,
    )..where((t) => t.id.equals(numeric))).getSingleOrNull();
    if (row == null) return false;
    final deleted = await (_database.delete(
      _database.playlists,
    )..where((t) => t.id.equals(numeric))).go();
    if (deleted > 0) {
      await _writeTombstone(row.name, _nowMs(), '');
    }
    return deleted > 0;
  });

  @override
  Future<Result<Playlist, Failure>> addSong(String playlistId, Song song) =>
      _guard(() async {
        final playlist = await _requirePlaylist(playlistId);
        final existing =
            await (_database.select(_database.playlistEntries)..where(
                  (t) =>
                      t.playlistId.equals(playlist.id) &
                      t.songId.equals(song.id),
                ))
                .getSingleOrNull();
        if (existing == null) {
          final next = await _entryCount(playlist.id);
          await _database
              .into(_database.playlistEntries)
              .insert(
                PlaylistEntriesCompanion.insert(
                  playlistId: playlist.id,
                  position: next,
                  songId: song.id,
                  title: song.title,
                  artists: jsonEncode(song.artists),
                  albumName: Value(song.albumName),
                  durationSeconds: Value(song.durationSeconds),
                  coverUrl: Value(song.coverUrl),
                  // Métadonnées réelles (transfert T3) : persistées avec
                  // l'entrée, jamais dérivées à la relecture.
                  year: Value(song.year),
                  artistIds: Value(jsonEncode(song.artistIds)),
                ),
              );
          // Bump de contenu : une ligne **insérée**. Un ajout idempotent
          // (déjà présent) ne change pas le contenu → pas de bump, sinon un
          // simple re-ajout volerait la priorité LWW à l'autre appareil.
          await _bumpContent(playlist.id);
        }
        return _loadPlaylistRow(playlist.id);
      });

  @override
  Future<Result<Playlist, Failure>> removeSong(
    String playlistId,
    String songId,
  ) => _guard(() async {
    final playlist = await _requirePlaylist(playlistId);
    final entry =
        await (_database.select(_database.playlistEntries)..where(
              (t) => t.playlistId.equals(playlist.id) & t.songId.equals(songId),
            ))
            .getSingleOrNull();
    if (entry == null) throw _NotFound(songId);

    await (_database.delete(
      _database.playlistEntries,
    )..where((t) => t.id.equals(entry.id))).go();
    await _renumber(playlist.id);
    await _bumpContent(playlist.id); // retrait de contenu → bump
    return _loadPlaylistRow(playlist.id);
  });

  @override
  Future<Result<Playlist, Failure>> reorder(
    String playlistId,
    int from,
    int to,
  ) => _guard(() async {
    final playlist = await _requirePlaylist(playlistId);
    final entries = await _entriesOf(playlist.id);

    if (from < 0 || to < 0 || from >= entries.length || to >= entries.length) {
      throw const _InvalidIndex();
    }
    if (from == to) return _loadPlaylist(playlist, entries);

    final moved = entries.removeAt(from);
    entries.insert(to, moved);
    for (var position = 0; position < entries.length; position++) {
      final entry = entries[position];
      if (entry.position != position) {
        await (_database.update(_database.playlistEntries)
              ..where((t) => t.id.equals(entry.id)))
            .write(PlaylistEntriesCompanion(position: Value(position)));
      }
    }
    return _loadPlaylist(playlist, entries);
  });

  @override
  Future<Result<Playlist, Failure>> getOrCreateLikedSongs() => _guard(() async {
    // Cherche la playlist existante marquée is_liked_songs = true
    final existing = await (_database.select(
      _database.playlists,
    )..where((t) => t.isLikedSongs.equals(true))).getSingleOrNull();
    if (existing != null) {
      final entries = await _entriesOf(existing.id);
      return _loadPlaylist(existing, entries);
    }

    // Crée la playlist "Liked Songs" atomiquement dans une transaction
    final id = await _database
        .into(_database.playlists)
        .insert(
          PlaylistsCompanion.insert(
            name: 'Liked Songs',
            isLikedSongs: const Value(true),
            updatedAt: Value(_nowMs()),
          ),
        );
    return _loadPlaylistRow(id);
  });

  // -------------------------------------------------------------------------
  // Contrat — tombstones (synchro v2) : stockage et purge ; l'arbitrage est
  // porté par le moteur (spec §6-§7), pas ici.
  // -------------------------------------------------------------------------

  @override
  Future<Result<List<PlaylistTombstone>, Failure>> listTombstones() =>
      _guard(() async {
        final rows = await _database
            .select(_database.playlistTombstones)
            .get();
        return [
          for (final row in rows)
            PlaylistTombstone(
              name: row.name,
              deletedAt: row.deletedAt,
              deletedBy: row.deletedBy,
            ),
        ];
      });

  @override
  Future<Result<int, Failure>> putTombstone(
    String name,
    int deletedAt,
    String deletedBy,
  ) => _guard(() async {
    final written = await _writeTombstone(name, deletedAt, deletedBy);
    return written == null ? 0 : 1;
  });

  @override
  Future<Result<int, Failure>> purgeTombstonesBefore(int cutoffMs) => _guard(
    () => (_database.delete(
      _database.playlistTombstones,
    )..where((t) => t.deletedAt.isSmallerThanValue(cutoffMs))).go(),
  );

  @override
  Future<Result<Playlist?, Failure>> applyRemoteState(
    RemoteStatePlanner planner,
  ) => _guard(() async {
    // 1) Lecture de l'état local complet, DANS la transaction (jamais via le
    //    flux dédoublonné : ici on veut l'état durable brut).
    final local = await _readAllPlaylists();

    // 2) Décision pure (aucun effet de bord) sur cet état.
    final plan = planner(local);

    // 3) Exécution du plan.
    return switch (plan) {
      SkipRemoteState() => null,
      WriteRemoteState(:final existingId) => existingId == null
          ? _createFromPlan(plan)
          : _updateFromPlan(existingId, plan),
    };
  });

  /// État local complet (valeurs domaine) lu hors flux, dans la transaction.
  Future<List<Playlist>> _readAllPlaylists() async => _rowsToPlaylists(
    await _database.customSelect(_watchAllSql).get(),
  );

  /// Crée la playlist décrite par [plan] (stamps écrits tels quels) et ses
  /// entrées denses. Retourne la playlist créée.
  Future<Playlist> _createFromPlan(WriteRemoteState plan) async {
    final id = await _database
        .into(_database.playlists)
        .insert(
          PlaylistsCompanion.insert(
            name: _normalizeName(plan.name) ?? plan.name,
            updatedAt: Value(plan.updatedAt),
            updatedBy: Value(plan.updatedBy),
          ),
        );
    await _writeEntries(id, plan.songs);
    return _loadPlaylistRow(id);
  }

  /// Met à jour la playlist [playlistId] selon [plan] : nom et stamps
  /// toujours ; entrées **seulement si l'ordre des ids diffère** (contenu
  /// identique → pas de réécriture, donc pas de boucle de sync). Retourne la
  /// playlist rechargée.
  Future<Playlist> _updateFromPlan(
    String playlistId,
    WriteRemoteState plan,
  ) async {
    final row = await _requirePlaylist(playlistId);
    await (_database.update(_database.playlists)
          ..where((t) => t.id.equals(row.id)))
        .write(
      PlaylistsCompanion(
        name: Value(_normalizeName(plan.name) ?? plan.name),
        updatedAt: Value(plan.updatedAt),
        updatedBy: Value(plan.updatedBy),
      ),
    );

    final current = await _entriesOf(row.id);
    final currentIds = [for (final e in current) e.songId];
    final nextIds = [for (final s in plan.songs) s.id];
    if (!_sameIds(currentIds, nextIds)) {
      // Contenu différent → remplacement complet (suppression + réinsertion
      // denses) dans la même transaction.
      await (_database.delete(
        _database.playlistEntries,
      )..where((t) => t.playlistId.equals(row.id))).go();
      await _writeEntries(row.id, plan.songs);
    }
    return _loadPlaylistRow(row.id);
  }

  /// Écrit les entrées de [songs] en positions denses `0..n-1`.
  Future<void> _writeEntries(int playlistId, List<Song> songs) async {
    for (var position = 0; position < songs.length; position++) {
      final song = songs[position];
      await _database
          .into(_database.playlistEntries)
          .insert(
            PlaylistEntriesCompanion.insert(
              playlistId: playlistId,
              position: position,
              songId: song.id,
              title: song.title,
              artists: jsonEncode(song.artists),
              albumName: Value(song.albumName),
              durationSeconds: Value(song.durationSeconds),
              coverUrl: Value(song.coverUrl),
              year: Value(song.year),
              artistIds: Value(jsonEncode(song.artistIds)),
            ),
          );
    }
  }

  /// Égalité d'ordre des identifiants de morceaux.
  static bool _sameIds(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Écrit la tombstone si (et seulement si) son `deletedAt` est
  /// **strictement** supérieur à celui déjà stocké pour ce nom (remplacement
  /// conditionnel, spec §6). Retourne la ligne écrite, ou `null` si écartée.
  ///
  /// À appeler **dans** la transaction du mutateur (jamais seule).
  Future<PlaylistTombstoneRow?> _writeTombstone(
    String name,
    int deletedAt,
    String deletedBy,
  ) async {
    final existing = await (_database.select(
      _database.playlistTombstones,
    )..where((t) => t.name.equals(name))).getSingleOrNull();
    // Égalité stricte : une tombe au même instant n'écrase pas (la locale
    // survit au départage, spec §2).
    if (existing != null && existing.deletedAt >= deletedAt) return null;
    await (_database.delete(
      _database.playlistTombstones,
    )..where((t) => t.name.equals(name))).go();
    await _database
        .into(_database.playlistTombstones)
        .insert(
          PlaylistTombstonesCompanion.insert(
            name: name,
            deletedAt: deletedAt,
            deletedBy: deletedBy,
          ),
        );
    return PlaylistTombstoneRow(
      name: name,
      deletedAt: deletedAt,
      deletedBy: deletedBy,
    );
  }

  // -------------------------------------------------------------------------
  // Contrat — lectures (flux)
  //
  // Une **requête** (et pas deux à recoller) pour `watchAll` : drift
  // invalide le flux sur `readsFrom`, donc `playlists` **et**
  // `playlist_entries` font émettre le même flux — aucune diffusion ne peut
  // être oubliée. Chaque flux est ensuite dédoublonné : drift re-exécute la
  // requête à chaque changement de table, et une re-exécution qui renvoie le
  // même contenu ne doit pas rebâtit l'interface.
  // -------------------------------------------------------------------------

  /// Jointure playlists ⇄ entrées, les plus récentes en premier (`id DESC`),
  /// les morceaux dans leur ordre (`position ASC`).
  static const String _watchAllSql = '''
SELECT p.id AS p_id, p.name AS p_name, p.cover_url AS p_cover_url,
       p.is_liked_songs AS p_is_liked_songs,
       p.updated_at AS p_updated_at, p.updated_by AS p_updated_by,
       e.id AS e_id, e.song_id AS e_song_id, e.title AS e_title,
       e.artists AS e_artists, e.album_name AS e_album_name,
       e.duration_seconds AS e_duration_seconds, e.cover_url AS e_cover_url,
       e.year AS e_year, e.artist_ids AS e_artist_ids
FROM playlists AS p
LEFT JOIN playlist_entries AS e ON e.playlist_id = p.id
ORDER BY p.id DESC, e.position ASC, e.id ASC
''';

  @override
  Stream<List<Playlist>> watchAll() => _distinct(
    _database
        .customSelect(
          _watchAllSql,
          readsFrom: {_database.playlists, _database.playlistEntries},
        )
        .watch()
        .map(_rowsToPlaylists),
  );

  @override
  Stream<List<Song>> songs(String playlistId) {
    final numeric = int.tryParse(playlistId);
    if (numeric == null) {
      // Identifiant illisible : playlist inexistante → liste vide publiée.
      return Stream<List<Song>>.value(const []);
    }
    final rows =
        (_database.select(_database.playlistEntries)
              ..where((t) => t.playlistId.equals(numeric))
              ..orderBy([
                (t) => OrderingTerm.asc(t.position),
                (t) => OrderingTerm.asc(t.id),
              ]))
            .watch();
    return _distinct(
      rows.map((entries) => [for (final e in entries) _toSong(e)]),
    );
  }

  // -------------------------------------------------------------------------
  // Interne
  // -------------------------------------------------------------------------

  /// Normalise un nom : espaces de bord retirés, jamais vide, jamais
  /// démesuré. `null` = nom refusé (le dépôt n'écrit rien dans ce cas).
  static String? _normalizeName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > _maxNameLength) return null;
    return trimmed;
  }

  /// Frontière de traduction : une exception de contrôle ou une erreur
  /// SQLite **ne traverse pas** le dépôt — elle devient un [Failure] typé.
  ///
  /// Le corps s'exécute dans **une transaction par mutation** : les étapes
  /// d'une mutation (suppression + re-numérotation, déplacement + re-dense)
  /// forment un tout indivisible — un échec au milieu annule tout, sans état
  /// partiel observable.
  Future<Result<T, Failure>> _guard<T>(Future<T> Function() body) async {
    try {
      return Ok(await _database.transaction(body));
    } on _NotFound catch (error) {
      return Err(NotFoundFailure(error.id));
    } on _InvalidIndex {
      return const Err(PlaylistFailure(PlaylistFailureReason.invalidIndex));
    } on SqliteException {
      return const Err(PlaylistFailure(PlaylistFailureReason.storage));
    } on Exception {
      // Défense en profondeur à la frontière : aucune exception publique.
      return const Err(PlaylistFailure(PlaylistFailureReason.unknown));
    }
  }

  /// Charge la ligne de playlist [id] ou échoue en `not_found`.
  Future<PlaylistRow> _requirePlaylist(String id) async {
    final numeric = int.tryParse(id);
    if (numeric != null) {
      final row = await (_database.select(
        _database.playlists,
      )..where((t) => t.id.equals(numeric))).getSingleOrNull();
      if (row != null) return row;
    }
    throw _NotFound(id);
  }

  /// Nombre d'entrées de la playlist [playlistId] (prochaine position).
  Future<int> _entryCount(int playlistId) async {
    final count = _database.playlistEntries.id.count();
    final query = _database.selectOnly(_database.playlistEntries)
      ..addColumns([count])
      ..where(_database.playlistEntries.playlistId.equals(playlistId));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// Bump de **contenu** : écrit `updated_at` = maintenant et `updated_by`
  /// = '' (local). Appelé seulement par les mutations de contenu (spec §2).
  Future<void> _bumpContent(int playlistId) =>
      (_database.update(_database.playlists)
            ..where((t) => t.id.equals(playlistId)))
          .write(_contentBump(_nowMs()));

  /// Entrées de [playlistId] dans l'ordre de lecture (position, puis
  /// identifiant pour une stabilité totale).
  Future<List<PlaylistEntryRow>> _entriesOf(int playlistId) =>
      (_database.select(_database.playlistEntries)
            ..where((t) => t.playlistId.equals(playlistId))
            ..orderBy([
              (t) => OrderingTerm.asc(t.position),
              (t) => OrderingTerm.asc(t.id),
            ]))
          .get();

  /// Re-dense `0..n-1` les positions de la playlist [playlistId] : la
  /// suppression d'une entrée laisse un trou, les suivantes doivent avancer.
  Future<void> _renumber(int playlistId) async {
    final entries = await _entriesOf(playlistId);
    for (var position = 0; position < entries.length; position++) {
      final entry = entries[position];
      if (entry.position != position) {
        await (_database.update(_database.playlistEntries)
              ..where((t) => t.id.equals(entry.id)))
            .write(PlaylistEntriesCompanion(position: Value(position)));
      }
    }
  }

  /// Playlist complète (ligne + morceaux) par identifiant numérique.
  Future<Playlist> _loadPlaylistRow(int id) async {
    final row = await (_database.select(
      _database.playlists,
    )..where((t) => t.id.equals(id))).getSingle();
    final entries = await _entriesOf(id);
    return _loadPlaylist(row, entries);
  }

  /// Assemble la valeur de domaine à partir de la ligne et de ses entrées
  /// déjà chargées (aucune requête supplémentaire).
  Playlist _loadPlaylist(PlaylistRow row, List<PlaylistEntryRow> entries) =>
      Playlist(
        id: row.id.toString(),
        name: row.name,
        coverUrl: row.coverUrl,
        songs: [for (final entry in entries) _toSong(entry)],
        isLikedSongs: row.isLikedSongs,
        updatedAt: row.updatedAt,
        updatedBy: row.updatedBy,
      );

  /// Morceau dénormalisé stocké dans une entrée.
  Song _toSong(PlaylistEntryRow entry) => Song(
    id: entry.songId,
    title: entry.title,
    artists: (jsonDecode(entry.artists) as List<Object?>).cast<String>(),
    albumName: entry.albumName,
    durationSeconds: entry.durationSeconds,
    coverUrl: entry.coverUrl,
    year: entry.year,
    artistIds: (jsonDecode(entry.artistIds) as List<Object?>).cast<String>(),
  );

  /// Regroupe les lignes de la jointure [_watchAllSql] en playlists : une
  /// ligne par morceau, une ligne (sans entrée) pour une playlist vide.
  List<Playlist> _rowsToPlaylists(List<QueryRow> rows) {
    final order = <int>[];
    final names = <int, String>{};
    final covers = <int, String?>{};
    final likedFlags = <int, bool>{};
    final stamps = <int, (int, String)>{};
    final songs = <int, List<Song>>{};

    for (final row in rows) {
      final id = row.read<int>('p_id');
      if (!names.containsKey(id)) {
        order.add(id);
        names[id] = row.read<String>('p_name');
        covers[id] = row.readNullable<String>('p_cover_url');
        likedFlags[id] = row.read<bool>('p_is_liked_songs');
        stamps[id] = (
          row.read<int>('p_updated_at'),
          row.read<String>('p_updated_by'),
        );
        songs[id] = <Song>[];
      }
      if (row.readNullable<int>('e_id') == null) continue; // playlist vide
      songs[id]!.add(
        Song(
          id: row.read<String>('e_song_id'),
          title: row.read<String>('e_title'),
          artists: (jsonDecode(row.read<String>('e_artists')) as List<Object?>)
              .cast<String>(),
          albumName: row.readNullable<String>('e_album_name'),
          durationSeconds: row.readNullable<int>('e_duration_seconds'),
          coverUrl: row.readNullable<String>('e_cover_url'),
          year: row.readNullable<String>('e_year'),
          artistIds: (jsonDecode(
            row.read<String>('e_artist_ids'),
          ) as List<Object?>).cast<String>(),
        ),
      );
    }

    return [
      for (final id in order)
        Playlist(
          id: id.toString(),
          name: names[id]!,
          coverUrl: covers[id],
          songs: songs[id]!,
          isLikedSongs: likedFlags[id] ?? false,
          updatedAt: stamps[id]!.$1,
          updatedBy: stamps[id]!.$2,
        ),
    ];
  }

  /// Supprime les émissions **identiques** : une re-exécution de requête qui
  /// renvoie le même contenu n'est pas un changement d'état.
  ///
  /// Implémenté avec un contrôleur **et pas** un `await for` : un flux
  /// `async*` suspendu dans son `await for` ne termine l'annulation qu'à la
  /// prochaine émission — `subscription.cancel()` resterait donc bloqué (et
  /// l'emporterait sur la fermeture de la base en `addTearDown`). Ici
  /// l'annulation est déléguée au flux source, qui la termine immédiatement.
  Stream<List<T>> _distinct<T>(Stream<List<T>> source) {
    late final StreamController<List<T>> controller;
    StreamSubscription<List<T>>? inner;
    List<T>? previous;

    controller = StreamController<List<T>>(
      onListen: () {
        inner = source.listen(
          (event) {
            final last = previous;
            if (last != null && _sameContent(last, event)) return;
            previous = event;
            controller.add(event);
          },
          onError: controller.addError,
          onDone: controller.close,
        );
      },
      onPause: () => inner?.pause(),
      onResume: () => inner?.resume(),
      onCancel: () => inner?.cancel(),
    );
    return controller.stream;
  }

  /// Égalité de contenu (élément par élément) — les valeurs du domaine ont
  /// toutes une égalité de valeur.
  static bool _sameContent<T>(List<T> previous, List<T> next) {
    if (identical(previous, next)) return true;
    if (previous.length != next.length) return false;
    for (var i = 0; i < previous.length; i++) {
      if (previous[i] != next[i]) return false;
    }
    return true;
  }
}
