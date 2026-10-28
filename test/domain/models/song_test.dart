// Tests du domaine pur : modèles Song/MediaStream et contrats de repositories.
//
// Le contrat catalogue est relu depuis le disque pour verrouiller les 6
// opérations de lecture et interdire toute opération d'écriture distante
// (spec C1).
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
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
  test('contrat: les 6 opérations existent et aucune écriture réseau '
      "n'est déclarée", () {
    expect(_FakeCatalog(), isA<MusicCatalogRepository>());
    final src = File('lib/domain/repositories/music_catalog_repository.dart')
        .readAsStringSync();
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
      RegExp(
        r'\b(post|put|delete|patch)\b',
        caseSensitive: false,
      ).hasMatch(src),
      isFalse,
      reason: 'écriture distante interdite (spec C1)',
    );
  });
  test('contrat: StreamResolver et LibraryRepository sont implémentables', () {
    expect(_FakeStreamResolver(), isA<StreamResolver>());
    expect(_FakeLibrary(), isA<LibraryRepository>());
  });

  // T3 — métadonnées de domaine : année et identifiants d'artistes.
  // `artistIds` est aligné par index sur `artists` ; une entrée sans
  // identifiant est un emplacement vide (`''`), jamais un id inventé.
  group('Song — year et artistIds', () {
    test('champs absents → year null, artistIds vide par défaut', () {
      const s = Song(id: 's', title: 'T', artists: ['Adele']);
      expect(s.year, isNull);
      expect(s.artistIds, isEmpty);
    });

    test('égalité et hash inclusifs sur year et artistIds', () {
      const a = Song(
        id: 's',
        title: 'T',
        artists: ['Adele'],
        year: '2024',
        artistIds: ['a1'],
      );
      const b = Song(
        id: 's',
        title: 'T',
        artists: ['Adele'],
        year: '2024',
        artistIds: ['a1'],
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a ==
            const Song(
              id: 's',
              title: 'T',
              artists: ['Adele'],
              year: '2025',
              artistIds: ['a1'],
            ),
        isFalse,
        reason: 'une année différente est discriminante',
      );
      expect(
        a ==
            const Song(
              id: 's',
              title: 'T',
              artists: ['Adele'],
              year: '2024',
              artistIds: ['a2'],
            ),
        isFalse,
        reason: 'un identifiant différent est discriminant',
      );
    });

    test("artistIdAt renvoie l'id aligné, null hors bornes ou vide", () {
      const s = Song(
        id: 's',
        title: 'T',
        artists: ['X', 'Y'],
        artistIds: ['', 'a2'],
      );
      expect(s.artistIdAt(-1), isNull, reason: 'sous la borne');
      expect(s.artistIdAt(0), isNull, reason: 'emplacement vide : pas de lien');
      expect(s.artistIdAt(1), 'a2');
      expect(s.artistIdAt(2), isNull, reason: 'au-delà de la liste');
    });
  });

  group('DownloadedTrack — year et artistIds', () {
    const base = DownloadedTrack(
      id: 's',
      title: 'T',
      artists: ['Adele'],
      localPath: '/tmp/s.mp4',
      qualityLabel: '320kbps',
      bytes: 1,
      year: '2024',
      artistIds: ['a1'],
    );

    test('champs absents → year null, artistIds vide par défaut', () {
      const t = DownloadedTrack(
        id: 's',
        title: 'T',
        artists: ['Adele'],
        localPath: '/tmp/s.mp4',
        qualityLabel: '320kbps',
        bytes: 1,
      );
      expect(t.year, isNull);
      expect(t.artistIds, isEmpty);
    });

    test('égalité et hash inclusifs sur year et artistIds', () {
      expect(base, base.copyWith());
      expect(base.hashCode, base.copyWith().hashCode);
      expect(base == base.copyWith(year: '2025'), isFalse);
      expect(base == base.copyWith(artistIds: ['a2']), isFalse);
    });

    test('copyWith conserve les autres champs', () {
      final modified = base.copyWith(year: '1999');
      expect(modified.id, base.id);
      expect(modified.title, base.title);
      expect(modified.artists, base.artists);
      expect(modified.localPath, base.localPath);
      expect(modified.qualityLabel, base.qualityLabel);
      expect(modified.bytes, base.bytes);
      expect(modified.year, '1999');
      expect(modified.artistIds, base.artistIds);
    });
  });

  group('Playlist — stamps de contenu (synchro v2)', () {
    test('champs absents → updatedAt 0, updatedBy vide par défaut', () {
      const p = Playlist(id: '1', name: 'Road');
      expect(p.updatedAt, 0);
      expect(p.updatedBy, '');
    });

    test('égalité et hash inclusifs sur updatedAt et updatedBy', () {
      const base = Playlist(id: '1', name: 'Road', updatedAt: 100);
      const identical = Playlist(id: '1', name: 'Road', updatedAt: 100);
      const newer = Playlist(id: '1', name: 'Road', updatedAt: 200);
      const byOther = Playlist(
        id: '1',
        name: 'Road',
        updatedAt: 100,
        updatedBy: 'device-b',
      );

      expect(base, identical);
      expect(base.hashCode, identical.hashCode);
      expect(base == newer, isFalse, reason: 'updatedAt arbitre (spec §2)');
      expect(base == byOther, isFalse, reason: 'updatedBy départage');
    });
  });
}

class _FakeCatalog implements MusicCatalogRepository {
  @override
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) =>
      throw UnimplementedError();
  @override
  Future<Result<Song, Failure>> song(String id) => throw UnimplementedError();
  @override
  Future<Result<List<Song>, Failure>> suggestions(
    String id, {
    int limit = 10,
  }) => throw UnimplementedError();
  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) =>
      throw UnimplementedError();
  @override
  Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0}) =>
      throw UnimplementedError();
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
