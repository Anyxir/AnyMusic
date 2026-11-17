// Tests de linerRouteCoverUrlProvider (design refonte 2026-11-16) : résolution
// de la pochette par localisation courante pour le fond de page.
import 'package:anymusic/app/liner_background_source.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/artist/artist_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart'
    show playlistsControllerProvider, PlaylistsNotifier, PlaylistsState;
import 'package:anymusic/features/search/search_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fake notifier that returns a fixed playlists state.
class _FakePlaylistsNotifier extends PlaylistsNotifier {
  @override
  PlaylistsState build() => PlaylistsState(
        playlists: [
          Playlist(
            id: 'liked',
            name: 'Titres aimés',
            isLikedSongs: true,
            coverUrl: 'https://cdn.test/liked.jpg',
            songs: [
              Song(
                id: 's1',
                title: 'Song 1',
                artists: ['Artist 1'],
                coverUrl: 'https://cdn.test/s1.jpg',
              ),
            ],
            updatedAt: DateTime.now().millisecondsSinceEpoch,
            updatedBy: 'test',
          ),
          Playlist(
            id: 'p2',
            name: 'Playlist 2',
            isLikedSongs: false,
            coverUrl: 'https://cdn.test/p2.jpg',
            songs: [
              Song(
                id: 's2',
                title: 'Song 2',
                artists: ['Artist 2'],
                coverUrl: 'https://cdn.test/s2.jpg',
              ),
            ],
            updatedAt: DateTime.now().millisecondsSinceEpoch,
            updatedBy: 'test',
          ),
        ],
        isLoading: false,
        failure: null,
      );
}

void main() {
  group('linerRouteCoverUrlProvider - route parsing', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer(
        overrides: [
          playlistsControllerProvider.overrideWith(
            _FakePlaylistsNotifier.new,
          ),
          searchRepositoryProvider.overrideWithValue(
            _FakeSearchRepository(),
          ),
          // Override the specific family members for artist controller
          artistControllerProvider('a1').overrideWithValue(
            const AsyncValue.data(
              ArtistDetail(
                id: 'a1',
                name: 'Artist 1',
                imageUrl: 'https://cdn.test/artist1.jpg',
              ),
            ),
          ),
          artistControllerProvider('unknown').overrideWithValue(
            const AsyncValue.data(
              ArtistDetail(id: 'unknown', name: 'Unknown'),
            ),
          ),
        ],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test("'/playlists' → liked cover", () {
      final url = container.read(linerRouteCoverUrlProvider('/playlists'));
      expect(url, 'https://cdn.test/liked.jpg');
    });

    test("'/' → null (empty segments)", () {
      final url = container.read(linerRouteCoverUrlProvider('/'));
      expect(url, isNull);
    });

    test("'' → null (empty string)", () {
      final url = container.read(linerRouteCoverUrlProvider(''));
      expect(url, isNull);
    });

    test("'/settings' → null", () {
      final url = container.read(linerRouteCoverUrlProvider('/settings'));
      expect(url, isNull);
    });

    test("'/library' → null", () {
      final url = container.read(linerRouteCoverUrlProvider('/library'));
      expect(url, isNull);
    });

    test("'/search' → null", () {
      final url = container.read(linerRouteCoverUrlProvider('/search'));
      expect(url, isNull);
    });

    test("'/playlist/p2' → p2 cover", () {
      final url = container.read(linerRouteCoverUrlProvider('/playlist/p2'));
      expect(url, 'https://cdn.test/p2.jpg');
    });

    test("'/artist/a1' → artist image", () {
      final url = container.read(linerRouteCoverUrlProvider('/artist/a1'));
      expect(url, 'https://cdn.test/artist1.jpg');
    });

    test("'/artist/unknown' → null", () {
      final url = container.read(linerRouteCoverUrlProvider('/artist/unknown'));
      expect(url, isNull);
    });
  });
}

class _FakeSearchRepository implements MusicCatalogRepository {
  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) async {
    if (id == 'a1') {
      return Ok(
        const ArtistDetail(
          id: 'a1',
          name: 'Artist 1',
          imageUrl: 'https://cdn.test/artist1.jpg',
        ),
      );
    }
    return Err(const NotFoundFailure('artist'));
  }

  @override
  Future<Result<AlbumDetail, Failure>> album(String id) async =>
      Err(const NotFoundFailure('album'));

  @override
  Future<Result<List<Song>, Failure>> artistSongs(String id,
      {int page = 0}) async =>
      Ok(const []);

  @override
  Future<Result<SearchPage, Failure>> search(String query,
      {int page = 0}) async =>
      Ok(const SearchPage(songs: [], total: 0, page: 0));

  @override
  Future<Result<Song, Failure>> song(String id) async =>
      Err(const NotFoundFailure('song'));

  @override
  Future<Result<List<Song>, Failure>> suggestions(String id,
      {int limit = 10}) async =>
      Ok(const []);
}