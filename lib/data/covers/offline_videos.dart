/// Petites vidéos en boucle des morceaux téléchargés, gardées sur l'appareil.
///
/// - Un téléchargement réussi enregistre la vidéo du morceau, s'il en a une
///   ([OfflineVideos.save]) ; les anciens téléchargements sont complétés au
///   prochain chargement de la liste ([OfflineVideos.saveAll]).
/// - Un morceau sans vidéo est noté, et recherché à nouveau un mois plus tard.
/// - Supprimer le téléchargement supprime sa vidéo.
///
/// Fichiers : `<dossier téléchargements>/videos/<id>.mp4` (`<id>.none` : pas
/// de vidéo), id assaini comme les fichiers audio.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// Stockage local des vidéos ; null = pas de stockage (tests, web).
final offlineVideosProvider = Provider<OfflineVideos?>((ref) => null);

/// Issue d'un enregistrement.
enum VideoSaveResult {
  saved,

  /// Le morceau n'a pas de vidéo, ou elle ne peut pas être enregistrée.
  none,

  /// Réseau en panne : à réessayer plus tard.
  offline,
}

class OfflineVideos {
  /// [find] : adresse de la vidéo d'un morceau, `null` s'il n'en a pas ; lève
  /// si la recherche échoue.
  OfflineVideos(
    Directory downloadsDirectory,
    this._client, {
    required this.find,
  }) : directory = Directory(
         '${downloadsDirectory.path}${Platform.pathSeparator}videos',
       ) {
    try {
      if (!directory.existsSync()) return;
      for (final file in directory.listSync().whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (name.endsWith('.mp4')) _sizes[name] = file.lengthSync();
        if (name.endsWith('.none') &&
            DateTime.now().difference(file.lastModifiedSync()) < _retryNone) {
          _none.add(name);
        }
      }
    } on FileSystemException {
      // Dossier illisible : les vidéos viendront du réseau.
    }
  }

  static const Duration _timeout = Duration(seconds: 15);
  static const Duration _retryNone = Duration(days: 30);
  static const int _maxBytes = 40 * 1024 * 1024;

  final Directory directory;
  final Future<String?> Function(Song song) find;
  final http.Client _client;

  /// Vidéos présentes et leur taille : l'affichage ne touche jamais le disque.
  final Map<String, int> _sizes = {};
  final Set<String> _none = {};
  final Map<String, Future<VideoSaveResult>> _pending = {};
  bool _filling = false;

  static String _safe(String id) =>
      id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  String _path(String name) =>
      '${directory.path}${Platform.pathSeparator}$name';

  /// Vidéo locale du morceau [id], ou null sans copie.
  String? pathOf(String id) {
    final name = '${_safe(id)}.mp4';
    return _sizes.containsKey(name) ? _path(name) : null;
  }

  /// Place occupée par les vidéos, en octets.
  int get bytesUsed => _sizes.values.fold(0, (a, b) => a + b);

  /// Enregistre la vidéo de [song] si ce n'est pas déjà fait. Ne lève jamais.
  Future<VideoSaveResult> save(Song song) {
    if (pathOf(song.id) != null) return Future.value(VideoSaveResult.saved);
    if (_none.contains('${_safe(song.id)}.none')) {
      return Future.value(VideoSaveResult.none);
    }
    return _pending[song.id] ??= _fetch(song)
        .whenComplete(() => unawaited(_pending.remove(song.id)));
  }

  /// Complète les vidéos manquantes de [songs], une à la fois. S'arrête dès
  /// que le réseau manque ; un seul passage en même temps. [stillWanted] est
  /// demandé avant chaque morceau : il a pu être supprimé entre-temps.
  /// Vrai si au moins une vidéo a été ajoutée.
  Future<bool> saveAll(
    Iterable<Song> songs, {
    required bool Function(String id) stillWanted,
  }) async {
    if (_filling) return false;
    _filling = true;
    var added = false;
    try {
      for (final song in songs.toList()) {
        if (pathOf(song.id) != null || !stillWanted(song.id)) continue;
        final result = await save(song);
        if (result == VideoSaveResult.offline) break;
        added |= result == VideoSaveResult.saved;
      }
    } finally {
      _filling = false;
    }
    return added;
  }

  /// Supprime la vidéo du morceau [id], même en cours d'enregistrement.
  Future<void> delete(String id) async {
    await _pending[id];
    final safe = _safe(id);
    _sizes.remove('$safe.mp4');
    _none.remove('$safe.none');
    for (final name in ['$safe.mp4', '$safe.none']) {
      try {
        final file = File(_path(name));
        if (await file.exists()) await file.delete();
      } on FileSystemException {
        // Vidéo en cours de lecture : sans effet sur le morceau.
      }
    }
  }

  Future<VideoSaveResult> _fetch(Song song) async {
    final safe = _safe(song.id);
    final part = File(_path('$safe.part'));
    try {
      final address = await find(song);
      final Uri? file;
      if (address == null) {
        file = null;
      } else {
        final playlist = Uri.parse(address);
        final response = await _client.get(playlist).timeout(_timeout);
        if (response.statusCode != 200) return VideoSaveResult.offline;
        file = singleFileOf(utf8.decode(response.bodyBytes), playlist);
      }
      if (!await directory.exists()) await directory.create(recursive: true);
      if (file == null) {
        await File(_path('$safe.none')).writeAsString('');
        _none.add('$safe.none');
        return VideoSaveResult.none;
      }
      final response = await _client
          .send(http.Request('GET', file))
          .timeout(_timeout);
      if (response.statusCode != 200) return VideoSaveResult.offline;
      final sink = part.openWrite();
      var size = 0;
      try {
        await for (final chunk in response.stream.timeout(_timeout)) {
          size += chunk.length;
          if (size > _maxBytes)
            throw const FormatException('vidéo trop lourde');
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      final expected = response.contentLength;
      if (size == 0 || (expected != null && expected != size)) {
        throw const FormatException('vidéo incomplète');
      }
      await part.rename(_path('$safe.mp4'));
      _sizes['$safe.mp4'] = size;
      return VideoSaveResult.saved;
    } on Object {
      try {
        if (await part.exists()) await part.delete();
      } on FileSystemException {
        // Écrasé au prochain essai.
      }
      return VideoSaveResult.offline;
    }
  }
}

/// Fichier unique que découpe une liste de lecture HLS, `null` si elle en
/// désigne plusieurs ou si elle est protégée : seule une vidéo libre et
/// complète est enregistrée.
Uri? singleFileOf(String playlist, Uri base) {
  final files = <String>{};
  for (final line in const LineSplitter().convert(playlist)) {
    if (line.startsWith('#EXT-X-KEY') && !line.contains('METHOD=NONE')) {
      return null;
    }
    if (line.startsWith('#EXT-X-MAP')) {
      final map = RegExp('URI="([^"]+)"').firstMatch(line)?.group(1);
      if (map != null) files.add(map);
    } else if (line.trim().isNotEmpty && !line.startsWith('#')) {
      files.add(line.trim());
    }
  }
  if (files.length != 1) return null;
  final uri = base.resolve(files.single);
  return uri.isScheme('https') && uri.path.endsWith('.mp4') ? uri : null;
}
