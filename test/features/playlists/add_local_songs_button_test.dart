// « Depuis le téléphone » : ajoute les fichiers choisis à la playlist ;
// absent hors Android.
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/downloads/local_audio_importer.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import '../player/fake_playback_engine.dart';

class _FakeImporter implements LocalAudioImporter {
  @override
  Future<({List<Song> songs, int failed})?> pick() async => (
    songs: const [Song(id: 'local_a', title: 'Mon fichier', artists: [])],
    failed: 0,
  );
}

const _button = Key('playlist-add-local');

void main() {
  Future<void> open(WidgetTester t, LocalAudioImporter? importer) async {
    final database = AppDatabase(memoryConnection());
    addTearDown(database.close);
    final engine = FakePlaybackEngine();
    addTearDown(engine.close);
    final repository = DriftPlaylistRepository(database);
    final created = await repository.create('Route');
    final id = (created as Ok<Playlist, Failure>).value.id;
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playlistRepositoryProvider.overrideWithValue(repository),
          playbackEngineProvider.overrideWithValue(engine),
          streamResolverProvider.overrideWithValue(
            FakeStreamResolver.resolving(kFakeStream),
          ),
          downloadsRepositoryProvider.overrideWithValue(
            FakeDownloadRepository(),
          ),
          localAudioImporterProvider.overrideWithValue(importer),
        ],
        child: app(PlaylistDetailScreen(playlistId: id)),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  shellTest('ajoute le fichier choisi à la playlist', (t) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await open(t, _FakeImporter());
    await t.tap(find.byKey(_button));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Mon fichier'), findsOneWidget);
    expect(find.text('Depuis le téléphone'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('absent sans import disponible', (t) async {
    await open(t, null);
    expect(find.byKey(_button), findsNothing);
  });
}
