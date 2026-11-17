// Tests de showAddSongsToPlaylistSheet (design refonte 2026-11-16) :
// feuille multi-morceaux pour ajouter plusieurs morceaux a une playlist.
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('showAddSongsToPlaylistSheet', () {
    late AppDatabase db;
    late ProviderContainer container;

    setUp(() async {
      db = AppDatabase(memoryConnection());
      final playlistRepo = DriftPlaylistRepository(db);
      final notifier = PlaylistsNotifier();

      // Create playlists
      final likedResult = await notifier.create('Titres aimes');
      final likedId = switch (likedResult) {
        Ok(value: final p) => p.id,
        Err() => fail('liked creation failed'),
      };

      final p2Result = await notifier.create('Playlist 2');
      final p2Id = switch (p2Result) {
        Ok(value: final p) => p.id,
        Err() => fail('p2 creation failed'),
      };

      // Update covers
      await (db.update(db.playlists)..where((t) => t.id.equals(int.parse(likedId))))
          .write(PlaylistsCompanion(
        coverUrl: Value('https://cdn.test/liked.jpg'),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
        updatedBy: const Value('test'),
      ));

      await (db.update(db.playlists)..where((t) => t.id.equals(int.parse(p2Id))))
          .write(PlaylistsCompanion(
        coverUrl: const Value('https://cdn.test/p2.jpg'),
        updatedAt: Value(DateTime.now().millisecondsSinceEpoch),
        updatedBy: const Value('test'),
      ));

      container = ProviderContainer(
        overrides: [
          playlistRepositoryProvider.overrideWithValue(playlistRepo),
          streamResolverProvider.overrideWithValue(
            FakeStreamResolver.resolving(kFakeStream),
          ),
        ],
      );
    });

    tearDown(() {
      container.dispose();
      db.close();
    });

    testWidgets('feuille multi-morceaux : choisit la playlist, ajoute tous les morceaux absents', (
      tester,
    ) async {
      // Create test songs
      final songs = [
        Song(
          id: 's1',
          title: 'Song 1',
          artists: ['Artist 1'],
          coverUrl: 'https://cdn.test/s1.jpg',
        ),
        Song(
          id: 's2',
          title: 'Song 2',
          artists: ['Artist 2'],
          coverUrl: 'https://cdn.test/s2.jpg',
        ),
        Song(
          id: 's3',
          title: 'Song 3',
          artists: ['Artist 3'],
          coverUrl: 'https://cdn.test/s3.jpg',
        ),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playlistRepositoryProvider.overrideWithValue(
              DriftPlaylistRepository(db),
            ),
            streamResolverProvider.overrideWithValue(
              FakeStreamResolver.resolving(kFakeStream),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showAddSongsToPlaylistSheet(
                    context,
                    songs: songs,
                  ),
                  child: const Text('Open Sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      // Verify sheet opens with correct title
      expect(find.text('Ajouter 3 morceaux a une playlist'), findsOneWidget);

      // Tap on Playlist 2
      await tester.tap(find.text('Playlist 2'));
      await tester.pumpAndSettle();

      // Verify songs were added (check via repository)
      final playlistRepo = DriftPlaylistRepository(db);
      final p2Songs = await container.read(playlistRepositoryProvider).songs('p2');
      expect(p2Songs.length, 3);
      expect(p2Songs.map((s) => s.id).toSet(), {'s1', 's2', 's3'});

      // Open again - duplicates should be excluded
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playlistRepositoryProvider.overrideWithValue(
              DriftPlaylistRepository(db),
            ),
            streamResolverProvider.overrideWithValue(
              FakeStreamResolver.resolving(kFakeStream),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showAddSongsToPlaylistSheet(
                    context,
                    songs: songs,
                  ),
                  child: const Text('Open Sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Playlist 2'));
      await tester.pumpAndSettle();

      // Should still be 3 (no duplicates)
      final p2Songs2 = await container.read(playlistRepositoryProvider).songs('p2');
      expect(p2Songs2.length, 3);
    });
  });
}