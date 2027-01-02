/// Paroles d'AnyMusic : LRCLIB en ligne, copie locale pour les morceaux
/// téléchargés.
///
/// - Un téléchargement réussi enregistre aussi les paroles du morceau
///   ([LyricsRepository.saveForDownload]) : elles s'affichent hors ligne.
/// - La lecture lit d'abord la copie locale, puis le cache des morceaux déjà
///   écoutés, puis LRCLIB.
/// - Supprimer le téléchargement supprime ses paroles.
///
/// Fichiers : `<dossier téléchargements>/lyrics/<id>.json`
/// (`{"synced": "...", "plain": "..."}`), id assaini comme les fichiers
/// audio (aucune traversée de dossier).
library;

import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/lrclib_client.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Client LRCLIB (surchargé en test).
final lrclibClientProvider = Provider<LrclibClient>((ref) => LrclibClient());

/// Stockage local des paroles ; null = pas de stockage (tests, web).
final offlineLyricsStoreProvider = Provider<OfflineLyricsStore?>((ref) => null);

/// Cache des morceaux non téléchargés ; null = pas de cache (tests, web).
final lyricsCacheProvider = Provider<OfflineLyricsStore?>((ref) => null);

final lyricsRepositoryProvider = Provider<LyricsRepository>(
  (ref) => LyricsRepository(
    ref.watch(lrclibClientProvider),
    ref.watch(offlineLyricsStoreProvider),
    cache: ref.watch(lyricsCacheProvider),
  ),
);

/// Fichiers de paroles à côté des téléchargements.
class OfflineLyricsStore {
  OfflineLyricsStore(
    Directory downloadsDirectory, {
    String folder = 'lyrics',
    this.maxFiles,
  }) : directory = Directory(
         '${downloadsDirectory.path}${Platform.pathSeparator}$folder',
       );

  final Directory directory;

  /// Au-delà, les fichiers les plus anciens sont supprimés ; null = illimité.
  final int? maxFiles;

  File _file(String id) {
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return File('${directory.path}${Platform.pathSeparator}$safe.json');
  }

  Future<LrclibLyrics?> read(String id) async {
    try {
      final file = _file(id);
      if (!await file.exists()) return null;
      final json = jsonDecode(await file.readAsString());
      if (json is! Map) return null;
      return LrclibLyrics(
        syncedLyrics: json['synced'] as String?,
        plainLyrics: json['plain'] as String?,
      );
    } on Object {
      return null;
    }
  }

  Future<void> write(String id, LrclibLyrics lyrics) async {
    try {
      if (!await directory.exists()) await directory.create(recursive: true);
      final file = _file(id);
      final part = File('${file.path}.part');
      await part.writeAsString(
        jsonEncode({
          'synced': lyrics.syncedLyrics,
          'plain': lyrics.plainLyrics,
        }),
        flush: true,
      );
      await part.rename(file.path);
      await _prune();
    } on Object {
      // Paroles facultatives : un échec d'écriture n'affecte pas le morceau.
    }
  }

  Future<void> _prune() async {
    final max = maxFiles;
    if (max == null) return;
    final files = await directory
        .list()
        .where((e) => e is File && e.path.endsWith('.json'))
        .cast<File>()
        .toList();
    if (files.length <= max) return;
    final dated = [for (final f in files) (f, await f.lastModified())]
      ..sort((a, b) => a.$2.compareTo(b.$2));
    for (final (file, _) in dated.take(files.length - max)) {
      await file.delete();
    }
  }

  /// Âge de la copie de [id] ; null si elle n'existe pas.
  Future<Duration?> age(String id) async {
    try {
      return DateTime.now().difference(await _file(id).lastModified());
    } on FileSystemException {
      return null;
    }
  }

  /// Place occupée, en octets.
  Future<int> bytesUsed() async {
    try {
      var total = 0;
      await for (final entry in directory.list()) {
        if (entry is File) total += await entry.length();
      }
      return total;
    } on FileSystemException {
      return 0;
    }
  }

  /// Supprime toutes les copies.
  Future<void> clear() async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      // Dossier absent, ou fichier en cours de lecture : rien à faire.
    }
  }

  Future<bool> exists(String id) => _file(id).exists();

  Future<void> delete(String id) async {
    try {
      final file = _file(id);
      if (await file.exists()) await file.delete();
    } on Object {
      // Rien à faire.
    }
  }
}

/// Délai avant de rechercher mieux que des paroles sans minutage.
const Duration kPlainLyricsRetry = Duration(hours: 6);

class LyricsRepository {
  LyricsRepository(this._client, this._store, {this._cache});

  final LrclibClient _client;
  final OfflineLyricsStore? _store;
  final OfflineLyricsStore? _cache;

  /// Paroles de [song] : copie locale d'abord, puis LRCLIB. [persist] :
  /// enregistre la réponse réseau (morceau téléchargé sans paroles locales).
  Future<LrclibLyrics?> load(Song song, {bool persist = false}) async {
    final local = await _store?.read(song.id);
    if (local != null) return local;
    final remote = await _fetch(song);
    if (remote != null && persist) await _store?.write(song.id, remote);
    return remote;
  }

  /// Met en cache les paroles de [song] avant sa lecture.
  Future<void> preload(Song song) async {
    if (_cache != null) await load(song);
  }

  /// Appelé à la fin d'un téléchargement : enregistre les paroles.
  Future<void> saveForDownload(Song song) async {
    final store = _store;
    if (store == null || await store.exists(song.id)) return;
    final remote = await _fetch(song);
    if (remote != null) await store.write(song.id, remote);
  }

  /// Appelé à la suppression d'un téléchargement.
  Future<void> removeForDownload(String id) async => _store?.delete(id);

  Future<LrclibLyrics?> _fetch(Song song) async {
    final cached = await _cache?.read(song.id);
    if (cached != null) {
      final age = await _cache?.age(song.id);
      if (_filled(cached.syncedLyrics) ||
          (age != null && age < kPlainLyricsRetry)) {
        return cached;
      }
    }
    final found = await _search(song);
    if (found == null) return cached;
    await _cache?.write(song.id, found);
    return found;
  }

  /// Cherche avec tous les artistes, puis avec le premier seul : les duos
  /// sont souvent classés sous l'artiste principal. Des paroles minutées
  /// passent avant un texte simple.
  Future<LrclibLyrics?> _search(Song song) async {
    LrclibLyrics? plain;
    for (final artist in {song.artists.join(', '), ...song.artists.take(1)}) {
      final result = await _client.fetchLyrics(
        trackName: song.title,
        artistName: artist,
        durationSeconds: song.durationSeconds,
      );
      switch (result) {
        case Ok(:final value):
          if (_filled(value.syncedLyrics)) return value;
          if (_filled(value.plainLyrics)) plain ??= value;
        case Err(failure: NotFoundFailure()):
          break;
        case Err():
          // Réseau ou serveur en panne : un second appel échouerait aussi.
          return plain;
      }
    }
    return plain;
  }

  static bool _filled(String? text) => text != null && text.trim().isNotEmpty;
}
