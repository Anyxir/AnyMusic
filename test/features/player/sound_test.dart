// Tonalité, réverbération et égaliseur : calculs, mémoire et commandes.
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/data/audio/mpv_sound.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/models/sound_settings.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/playback_options.dart';
import 'package:anymusic/features/player/sound_controller.dart';
import 'package:flutter/material.dart';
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

  void build() {
    engine = FakePlaybackEngine();
    box = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine),
        streamResolverProvider.overrideWithValue(
          FakeStreamResolver.resolving(kFakeStream),
        ),
      ],
    );
    addTearDown(box.dispose);
  }

  SoundState sound() => box.read(soundProvider);
  SoundController control() => box.read(soundProvider.notifier);
  PlayerNotifier player() => box.read(playerControllerProvider.notifier);

  group('chaîne mpv', () {
    test('rien de réglé, ou vitesse seule : aucun filtre', () {
      expect(mpvSoundOf(const SoundSettings()).filters, isEmpty);
      final fast = mpvSoundOf(const SoundSettings(rate: 1.5));
      expect((fast.keepPitch, fast.speed, fast.filters), (true, 1.5, ''));
    });

    test('une octave plus haut garde le tempo', () {
      final up = mpvSoundOf(const SoundSettings(pitch: 12));
      expect(up.keepPitch, isFalse);
      expect(up.speed, closeTo(2, 1e-9));
      expect(up.filters, 'scaletempo:scale=0.500000');
    });

    test('vinyle : la vitesse suffit, sans étirement', () {
      final vinyl = mpvSoundOf(const SoundSettings(rate: 1.25, linked: true));
      expect(vinyl.keepPitch, isFalse);
      expect(vinyl.speed, closeTo(1.25, 1e-9));
      expect(vinyl.filters, isEmpty);
    });

    test('égaliseur : bandes non nulles, volume baissé du plus haut gain', () {
      final gains = [...SoundSettings.flat]
        ..[0] = 6
        ..[5] = -3;
      final eq = mpvSoundOf(SoundSettings(eqOn: true, gains: gains));
      expect('equalizer='.allMatches(eq.filters), hasLength(2));
      expect(eq.filters, contains('f=32:t=q:w=1.4:g=6'));
      // Volume cubique : 0,794³ vaut −6 dB.
      expect(eq.volume, closeTo(0.794, 0.001));
      expect(mpvSoundOf(SoundSettings(gains: gains)).filters, isEmpty);
    });
  });

  test('réglages illisibles : remplacés sans erreur', () {
    final read = SoundSettings.fromJson({
      'rate': 99,
      'pitch': 'x',
      'gains': [1, 2],
    });
    expect((read.rate, read.pitch, read.gains), (2, 0, SoundSettings.flat));
  });

  testWidgets('lié, la tonalité entraîne la vitesse et inversement', (t) async {
    build();
    control().setLinked(true);
    control().setPitch(12);
    await t.pump(const Duration(milliseconds: 200));
    expect(box.read(playerControllerProvider).rate, 2);
    expect(engine.sounds.last.heardPitch, closeTo(12, 1e-9));
    await player().setRate(1);
    await t.pump(const Duration(milliseconds: 200));
    expect(sound().current.heardPitch, 0);
  });

  testWidgets('un titre garde ses réglages, les autres non', (t) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    build();
    control().restore(prefs);
    await player().setQueue(_songs);
    await t.pump();
    control()
      ..setSavedForSong(true)
      ..setPitch(-3);
    await player().next();
    await t.pump();
    expect((sound().current.pitch, sound().savedForSong), (0, false));
    await t.pump(const Duration(seconds: 1));

    build();
    control().restore(prefs);
    await player().setQueue(_songs);
    await t.pump();
    expect((sound().current.pitch, sound().savedForSong), (-3, true));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('sans garder, le titre suivant repart à la normale', (t) async {
    build();
    await player().setQueue(_songs);
    await t.pump();
    control()
      ..setKeep(false)
      ..set(sound().current.copyWith(rate: 1.5, reverbOn: true, eqOn: true));
    await player().next();
    await t.pump(const Duration(seconds: 1));
    final now = sound().current;
    expect((now.rate, now.reverbOn, now.eqOn), (1, false, true));
    expect(box.read(playerControllerProvider).rate, 1);
  });

  testWidgets('préréglages : même nom remplacé, douze au plus', (t) async {
    build();
    control()
      ..setBand(0, 4)
      ..savePreset('Moi')
      ..setBand(0, 6)
      ..savePreset('moi ');
    expect(sound().presets.single.gains.first, 6);
    for (var i = 0; i < 20; i++) {
      control().savePreset('P$i');
    }
    expect(sound().presets, hasLength(SoundController.maxPresets));
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('la fenêtre règle le son au doigt, sur petit écran', (t) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    build();
    await player().setQueue(_songs);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: box,
        child: MaterialApp(
          theme: buildAnymusicTheme(AnymusicAppearance.values.first),
          home: const Scaffold(body: Center(child: PlaybackOptionsButton())),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('playback-options')));
    await t.pumpAndSettle();
    final reverb = find.byKey(const Key('sound-reverb'));
    await t.ensureVisible(reverb);
    await t.pumpAndSettle();
    await t.tap(reverb);
    await t.pumpAndSettle();
    expect(sound().current.reverbOn, isTrue);
    await t.tap(find.byKey(const Key('playback-tab-1')));
    await t.pumpAndSettle();
    // Glissé vertical : la bande bouge, la page ne défile pas.
    await t.drag(find.byKey(const Key('eq-band-2')), const Offset(0, -60));
    await t.pumpAndSettle();
    expect(sound().current.gains[2], greaterThan(2));
    expect(sound().current.eqOn, isTrue);
    await t.ensureVisible(find.byKey(const Key('eq-save')));
    await t.enterText(find.byKey(const Key('eq-name')), 'Voiture');
    await t.tap(find.byKey(const Key('eq-save')));
    await t.pumpAndSettle();
    expect(sound().presets.single.name, 'Voiture');
    expect(t.takeException(), isNull);
  });
}
