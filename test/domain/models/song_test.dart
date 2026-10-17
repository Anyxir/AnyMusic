// Tests du domaine pur : modèles Song/MediaStream et contrats de repositories.
//
// Le contrat catalogue est relu depuis le disque pour verrouiller les 6
// opérations de lecture et interdire toute opération d'écriture distante
// (spec C1).
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/library_repository.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Song sans flux résolu ne propose pas de lecture', () {
    const s = Song(
      id: 'WQhKX4KX',
      title: 'Skyfall',
      artists: ['Adele'],
      resolvedStream: null,
    );
    expect(s.hasPlayableStream, isFalse);
  });
  test('Song avec flux résolu propose la lecture', () {
    const s = Song(
      id: 'WQhKX4KX',
      title: 'Skyfall',
      artists: ['Adele'],
      resolvedStream: MediaStream(
        url: 'https://aac.saavncdn.com/x_320.mp4',
        qualityLabel: '320kbps',
        bitrateKbps: 320,
        container: 'mp4',
      ),
    );
    expect(s.hasPlayableStream, isTrue);
    expect(s.resolvedStream!.container, 'mp4');
  });
  test('égalité de valeur et champs absents tolérés', () {
    expect(
      const Song(id: 'a', title: 't', artists: [], resolvedStream: null),
      const Song(id: 'a', title: 't', artists: [], resolvedStream: null),
    );
    expect(
      const Song(
        id: 'a',
        title: 't',
        artists: [],
        albumName: null,
        resolvedStream: null,
      ).albumName,
      isNull,
    );
  });
  // Contrat complet : cette classe doit compiler — toute divergence de
  // signature casse le test.
  test(
    'contrat: les 6 opérations existent et aucune écriture réseau '
    "n'est déclarée",
    () {
      expect(_FakeCatalog(), isA<MusicCatalogRepository>());
      final src = File(
        'lib/domain/repositories/music_catalog_repository.dart',
      ).readAsStringSync();
      for (final op in [
        'search',
        'song',
        'suggestions',
        'artist',
        'artistSongs',
        'album',
      ]) {
        expect(src, contains(op), reason: 'opération manquante: $op');
      }
      expect(
        RegExp(r'\b(post|put|delete|patch)\b', caseSensitive: false)
            .hasMatch(src),
        isFalse,
        reason: 'écriture distante interdite (spec C1)',
      );
    },
  );
  test('contrat: StreamResolver et LibraryRepository sont implémentables', () {
    expect(_FakeStreamResolver(), isA<StreamResolver>());
    expect(_FakeLibrary(), isA<LibraryRepository>());
  });
}

class _FakeCatalog implements MusicCatalogRepository {
  @override
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) =>
      throw UnimplementedError();
  @override
  Future<Result<Song, Failure>> song(String id) =>
      throw UnimplementedError();
  @override
  Future<Result<List<Song>, Failure>> suggestions(
    String id, {
    int limit = 10,
  }) => throw UnimplementedError();
  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) =>
      throw UnimplementedError();
  @override
  Future<Result<List<Song>, Failure>> artistSongs(
    String id, {
    int page = 0,
  }) => throw UnimplementedError();
  @override
  Future<Result<AlbumDetail, Failure>> album(String id) =>
      throw UnimplementedError();
}

class _FakeStreamResolver implements StreamResolver {
  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) =>
      throw UnimplementedError();
}

class _FakeLibrary implements LibraryRepository {
  @override
  Stream<List<Song>> watchFavorites() => const Stream.empty();
  @override
  Future<Result<bool, Failure>> toggleFavorite(Song song) =>
      throw UnimplementedError();
  @override
  Stream<List<Playlist>> watchPlaylists() => const Stream.empty();
  @override
  Future<Result<List<Song>, Failure>> history() => throw UnimplementedError();
}
