/// Pochettes des morceaux téléchargés, gardées sur l'appareil.
///
/// - Un téléchargement réussi enregistre la pochette avec le morceau
///   ([OfflineCovers.save]) ; les téléchargements antérieurs sont complétés
///   au prochain chargement de la liste ([OfflineCovers.saveAll]).
/// - Une pochette est rangée par adresse : les morceaux d'un même album
///   partagent le même fichier, supprimé avec le dernier d'entre eux.
/// - L'affichage demande [OfflineCovers.pathOf] et retombe sur le réseau
///   sans copie locale.
///
/// Fichiers : `<dossier téléchargements>/covers/<sha1 de l'adresse>`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// Stockage local des pochettes ; null = pas de stockage (tests, web).
final offlineCoversProvider = Provider<OfflineCovers?>((ref) => null);

/// Issue d'un enregistrement.
enum CoverSaveResult {
  saved,

  /// Adresse sans image exploitable, ou écriture refusée.
  unavailable,

  /// Réseau injoignable : inutile d'essayer les suivantes.
  offline,
}

class OfflineCovers {
  OfflineCovers(Directory downloadsDirectory, this._client)
    : directory = Directory(
        '${downloadsDirectory.path}${Platform.pathSeparator}covers',
      ) {
    try {
      if (!directory.existsSync()) return;
      for (final file in directory.listSync().whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (!name.endsWith('.part')) _known.add(name);
      }
    } on FileSystemException {
      // Dossier illisible : les pochettes viendront du réseau.
    }
  }

  /// Stockage de l'application, lu par les widgets de pochette (posé au
  /// montage). Null : tout vient du réseau.
  static OfflineCovers? current;

  static const Duration _timeout = Duration(seconds: 15);
  static const int _maxBytes = 10 * 1024 * 1024;

  final Directory directory;
  final http.Client _client;

  /// Noms des fichiers présents : l'affichage ne touche jamais le disque
  /// pour savoir s'il a une copie.
  final Set<String> _known = {};
  final Map<String, Future<CoverSaveResult>> _pending = {};
  bool _filling = false;

  static String _name(String url) => sha1.convert(utf8.encode(url)).toString();

  String _path(String name) =>
      '${directory.path}${Platform.pathSeparator}$name';

  /// Fichier local de la pochette [url], ou null sans copie.
  String? pathOf(String url) {
    final name = _name(url);
    return _known.contains(name) ? _path(name) : null;
  }

  /// Enregistre la pochette [url] si elle ne l'est pas déjà. Ne lève jamais.
  Future<CoverSaveResult> save(String? url) {
    if (url == null || url.isEmpty) {
      return Future.value(CoverSaveResult.unavailable);
    }
    if (pathOf(url) != null) return Future.value(CoverSaveResult.saved);
    return _pending[url] ??= _fetch(
      url,
    ).whenComplete(() => unawaited(_pending.remove(url)));
  }

  /// Complète les pochettes manquantes de [urls], une à la fois. S'arrête
  /// dès que le réseau manque ; un seul passage en même temps.
  Future<void> saveAll(Iterable<String?> urls) async {
    if (_filling) return;
    _filling = true;
    try {
      for (final url in urls.toSet()) {
        if (await save(url) == CoverSaveResult.offline) return;
      }
    } finally {
      _filling = false;
    }
  }

  /// Range l'image [bytes], tirée d'un fichier du téléphone, et rend son
  /// adresse ; null si ce n'est pas une image. Ne lève jamais.
  Future<String?> put(List<int> bytes) async {
    if (bytes.length > _maxBytes || !_isImage(bytes)) return null;
    final url = 'local:${sha1.convert(bytes)}';
    if (pathOf(url) != null) return url;
    try {
      await _write(_name(url), bytes);
      return url;
    } on FileSystemException {
      return null;
    }
  }

  /// Supprime la copie de [url].
  Future<void> delete(String url) async {
    final name = _name(url);
    if (!_known.remove(name)) return;
    try {
      await File(_path(name)).delete();
    } on FileSystemException {
      // Fichier déjà absent ou retenu : sans effet sur le morceau.
    }
  }

  Future<CoverSaveResult> _fetch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return CoverSaveResult.unavailable;
    }
    try {
      final response = await _client.get(uri).timeout(_timeout);
      final bytes = response.bodyBytes;
      if (response.statusCode != 200 ||
          bytes.length > _maxBytes ||
          !_isImage(bytes)) {
        return CoverSaveResult.unavailable;
      }
      await _write(_name(url), bytes);
      return CoverSaveResult.saved;
    } on FileSystemException {
      return CoverSaveResult.unavailable;
    } on Object {
      return CoverSaveResult.offline;
    }
  }

  Future<void> _write(String name, List<int> bytes) async {
    if (!await directory.exists()) await directory.create(recursive: true);
    final part = File('${_path(name)}.part');
    await part.writeAsBytes(bytes, flush: true);
    await part.rename(_path(name));
    _known.add(name);
  }

  /// JPEG, PNG, GIF ou WebP : une page d'erreur servie en 200 n'est jamais
  /// enregistrée à la place d'une pochette.
  static bool _isImage(List<int> b) {
    if (b.length < 12) return false;
    bool at(int offset, List<int> magic) {
      for (var i = 0; i < magic.length; i++) {
        if (b[offset + i] != magic[i]) return false;
      }
      return true;
    }

    return at(0, const [0xFF, 0xD8, 0xFF]) ||
        at(0, const [0x89, 0x50, 0x4E, 0x47]) ||
        at(0, const [0x47, 0x49, 0x46, 0x38]) ||
        (at(0, const [0x52, 0x49, 0x46, 0x46]) &&
            at(8, const [0x57, 0x45, 0x42, 0x50]));
  }
}
