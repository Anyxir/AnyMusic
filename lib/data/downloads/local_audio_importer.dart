/// Musiques de l'appareil ajoutées à AnyMusic (Android et Windows).
///
/// Le sélecteur du système rend les fichiers choisis, déjà copiés dans le
/// cache de l'app avec leurs métadonnées (`AudioImport.kt`) ; sous Windows
/// (`audio_import.cpp`), la copie est faite ici. Ils sont ensuite
/// rangés avec les téléchargements : lecture hors ligne, pochette et
/// suppression suivent le même chemin. L'original n'est jamais modifié.
library;

import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/data/downloads/local_file_sync.dart' show sha1OfFile;
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Import des musiques de l'appareil ; null hors Android et Windows.
final localAudioImporterProvider = Provider<LocalAudioImporter?>((ref) => null);

class LocalAudioImporter {
  LocalAudioImporter(
    this._downloads,
    this._covers, {
    Future<List<Object?>?> Function()? pick,
  }) : _pick = pick ?? (Platform.isWindows ? _pickOnPc : _pickOnPhone);

  final LocalDownloadRepository _downloads;
  final OfflineCovers _covers;
  final Future<List<Object?>?> Function() _pick;

  static Future<List<Object?>?> _pickOnPhone() =>
      const MethodChannel('anymusic/android')
          .invokeListMethod<Object?>('pickAudio');

  /// Les originaux sont copiés : le rangement déplace le fichier reçu.
  static Future<List<Object?>?> _pickOnPc() async {
    final files = await const MethodChannel('anymusic/window')
        .invokeListMethod<Object?>('pickAudio');
    if (files == null) return null;
    final directory = Directory(
      '${Directory.systemTemp.path}${Platform.pathSeparator}anymusic-import',
    );
    if (directory.existsSync()) await directory.delete(recursive: true);
    await directory.create();
    final copies = <Object?>[];
    for (final (index, file) in files.indexed) {
      final tags = file! as Map<Object?, Object?>;
      final path = tags['path'];
      try {
        if (path is! String) throw const FileSystemException('sans chemin');
        final copy = await File(path).copy(
          '${directory.path}${Platform.pathSeparator}$index',
        );
        copies.add({
          ...tags,
          'path': copy.path,
          'hash': await sha1OfFile(copy.path),
        });
      } on FileSystemException {
        copies.add(const <Object?, Object?>{});
      }
    }
    return copies;
  }

  /// Ouvre le sélecteur et range les fichiers choisis. Null : l'utilisateur
  /// n'a rien choisi.
  Future<({List<Song> songs, int failed})?> pick() async {
    final List<Object?>? files;
    try {
      files = await _pick();
    } on PlatformException {
      return (songs: const <Song>[], failed: 1);
    }
    if (files == null) return null;
    final songs = <Song>[];
    for (final file in files) {
      final song = await _import(file! as Map<Object?, Object?>);
      if (song != null) songs.add(song);
    }
    return (songs: songs, failed: files.length - songs.length);
  }

  Future<Song?> _import(Map<Object?, Object?> file) async {
    final path = file['path'], hash = file['hash'];
    if (path is! String || hash is! String) return null;
    String? text(String key) {
      final value = (file[key] as String?)?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    final name = text('name')?.replaceFirst(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '');
    final artist = text('artist');
    final cover = file['cover'] as Uint8List?;
    final duration = file['durationMs'] as int?;
    final bitrate = file['bitrate'] as int?;
    final song = Song(
      // Par contenu : rajouter le même fichier ne crée pas de doublon.
      id: 'local_$hash',
      title: text('title') ?? name ?? 'Titre inconnu',
      artists: [?artist],
      albumName: text('album'),
      durationSeconds: duration == null ? null : (duration / 1000).round(),
      coverUrl: cover == null ? null : await _covers.put(cover),
      year: RegExp(r'\d{4}').firstMatch(text('year') ?? '')?.group(0),
    );
    final stored = await _downloads.importFile(
      File(path),
      song,
      bitrateKbps: bitrate == null ? null : (bitrate / 1000).round(),
    );
    return stored is Ok<DownloadedTrack, Failure> ? song : null;
  }
}
