// Vitesse, volume, minuteur de veille, gestes et raccourcis du lecteur.
import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/utils/fade.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/lyrics/lyrics_motion.dart';
import 'package:anymusic/features/player/discord_presence.dart';
import 'package:anymusic/features/player/playback_memory.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/player_shortcuts.dart';
import 'package:anymusic/features/player/presentation/playback_options.dart';
import 'package:anymusic/features/player/presentation/player_gestures.dart';
import 'package:anymusic/features/player/presentation/volume_control.dart';
import 'package:anymusic/features/player/sleep_timer.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_playback_engine.dart';

const _songs = [
  Song(id: 'a', title: 'A', artists: ['X'], durationSeconds: 200),
  Song(id: 'b', title: 'B', artists: ['X'], durationSeconds: 200),
];

void main() {
  late FakePlaybackEngine engine;
  late ProviderContainer box;

  PlayerState state() => box.read(playerControllerProvider);
  PlayerNotifier player() => box.read(playerControllerProvider.notifier);
  SleepTimer sleep() => box.read(sleepTimerProvider.notifier);

  void build([DateTime Function()? clock]) {
    engine = FakePlaybackEngine();
    box = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine),
        streamResolverProvider.overrideWithValue(
          FakeStreamResolver.resolving(kFakeStream),
        ),
        amDesktopModeProvider.overrideWithValue(true),
        if (clock != null) sleepClockProvider.overrideWithValue(clock),
      ],
    );
    addTearDown(box.dispose);
  }

  Future<void> listen(WidgetTester t) async {
    await player().setQueue(_songs);
    engine
      ..emitDuration(const Duration(seconds: 200))
      ..emitProcessingState(PlaybackProcessingState.ready)
      ..emitPlaying(true);
    await t.pump();
    expect(state().status, PlayerStatus.playing);
  }

  Widget app(Widget child) => UncontrolledProviderScope(
    container: box,
    child: MaterialApp(
      theme: buildAnymusicTheme(AnymusicAppearance.values.first),
      home: Scaffold(body: Center(child: child)),
    ),
  );

  testWidgets('le minuteur baisse le son, met en pause, rend le volume', (
    t,
  ) async {
    build(t.binding.clock.now);
    await listen(t);
    await player().setVolume(0.8);
    sleep().start(const Duration(minutes: 5));
    await t.pump(const Duration(minutes: 1));
    expect(box.read(sleepTimerProvider), const Duration(minutes: 4));
    engine.volumes.clear();
    for (var i = 0; i < 239; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(engine.volumes.last, lessThan(0.1));
    expect(engine.volumes.first, lessThanOrEqualTo(0.8));
    expect(engine.pauseCalls, 0);
    await t.pump(const Duration(seconds: 2));
    expect(engine.pauseCalls, 1);
    expect(engine.volumes.last, 0.8);
    expect(state().volume, 0.8);
    expect(box.read(sleepTimerProvider), isNull);
  });

  testWidgets('prolonger pendant la baisse rend le son ; annuler arrête', (
    t,
  ) async {
    build(t.binding.clock.now);
    await listen(t);
    sleep().start(const Duration(seconds: 10));
    await t.pump(const Duration(seconds: 5));
    expect(engine.volumes.last, lessThan(0.5));
    sleep().extend(const Duration(minutes: 5));
    expect(engine.volumes.last, 1);
    sleep().cancel();
    await t.pump(const Duration(minutes: 10));
    expect(engine.pauseCalls, 0);
  });

  testWidgets('« fin du titre » prépare le suivant sans le lancer', (t) async {
    build();
    await listen(t);
    sleep().atTrackEnd();
    final plays = engine.playCalls;
    engine.emitProcessingState(PlaybackProcessingState.completed);
    await t.pump();
    await t.pump();
    expect(state().song!.id, 'b');
    expect(state().stopAtTrackEnd, isFalse);
    expect(engine.playCalls, plays);
  });

  testWidgets('vitesse et volume survivent au changement de titre', (t) async {
    build();
    await listen(t);
    await player().setRate(9);
    await player().setVolume(0.3);
    await player().next();
    expect((state().rate, state().volume), (2.0, 0.3));
    expect(engine.rates, [2.0]);
  });

  testWidgets('monter le son rétablit un son coupé', (t) async {
    build();
    await listen(t);
    await player().toggleMute();
    await player().setVolume(0.5);
    expect(state().muted, isFalse);
    expect(engine.mutedCalls, [true, false]);
  });

  testWidgets('volume et vitesse sont relus à la réouverture', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    build();
    rememberPlayback(box, prefs);
    await player().setRate(1.25);
    await player().setVolume(0.4);
    await t.pump(const Duration(seconds: 1));
    build();
    rememberPlayback(box, prefs);
    await t.pump(const Duration(seconds: 1));
    expect((state().rate, state().volume), (1.25, 0.4));
  });

  testWidgets('la fenêtre règle la vitesse et le minuteur', (t) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    build(t.binding.clock.now);
    await t.pumpWidget(app(const PlaybackOptionsButton(showTime: true)));
    await t.tap(find.byKey(const Key('playback-options')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('rate-1.25')));
    await t.tap(find.byKey(const Key('playback-tab-2')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sleep-30')));
    await t.pump();
    expect(state().rate, 1.25);
    expect(box.read(sleepTimerProvider), const Duration(minutes: 30));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('29:59'), findsNWidgets(2));
    await t.tap(find.byKey(const Key('sleep-cancel')));
    await t.pump();
    expect(box.read(sleepTimerProvider), isNull);
    await t.tap(find.text('Fermer'));
    await t.pumpAndSettle();
    expect(find.text('1,25×'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('glisser change de titre, deux appuis avancent de 10 s', (
    t,
  ) async {
    build();
    await listen(t);
    await t.pumpWidget(
      app(
        const SwipeToSkip(
          child: DoubleTapSeek(
            child: ColoredBox(
              color: Colors.red,
              child: SizedBox.square(dimension: 200, key: Key('cover')),
            ),
          ),
        ),
      ),
    );
    final cover = find.byKey(const Key('cover'));
    final right = t.getCenter(cover) + const Offset(60, 0);
    await t.tapAt(right);
    await t.pump(const Duration(milliseconds: 80));
    await t.tapAt(right);
    await t.pumpAndSettle();
    expect(engine.seeks, [const Duration(seconds: 10)]);
    await t.drag(cover, const Offset(-30, 0));
    await t.pumpAndSettle();
    expect(state().song!.id, 'a');
    await t.drag(cover, const Offset(-120, 0));
    await t.pumpAndSettle();
    expect(state().song!.id, 'b');
  });

  testWidgets('raccourcis clavier, muets pendant une saisie', (t) async {
    build();
    await listen(t);
    await t.pumpWidget(
      app(const PlayerShortcuts(child: TextField(key: Key('text')))),
    );
    final field = find.byKey(const Key('text'));
    await t.tap(field);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    expect(engine.pauseCalls, 0);

    await t.pumpWidget(
      app(
        const PlayerShortcuts(
          child: Focus(autofocus: true, child: SizedBox.square(dimension: 10)),
        ),
      ),
    );
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    expect(engine.pauseCalls, 1);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(state().volume, closeTo(0.95, 1e-9));
    expect(state().song!.id, 'b');
  });

  testWidgets('volume à zéro : le bouton muet ramène du son', (t) async {
    build();
    await listen(t);
    await player().setVolume(0);
    await t.pumpWidget(app(const VolumeControl(enabled: true, slider: true)));
    await t.tap(find.byKey(const Key('mini-player-mute')));
    await t.pump();
    expect(state().volume, 0.5);

    await t.tap(find.byKey(const Key('mini-player-mute')));
    await t.pump();
    expect(engine.mutedCalls.last, isTrue);
    await t.tap(find.byKey(const Key('mini-player-mute')));
    await t.pump();
    expect(engine.mutedCalls.last, isFalse);
  });

  test('paroles et Discord suivent la vitesse', () {
    final clock = LyricClock()
      ..rate = 2
      ..sync(10, playing: true)
      ..advance(0.1);
    expect(clock.time, closeTo(10.2, 0.01));

    final now = DateTime(2027);
    final times =
        discordActivityOf(
              const PlayerState(
                song: Song(id: 'a', title: 'AA', artists: ['X']),
                status: PlayerStatus.playing,
                position: Duration(seconds: 60),
                duration: Duration(seconds: 200),
                rate: 2,
              ),
              now,
            )!['timestamps']!
            as Map;
    expect(now.millisecondsSinceEpoch - (times['start'] as int), 30000);
    expect((times['end'] as int) - (times['start'] as int), 100000);
  });

  test('le fondu ne dépasse jamais le volume visé', () {
    expect(fadeVolumeAt(from: 0, to: 60, steps: 40, step: 40), 60);
  });

  test('libellé de vitesse', () {
    expect([1.0, 1.25, 1.5, 0.5].map(formatRate), [
      '1×',
      '1,25×',
      '1,5×',
      '0,5×',
    ]);
  });
}
