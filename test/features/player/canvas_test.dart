// Petite vidéo en boucle : à la place de la pochette dans « À l'écoute » et
// derrière les paroles, sinon la pochette. Aucune mention de la source.
import 'dart:io';

import 'package:anymusic/data/covers/offline_videos.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/canvas/canvas_controller.dart';
import 'package:anymusic/features/player/canvas/canvas_video.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_screen.dart';
import 'package:anymusic/features/player/presentation/now_playing_panel.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../helpers/app.dart';
import 'fake_playback_engine.dart';

const _with = Song(id: 'AAA', title: 'Parle moi', artists: ['Favé']);
const _without = Song(id: 'BBB', title: 'Skyfall', artists: ['Adele']);
final _lyrics = SongLyrics(
  synced: true,
  lines: [
    for (var i = 0; i < 6; i++)
      LyricLine(
        start: Duration(seconds: i * 4),
        text: 'Ligne numéro $i',
      ),
  ],
);

class _NoPlaylists extends PlaylistsNotifier {
  @override
  PlaylistsState build() => const PlaylistsState();
}

Future<ProviderContainer> _mount(
  WidgetTester t,
  Widget child, {
  Size size = const Size(1280, 800),
  bool reduced = false,
  OfflineVideos? videos,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
        streamResolverProvider.overrideWithValue(
          FakeStreamResolver.resolving(kFakeStream),
        ),
        playlistsControllerProvider.overrideWith(_NoPlaylists.new),
        offlineVideosProvider.overrideWithValue(videos),
        canvasFinderProvider.overrideWithValue(
          (song) async => song.id == 'AAA' ? 'boucle' : null,
        ),
        canvasSurfaceProvider.overrideWithValue((url) => Text('vidéo $url')),
        currentSongLyricsProvider.overrideWith((ref) async => _lyrics),
      ],
      child: app(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: Material(child: child),
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(t.element(find.byWidget(child)));
  await container.read(playerControllerProvider.notifier).setQueue([
    _with,
    _without,
  ]);
  await _settle(t);
  return container;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  const panel = Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 340, child: NowPlayingPanel()),
  );

  shellTest('panneau : la vidéo bord à bord, puis la pochette au titre '
      'suivant', (t) async {
    final container = await _mount(t, panel);
    final canvas = find.byKey(const Key('now-playing-canvas'));
    expect(find.text('vidéo boucle'), findsOneWidget);
    expect(t.getSize(canvas).width, 340);
    expect(
      t.getRect(canvas).contains(t.getCenter(find.text('Parle moi').first)),
      isTrue,
      reason: 'titre posé sur la vidéo',
    );

    await container.read(playerControllerProvider.notifier).next();
    await _settle(t);
    expect(canvas, findsNothing);
    expect(find.byType(SongCover), findsWidgets);
    expect(t.takeException(), isNull);
  });

  shellTest('animations réduites : la pochette', (t) async {
    await _mount(t, panel, reduced: true);
    expect(find.text('vidéo boucle'), findsNothing);
  });

  for (final size in const [Size(1280, 800), Size(390, 844)]) {
    shellTest('paroles, ${size.width.round()} px : vidéo, sans mention de la '
        'source', (t) async {
      await _mount(t, const LyricsScreen(), size: size);
      expect(find.text('vidéo boucle'), findsOneWidget);
      expect(find.textContaining('LRCLIB'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }

  shellTest('le bouton masque la vidéo, puis la rend', (t) async {
    await _mount(t, const LyricsScreen());
    final toggle = find.byKey(const Key('lyrics-canvas-toggle'));
    await t.tap(toggle);
    await _settle(t);
    expect(find.text('vidéo boucle'), findsNothing);
    await t.tap(toggle);
    await _settle(t);
    expect(find.text('vidéo boucle'), findsOneWidget);
  });

  shellTest('morceau sans vidéo : ni vidéo ni bouton', (t) async {
    final container = await _mount(t, const LyricsScreen());
    await container.read(playerControllerProvider.notifier).next();
    await _settle(t);
    expect(find.byKey(const Key('lyrics-canvas')), findsNothing);
    expect(find.byKey(const Key('lyrics-canvas-toggle')), findsNothing);
  });

  testWidgets('morceau téléchargé : la copie locale, pas le réseau', (t) async {
    final dir = Directory.systemTemp.createTempSync('canvas');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/videos/AAA.mp4').createSync(recursive: true);
    final videos = OfflineVideos(dir, http.Client(), find: (_) async => null);
    await _mount(t, const LyricsScreen(), videos: videos);
    expect(find.text('vidéo ${videos.pathOf('AAA')}'), findsWidgets);
    expect(find.text('vidéo boucle'), findsNothing);
  });
}
