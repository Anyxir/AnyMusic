/// Support des tests de synchronisation LAN : faux dépôt de téléchargements,
/// fabriques de morceaux/playlists.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/sync/engine/sync_engine.dart';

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
