/// Support des tests de synchronisation LAN : faux dépôt de téléchargements,
/// fabriques de morceaux/playlists et d'états distants (protocole v2).
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/engine/sync_engine.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

Song song(String id) => Song(
  id: id,
  title: 'Titre $id',
  artists: const ['Artiste'],
  albumName: 'Album',
  durationSeconds: 180,
  coverUrl: 'https://example.test/$id.jpg',
);

Playlist playlist(String name, List<Song> songs, {String id = 'p-local'}) =>
    Playlist(id: id, name: name, songs: songs);

/// État de playlist sur le fil (protocole v2), fabriqué à partir d'identifiants.
///
/// [updatedAt]/[updatedBy] portent les stamps de contenu qui arbitrent la
/// fusion LWW (spec §2) ; par défaut « immémorial écrit par le pair ».
SyncPlaylistState remoteState(
  String name,
  List<String> songIds, {
  int updatedAt = 0,
  String updatedBy = 'remote',
  String? coverUrl,
}) => SyncPlaylistState(
  name: name,
  coverUrl: coverUrl,
  songs: [for (final id in songIds) song(id)],
  updatedAt: updatedAt,
  updatedBy: updatedBy,
);

/// Instantané d'état distant (pull) : la forme complète, tombstones compris.
SyncStateSnapshot remoteSnapshot(
  List<SyncPlaylistState> states, {
  List<SyncTombstone> tombstones = const [],
  String deviceId = 'remote',
}) => SyncStateSnapshot(
  protocolVersion: kSyncProtocolVersion,
  deviceId: deviceId,
  generatedAt: 1,
  states: states,
  tombstones: tombstones,
);

/// Message d'état distant (push) : même contenu qu'un instantané, route
/// `full-sync`.
SyncStateMessage remoteMessage(
  List<SyncPlaylistState> states, {
  List<SyncTombstone> tombstones = const [],
  String deviceId = 'remote',
}) => SyncStateMessage(
  protocolVersion: kSyncProtocolVersion,
  deviceId: deviceId,
  timestamp: 1,
  states: states,
  tombstones: tombstones,
);

/// Dépôt de téléchargements en mémoire : `list`/`remove` suffisent au moteur
/// de synchronisation (les fichiers réels sont couverts par les tests des
/// téléchargements).
class FakeDownloadRepository implements DownloadRepository {
  FakeDownloadRepository([Iterable<String> ids = const []]) : _ids = {...ids};

  final Set<String> _ids;

  /// Appels à [remove], dans l'ordre — permet de prouver la propagation.
  final List<String> removed = [];

  @override
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  }) async {
    _ids.add(song.id);
    return Ok(_track(song.id));
  }

  @override
  Future<Result<List<DownloadedTrack>, Failure>> list() async =>
      Ok([for (final id in _ids) _track(id)]);

  @override
  Future<Result<DownloadedTrack?, Failure>> find(String id) async =>
      Ok(_ids.contains(id) ? _track(id) : null);

  @override
  Future<Result<bool, Failure>> remove(String id) async {
    removed.add(id);
    return Ok(_ids.remove(id));
  }

  @override
  Future<Result<int, Failure>> bytesUsed() async => Ok(_ids.length * 1024);

  static DownloadedTrack _track(String id) => DownloadedTrack(
    id: id,
    title: 'Titre $id',
    artists: const ['Artiste'],
    localPath: '/tmp/$id.mp4',
    qualityLabel: '320kbps',
    bytes: 1024,
  );
}

/// Un « appareil » de test : base Drift mémoire + dépôt de téléchargements en
/// mémoire + moteur de synchronisation.
class DeviceHarness {
  DeviceHarness._({
    required this.database,
    required this.playlists,
    required this.downloads,
    required this.engine,
  });

  static DeviceHarness create([Iterable<String> downloadIds = const []]) {
    final database = AppDatabase(memoryConnection());
    final playlists = DriftPlaylistRepository(database);
    final downloads = FakeDownloadRepository(downloadIds);
    return DeviceHarness._(
      database: database,
      playlists: playlists,
      downloads: downloads,
      engine: SyncEngine(playlistRepo: playlists, downloadRepo: downloads),
    );
  }

  final AppDatabase database;
  final DriftPlaylistRepository playlists;
  final FakeDownloadRepository downloads;
  final SyncEngine engine;

  /// Ajoute un favori (Liked Songs).
  Future<void> like(Song value) async {
    final liked = await playlists.getOrCreateLikedSongs();
    await playlists.addSong((liked as Ok).value.id, value);
  }

  /// Crée une playlist et y ajoute [songs], dans l'ordre.
  Future<void> addPlaylist(String name, List<Song> songs) async {
    final created = await playlists.create(name);
    final playlist = (created as Ok).value;
    for (final value in songs) {
      await playlists.addSong(playlist.id, value);
    }
  }

  Future<List<String>> likedIds() async {
    final liked = await playlists.getOrCreateLikedSongs();
    return [for (final value in (liked as Ok).value.songs) value.id];
  }

  Future<Map<String, List<String>>> playlistsByName() async {
    final all = await playlists.watchAll().first;
    return {
      for (final playlist in all)
        if (!playlist.isLikedSongs)
          playlist.name: [for (final value in playlist.songs) value.id],
    };
  }

  Future<void> close() => database.close();
}

/// Appareil de test v2 (synchro « le plus récent gagne ») : base Drift mémoire,
/// horloge **pilotable** et moteur v2.
///
/// L'horloge [nowMs] contrôle les bumps de contenu du dépôt : les tests fixent
/// un instant, créent/éditent, puis avancent l'horloge — c'est ce qui rend
/// l'arbitrage LWW déterministe (spec §2). Le dépôt est le vrai moteur Drift
/// (règle projet : jamais un DAO mocké).
class SyncDevice {
  SyncDevice._(
    this.database,
    this.playlists,
    this.engine,
    this.nowMs,
    this.deviceId,
  );

  /// Crée l'appareil, horloge initialisée à [nowMs] (ms Unix).
  ///
  /// [deviceId] : identité de l'appareil, substituée aux stamps `''` aux
  /// frontières de synchro (plan §3.1).
  factory SyncDevice.create({String deviceId = 'dev-a', int nowMs = 1000}) {
    final database = AppDatabase(memoryConnection());
    late final SyncDevice device;
    // Horloge du dépôt : lit l'état piloté du test au moment du bump.
    DateTime clock() => DateTime.fromMillisecondsSinceEpoch(device.nowMs);
    final playlists = DriftPlaylistRepository(database, clock: clock);
    final engine = SyncEngine(
      playlistRepo: playlists,
      downloadRepo: FakeDownloadRepository(),
    );
    device = SyncDevice._(database, playlists, engine, nowMs, deviceId);
    return device;
  }

  final AppDatabase database;
  final DriftPlaylistRepository playlists;
  final SyncEngine engine;

  /// Identité réseau de l'appareil (frontières de synchro).
  final String deviceId;

  /// Instant courant en ms Unix — piloté par le test ([setNow]).
  int nowMs;

  /// Avance l'horloge à [ms] (bumps de contenu suivants).
  void setNow(int ms) => nowMs = ms;

  /// Crée la playlist [name] et y ajoute [songIds], dans l'ordre, à l'instant
  /// courant.
  Future<Playlist> create(
    String name, {
    List<String> songIds = const [],
  }) async {
    final created = await playlists.create(name);
    var playlist = (created as Ok).value;
    for (final id in songIds) {
      final added = await playlists.addSong(playlist.id, song(id));
      playlist = (added as Ok).value;
    }
    return playlist;
  }

  /// Ajoute le morceau [songId] à la playlist [name] (bump de contenu).
  Future<void> addSong(String name, String songId) async {
    final target = await byName(name);
    await playlists.addSong(target!.id, song(songId));
  }

  /// Retire le morceau [songId] de la playlist [name] (bump de contenu).
  Future<void> removeSong(String name, String songId) async {
    final target = await byName(name);
    await playlists.removeSong(target!.id, songId);
  }

  /// Renomme la playlist [name] en [newName] (sans bump : la forme ne bouge
  /// pas le contenu, spec §2).
  Future<void> rename(String name, String newName) async {
    final target = await byName(name);
    await playlists.rename(target!.id, newName);
  }

  /// Playlist portant le nom [name] (Liked Songs comprise), ou `null`.
  Future<Playlist?> byName(String name) async {
    final all = await playlists.watchAll().first;
    for (final playlist in all) {
      if (playlist.name == name) return playlist;
    }
    return null;
  }

  /// Identifiants de la playlist [name] dans l'ordre (vide si absente).
  Future<List<String>> idsOf(String name) async {
    final playlist = await byName(name);
    return [for (final s in playlist?.songs ?? const <Song>[]) s.id];
  }

  /// Tous les noms de playlists (Liked Songs comprise).
  Future<List<String>> names() async {
    final all = await playlists.watchAll().first;
    return [for (final playlist in all) playlist.name];
  }

  /// État exportable de l'appareil (pull) : `stateSnapshot` du moteur.
  Future<SyncStateSnapshot> export() async {
    final result = await engine.stateSnapshot(deviceId: deviceId);
    return (result as Ok<SyncStateSnapshot, Failure>).value;
  }

  /// Applique un état distant (pull) avec une baseline ; échoue le test sur
  /// erreur typée.
  Future<SyncMergeSummary> apply(
    SyncStateSnapshot snapshot, {
    SyncBaseline baseline = const SyncBaseline.empty(),
  }) async {
    final result = await engine.applyState(
      snapshot,
      baseline: baseline,
      myDeviceId: deviceId,
    );
    return switch (result) {
      Ok(value: final summary) => summary,
      Err(failure: final failure) => fail('applyState : ${failure.code}'),
    };
  }

  /// Traite un message d'état reçu (push côté serveur).
  Future<SyncStateResponse> process(
    SyncStateMessage message, {
    SyncBaseline baseline = const SyncBaseline.empty(),
  }) => engine.processState(message, baseline: baseline, myDeviceId: deviceId);

  Future<void> close() => database.close();
}
