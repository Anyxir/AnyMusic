/// Paroles d'AnyMusic : LRCLIB en ligne, copie locale pour les morceaux
/// téléchargés.
///
/// - Un téléchargement réussi enregistre aussi les paroles du morceau
///   ([LyricsRepository.saveForDownload]) : elles s'affichent hors ligne.
/// - La lecture lit d'abord la copie locale, puis LRCLIB.
/// - Supprimer le téléchargement supprime ses paroles.
///
/// Fichiers : `<dossier téléchargements>/lyrics/<id>.json`
/// (`{"synced": "...", "plain": "..."}`), id assaini comme les fichiers
/// audio (aucune traversée de dossier).
library;

import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/lrclib_client.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Client LRCLIB (surchargé en test).
final lrclibClientProvider = Provider<LrclibClient>((ref) => LrclibClient());

/// Stockage local des paroles ; null = pas de stockage (tests, web).
final offlineLyricsStoreProvider = Provider<OfflineLyricsStore?>((ref) => null);

final lyricsRepositoryProvider = Provider<LyricsRepository>(
  (ref) => LyricsRepository(
    ref.watch(lrclibClientProvider),
    ref.watch(offlineLyricsStoreProvider),
  ),
);

/// Fichiers de paroles à côté des téléchargements.
class OfflineLyricsStore {
  OfflineLyricsStore(Directory downloadsDirectory)
    : directory = Directory(
        '${downloadsDirectory.path}${Platform.pathSeparator}lyrics',
      );

  final Directory directory;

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
    } on Object {
      // Paroles facultatives : un échec d'écriture n'affecte pas le morceau.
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

class LyricsRepository {
  LyricsRepository(this._client, this._store);

  final LrclibClient _client;
  final OfflineLyricsStore? _store;

  /// Paroles de [song] : copie locale d'abord, puis LRCLIB. [persist] :
  /// enregistre la réponse réseau (morceau téléchargé sans paroles locales).
  Future<LrclibLyrics?> load(Song song, {bool persist = false}) async {
    final local = await _store?.read(song.id);
    if (local != null) return local;
    final remote = await _fetch(song);
    if (remote != null && persist) await _store?.write(song.id, remote);
    return remote;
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
    final result = await _client.fetchLyrics(
      trackName: song.title,
      artistName: song.artists.join(', '),
      durationSeconds: song.durationSeconds,
    );
    return result.when(ok: (l) => l, err: (_) => null);
  }
}
