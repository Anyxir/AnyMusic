/// Fichiers ajoutés à la main, échangés avec l'appareil associé (Wi-Fi).
///
/// Chaque appareil va chercher chez l'autre les fichiers qu'il n'a pas. Un
/// fichier est reconnu par son contenu (`local_<sha1>`) : la copie reçue est
/// vérifiée avant d'être rangée avec les téléchargements.
///
/// Une suppression reste locale : un fichier déjà passé par cet appareil n'y
/// est pas recopié, et l'autre garde le sien.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

final RegExp _localId = RegExp(r'^local_[0-9a-f]{40}$');

/// SHA-1 du fichier [path], calculé hors du fil de l'interface.
Future<String> sha1OfFile(String path) => Isolate.run(
  () async => '${await sha1.bind(File(path).openRead()).first}',
);

class LocalFileSync {
  LocalFileSync(this._downloads, this._covers, this._prefs);

  static const String _seenKey = 'sync_local_files_seen';

  final LocalDownloadRepository _downloads;
  final OfflineCovers _covers;
  final SharedPreferences _prefs;

  Future<List<Song>>? _running;

  /// Fichiers présents ici ; `null` si la liste est illisible (à ne jamais
  /// confondre avec « aucun »).
  Future<List<DownloadedTrack>?> _tracks() async =>
      switch (await _downloads.list()) {
        Ok(:final value) => [
          for (final track in value)
            if (_localId.hasMatch(track.id)) track,
        ],
        Err() => null,
      };

  /// Liste envoyée à l'autre appareil.
  Future<List<Map<String, Object?>>> describe() async => [
    for (final track in await _tracks() ?? const <DownloadedTrack>[])
      {
        ...songToJson(track.toSong()),
        'year': track.year,
        'bitrateKbps': track.bitrateKbps,
      },
  ];

  /// Fichier [id] présent ici, ou sa pochette. Seuls les fichiers ajoutés à la
  /// main sont servis.
  Future<File?> fileOf(String id, {required bool cover}) async {
    if (!_localId.hasMatch(id)) return null;
    final track = switch (await _downloads.find(id)) {
      Ok(:final value) => value,
      Err() => null,
    };
    if (track == null) return null;
    final path = cover
        ? _covers.pathOf(track.coverUrl ?? '')
        : track.localPath;
    return path == null ? null : File(path);
  }

  /// Va chercher les fichiers qui manquent ici et rend ceux reçus. Ne lève
  /// jamais : ce qui échoue sera redemandé au prochain passage.
  ///
  /// [notify] : l'autre appareil vient ensuite chercher les nôtres. [only] :
  /// ce seul fichier, même s'il avait été supprimé ici.
  Future<List<Song>> pull(
    SyncClient peer, {
    bool notify = false,
    String? only,
  }) {
    if (only != null) return _pull(peer, notify: false, only: only);
    return _running ??= _pull(peer, notify: notify).whenComplete(() {
      _running = null;
    });
  }

  Future<List<Song>> _pull(
    SyncClient peer, {
    required bool notify,
    String? only,
  }) async {
    final mine = await _tracks();
    if (mine == null) return const [];
    final here = {for (final track in mine) track.id};
    final seen = {...?_prefs.getStringList(_seenKey)};
    if (!seen.containsAll(here)) {
      await _prefs.setStringList(_seenKey, [...seen..addAll(here)]);
    }

    final listed = await peer.localFiles(notify: notify);
    if (listed is! Ok<Map<String, Object?>, Failure>) return const [];
    final files = listed.value['files'];
    if (files is! List) return const [];

    final received = <Song>[];
    for (final raw in files) {
      if (raw is! Map) continue;
      final json = raw.cast<String, Object?>();
      final id = json['id'];
      if (id is! String || !_localId.hasMatch(id) || here.contains(id)) {
        continue;
      }
      if (only == null ? seen.contains(id) : id != only) continue;
      final song = await _fetch(peer, id, json);
      if (song != null) received.add(song);
    }
    if (received.isNotEmpty) {
      await _prefs.setStringList(_seenKey, [
        ...{
          ...?_prefs.getStringList(_seenKey),
          for (final song in received) song.id,
        },
      ]);
    }
    return received;
  }

  Future<Song?> _fetch(
    SyncClient peer,
    String id,
    Map<String, Object?> json,
  ) async {
    final Song? described;
    try {
      described = songFromJson(json);
    } on TypeError {
      return null;
    }
    if (described == null) return null;
    Directory? temporary;
    try {
      temporary = await Directory.systemTemp.createTemp('anymusic-wifi');
      final part = File('${temporary.path}${Platform.pathSeparator}part');
      if (!await peer.downloadLocalFile(id, part.path)) return null;
      // Copie coupée ou altérée : le contenu ne donne plus son identifiant.
      if ('local_${await sha1OfFile(part.path)}' != id) return null;
      final cover = described.coverUrl == null
          ? null
          : await peer.localCover(id);
      final year = json['year'], bitrate = json['bitrateKbps'];
      final song = Song(
        id: id,
        title: described.title,
        artists: described.artists,
        albumName: described.albumName,
        durationSeconds: described.durationSeconds,
        coverUrl: cover == null ? null : await _covers.put(cover),
        year: year is String ? year : null,
      );
      final stored = await _downloads.importFile(
        part,
        song,
        bitrateKbps: bitrate is int ? bitrate : null,
      );
      return stored is Ok<DownloadedTrack, Failure> ? song : null;
    } on FileSystemException {
      return null;
    } finally {
      try {
        await temporary?.delete(recursive: true);
      } on FileSystemException {
        // Le système videra son dossier temporaire.
      }
    }
  }
}
