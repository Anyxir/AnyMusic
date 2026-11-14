// Tests de l'orchestration du matching (Tâche 5, plan import 2026-11-12).
// Faux catalogue : bare implements MusicCatalogRepository, search scriptée.
import 'package:flutter_test/flutter_test.dart';
import 'package:anymusic/domain/import/track_matcher.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/track_match.dart';
import 'package:anymusic/domain/import/matching.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/errors/failures.dart';

/// Faux MusicCatalogRepository pour tester l'orchestration.
class FakeCatalogRepository implements MusicCatalogRepository {
  final Map<String, Result<SearchPage, Failure>> _responses;
  int callCount = 0;
  int concurrentCalls = 0;
  int maxConcurrentCalls = 0;

  FakeCatalogRepository(this._responses);

  @override
  Future<Result<SearchPage, Failure>> search(
    String query, {
    int page = 0,
  }) async {
    callCount++;
    concurrentCalls++;
    if (concurrentCalls > maxConcurrentCalls) {
      maxConcurrentCalls = concurrentCalls;
    }

    // Simuler un délai pour tester la concurrence (100ms pour laisser le temps aux 4 slots)
    await Future.delayed(const Duration(milliseconds: 100));

    final result = _responses[query] ?? Err(NoConnectionFailure());
    concurrentCalls--;
    return result;
  }

  @override
  Future<Result<Song, Failure>> song(String id) async =>
      Err(NoConnectionFailure());

  @override
  Future<Result<List<Song>, Failure>> suggestions(
    String id, {
    int limit = 10,
  }) async => Err(NoConnectionFailure());

  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) async =>
      Err(NoConnectionFailure());

  @override
  Future<Result<List<Song>, Failure>> artistSongs(
    String id, {
    int page = 0,
  }) async => Err(NoConnectionFailure());

  @override
  Future<Result<AlbumDetail, Failure>> album(String id) async =>
      Err(NoConnectionFailure());
}

void main() {
  group('matchTracks orchestration', () {
    const catalogSong = Song(
      id: 'catalog-1',
      title: 'Skyfall',
      artists: ['Adele'],
      durationSeconds: 213,
    );

    test('un seul appel search par piste', () async {
      final repo = FakeCatalogRepository({
        'Skyfall Adele': Ok(
          SearchPage(songs: [catalogSong], total: 1, page: 0),
        ),
      });

      final tracks = [
        ImportedTrack(title: 'Skyfall', artists: ['Adele'], durationMs: 213000),
      ];

      final matches = await matchTracks(tracks, repo);

      expect(repo.callCount, 1);
      expect(matches.length, 1);
      expect(matches.first.isApproved, isTrue);
    });

    test('erreur catalogue → pending(catalogLookupFailed)', () async {
      final repo = FakeCatalogRepository({
        'Unknown Unknown': Err(NoConnectionFailure()),
      });

      final tracks = [
        ImportedTrack(
          title: 'Unknown',
          artists: ['Unknown'],
          durationMs: 200000,
        ),
      ];

      final matches = await matchTracks(tracks, repo);

      expect(matches.length, 1);
      expect(matches.first.isPending, isTrue);
      expect(matches.first.reason, MatchReason.catalogLookupFailed);
    });

    test('page vide → pending(noCatalogCandidates)', () async {
      final repo = FakeCatalogRepository({
        'Unknown Unknown': Ok(SearchPage(songs: [], total: 0, page: 0)),
      });

      final tracks = [
        ImportedTrack(
          title: 'Unknown',
          artists: ['Unknown'],
          durationMs: 200000,
        ),
      ];

      final matches = await matchTracks(tracks, repo);

      expect(matches.length, 1);
      expect(matches.first.isPending, isTrue);
      expect(matches.first.reason, MatchReason.noCatalogCandidates);
    });

    test('concurrence 4 : 4 recherches partent avant la première réponse', () async {
      final repo = FakeCatalogRepository({
        'Track 1 Artist': Ok(
          SearchPage(songs: [catalogSong], total: 1, page: 0),
        ),
        'Track 2 Artist': Ok(
          SearchPage(songs: [catalogSong], total: 1, page: 0),
        ),
        'Track 3 Artist': Ok(
          SearchPage(songs: [catalogSong], total: 1, page: 0),
        ),
        'Track 4 Artist': Ok(
          SearchPage(songs: [catalogSong], total: 1, page: 0),
        ),
        'Track 5 Artist': Ok(
          SearchPage(songs: [catalogSong], total: 1, page: 0),
        ),
      });

      final tracks = [
        ImportedTrack(
          title: 'Track 1',
          artists: ['Artist'],
          durationMs: 200000,
        ),
        ImportedTrack(
          title: 'Track 2',
          artists: ['Artist'],
          durationMs: 200000,
        ),
        ImportedTrack(
          title: 'Track 3',
          artists: ['Artist'],
          durationMs: 200000,
        ),
        ImportedTrack(
          title: 'Track 4',
          artists: ['Artist'],
          durationMs: 200000,
        ),
        ImportedTrack(
          title: 'Track 5',
          artists: ['Artist'],
          durationMs: 200000,
        ),
      ];

      await matchTracks(tracks, repo);

      // La concurrence de 4 signifie que maxConcurrentCalls devrait atteindre 4
      expect(repo.maxConcurrentCalls, greaterThanOrEqualTo(4));
    });

    test('≤ kMaxCandidates examinés', () async {
      final manySongs = List.generate(
        15,
        (i) => Song(
          id: 'catalog-$i',
          title: 'Song $i',
          artists: ['Artist'],
          durationSeconds: 200,
        ),
      );

      final repo = FakeCatalogRepository({
        'Song Artist': Ok(SearchPage(songs: manySongs, total: 15, page: 0)),
      });

      final tracks = [
        ImportedTrack(title: 'Song', artists: ['Artist'], durationMs: 200000),
      ];

      final matches = await matchTracks(tracks, repo);

      expect(
        matches.first.candidates.length,
        lessThanOrEqualTo(kMaxCandidates),
      );
    });
  });

  group('isSystemicFailure', () {
    test('0 approbation + dominant catalogLookupFailed → true', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.catalogLookupFailed,
        ),
        TrackMatch(
          track: ImportedTrack(title: 'T2', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.catalogLookupFailed,
        ),
        TrackMatch(
          track: ImportedTrack(title: 'T3', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.lowConfidence,
        ),
      ];

      expect(isSystemicFailure(matches), isTrue);
    });

    test(
      '0 approbation + dominant lowConfidence → false (la revue a du sens)',
      () {
        final matches = [
          TrackMatch(
            track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
            status: MatchStatus.pending,
            reason: MatchReason.lowConfidence,
          ),
          TrackMatch(
            track: ImportedTrack(title: 'T2', artists: ['A'], durationMs: 1000),
            status: MatchStatus.pending,
            reason: MatchReason.lowConfidence,
          ),
        ];

        expect(isSystemicFailure(matches), isFalse);
      },
    );

    test('au moins 1 approbation → false', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.approved,
        ),
        TrackMatch(
          track: ImportedTrack(title: 'T2', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.catalogLookupFailed,
        ),
      ];

      expect(isSystemicFailure(matches), isFalse);
    });

    test('liste vide → false', () {
      expect(isSystemicFailure([]), isFalse);
    });
  });
}
