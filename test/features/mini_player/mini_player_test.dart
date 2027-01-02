// Mini-lecteur flottant : la fenêtre réduite devient une pastille, ses
// boutons commandent la musique, un double-clic rend la grande fenêtre.
import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/lyrics/lyrics_timing.dart';
import 'package:anymusic/features/mini_player/floating_mini_player.dart';
import 'package:anymusic/features/mini_player/mini_lyric_line.dart';
import 'package:anymusic/features/mini_player/mini_player_controller.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../player/fake_playback_engine.dart';

const _song = Song(
  id: 'a',
  title: 'B.M.S',
  artists: ['Rambo'],
  durationSeconds: 200,
);
const _lyrics = SongLyrics(
  synced: true,
  lines: [
    LyricLine(start: Duration.zero, text: 'un deux trois'),
    LyricLine(start: Duration(seconds: 4), text: 'quatre'),
  ],
);

class _NoPlaylists extends PlaylistsNotifier {
  @override
  PlaylistsState build() => const PlaylistsState();
}

void main() {
  late FakePlaybackEngine engine;
  late ProviderContainer box;
  late List<MethodCall> calls;

  MiniPlayerState mini() => box.read(miniPlayerProvider);

  Future<void> start(WidgetTester t, {SongLyrics? lyrics = _lyrics}) async {
    SharedPreferences.setMockInitialValues({});
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1200, 780);
    addTearDown(t.view.reset);
    calls = [];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(MiniPlayer.channel, (call) async {
      calls.add(call);
      return call.method == 'show' ? true : null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel('anymusic/window'),
      (_) async => {'left': 0, 'top': 0, 'right': 1920, 'bottom': 1040},
    );
    engine = FakePlaybackEngine();
    box = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine),
        streamResolverProvider.overrideWithValue(
          FakeStreamResolver.resolving(kFakeStream),
        ),
        currentSongLyricsProvider.overrideWith((_) async => lyrics),
        amDesktopModeProvider.overrideWithValue(true),
        playlistsControllerProvider.overrideWith(_NoPlaylists.new),
      ],
    );
    addTearDown(box.dispose);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: box,
        child: MaterialApp(
          theme: buildAnymusicTheme(AnymusicAppearance.values.first),
          builder: (_, child) => MiniPlayerHost(child: child!),
          home: const Scaffold(body: Text('grande fenêtre')),
        ),
      ),
    );
  }

  Future<void> play(WidgetTester t) async {
    await box.read(playerControllerProvider.notifier).setQueue(const [_song]);
    engine
      ..emitDuration(const Duration(seconds: 200))
      ..emitProcessingState(PlaybackProcessingState.ready)
      ..emitPlaying(true);
    await t.pump();
  }

  Future<void> minimize(WidgetTester t) async {
    final sent = t.binding.defaultBinaryMessenger.handlePlatformMessage(
      MiniPlayer.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('minimized'),
      ),
      (_) {},
    );
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await sent;
  }

  List<Object?> lastShow() =>
      calls.lastWhere((c) => c.method == 'show').arguments as List<Object?>;

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('réduire ouvre la pastille, agrandie par les paroles', (t) async {
    await start(t);
    await play(t);
    await minimize(t);

    expect(mini().open, isTrue);
    // En haut à droite, à 20 px des bords.
    expect(lastShow(), [1580, 20, 320, 84]);
    expect(find.text('B.M.S'), findsOneWidget);
    expect(find.byType(MiniLyricLine), findsOneWidget);
    expect(find.text('grande fenêtre'), findsNothing);
    expect(t.takeException(), isNull);
    await end(t);
  });

  testWidgets('sans paroles minutées, la pastille reste basse', (t) async {
    await start(t, lyrics: null);
    await play(t);
    await minimize(t);

    expect(lastShow().last, 52);
    expect(find.byType(MiniLyricLine), findsNothing);
    await end(t);
  });

  testWidgets('sans morceau, ou réglage coupé, rien ne s\'ouvre', (t) async {
    await start(t);
    await minimize(t);
    expect(mini().open, isFalse);

    await play(t);
    await box.read(miniPlayerProvider.notifier).setAuto(false);
    await minimize(t);
    expect(mini().open, isFalse);
    expect(calls, isEmpty);
    await end(t);
  });

  testWidgets('lecture/pause agit, le double-clic rend la fenêtre', (t) async {
    await start(t);
    await play(t);
    await minimize(t);

    await t.tap(find.byKey(const Key('mini-play-pause')));
    await t.pump();
    engine.emitPlaying(false);
    await t.pump();
    expect(box.read(playerControllerProvider).status, PlayerStatus.paused);

    final surface = t.getTopLeft(find.byKey(const Key('mini-player-surface')));
    await t.tapAt(surface + const Offset(60, 20));
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(surface + const Offset(60, 20));
    await t.pump(const Duration(milliseconds: 400));

    expect(mini().open, isFalse);
    expect([
      for (final c in calls.skipWhile((c) => c.method == 'show')) c.method,
    ], containsAllInOrder(['hide', 'close']));
    expect(calls.last.arguments, isFalse);
    expect(find.text('grande fenêtre'), findsOneWidget);
    await end(t);
  });

  testWidgets('la lumière avance avec la voix', (t) async {
    final items = buildTimedLyrics(_lyrics);
    final line = MiniLyricPainterState()
      ..configure(const TextStyle(fontSize: 13), reduced: false);
    double at(int ms) {
      line.update(items.first, Duration(milliseconds: ms), 0.016);
      return line.sung;
    }

    expect(at(0), 0);
    final middle = at(800);
    expect(middle, greaterThan(0));
    expect(at(1200), greaterThan(middle));
    line.dispose();
  });
}
