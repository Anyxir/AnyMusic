/// Timeline animée : couleurs de la pochette, onde en lecture seulement,
/// retour au repos, animations réduites.
library;

import 'dart:async';

import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/lyrics/lyrics_glow.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/music_accent.dart';
import 'package:anymusic/features/player/presentation/music_timeline.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_playback_engine.dart';

const _song = Song(
  id: 'a',
  title: 'Titre',
  artists: ['Artiste'],
  durationSeconds: 200,
  coverUrl: 'https://exemple.test/a.jpg',
);

void main() {
  test('couleurs : le gris est écarté, une seule teinte reste la même', () {
    const red = Color(0xFFB01020);
    final colors = timelineColors(const [Color(0xFF202020), red]);
    expect(colors, hasLength(3));
    for (final c in colors) {
      expect(
        HSLColor.fromColor(c).hue,
        moreOrLessEquals(HSLColor.fromColor(red).hue, epsilon: 2),
      );
    }
    expect(colors.toSet(), hasLength(3), reason: 'trois clartés distinctes');
    expect(timelineColors(const []), isEmpty);
    for (final c in timelineColors(const [Color(0xFF555555)])) {
      expect(HSLColor.fromColor(c).saturation, 0, reason: 'gris reste gris');
    }
  });

  Future<FakePlaybackEngine> open(
    WidgetTester t, {
    bool reduced = false,
    required ValueChanged<Duration> onSeek,
  }) async {
    final engine = FakePlaybackEngine();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          streamResolverProvider.overrideWithValue(
            FakeStreamResolver.resolving(kFakeStream),
          ),
          timelineColorsProvider.overrideWith(
            (ref, url) => const [Colors.red, Colors.orange, Colors.pink],
          ),
        ],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Material(
              child: Center(
                child: SizedBox(
                  width: 300,
                  child: PlayerSeekBar(
                    sliderKey: const Key('barre'),
                    position: const Duration(seconds: 50),
                    duration: const Duration(seconds: 200),
                    enabled: true,
                    onSeek: onSeek,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final c = ProviderScope.containerOf(t.element(find.byType(PlayerSeekBar)));
    unawaited(c.read(playerControllerProvider.notifier).playSong(_song));
    await t.pump();
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    await t.pump();
    await t.pump();
    return engine;
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets("l'onde bouge en lecture et s'arrête en pause", (t) async {
    final engine = await open(t, onSeek: (_) {});
    for (var i = 0; i < 150; i++) {
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(AmPulse.instance.isRunning, isTrue, reason: 'onde en mouvement');
    expect(
      t.binding.transientCallbackCount,
      0,
      reason: 'lecture installée : plus de course à la cadence de l’écran',
    );

    engine.emitPlaying(false);
    await t.pumpAndSettle();
    expect(t.binding.hasScheduledFrame, isFalse, reason: 'repos en pause');
    expect(AmPulse.instance.isRunning, isFalse);
    await close(t);
  });

  testWidgets('animations réduites : aucune image demandée', (t) async {
    await open(t, reduced: true, onSeek: (_) {});
    await t.pumpAndSettle();
    expect(t.binding.hasScheduledFrame, isFalse);
    await close(t);
  });

  testWidgets('glisser : un seul saut, au relâchement', (t) async {
    final seeks = <Duration>[];
    await open(t, onSeek: seeks.add);
    final bar = t.getRect(find.byKey(const Key('barre')));
    final finger = await t.startGesture(bar.centerLeft + const Offset(75, 0));
    await finger.moveBy(const Offset(40, 0));
    await finger.moveTo(bar.centerLeft + const Offset(225, 0));
    await t.pump();
    expect(seeks, isEmpty);
    expect(
      t.widget<MusicTimeline>(find.byType(MusicTimeline)).dragLabel,
      '2:30',
    );
    await finger.up();
    await t.pump();
    expect(seeks, [const Duration(seconds: 150)]);
    await close(t);
  });

  testWidgets('boutons : fondu vers la couleur du morceau, icône lisible', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
          streamResolverProvider.overrideWithValue(
            FakeStreamResolver.resolving(kFakeStream),
          ),
          timelineColorsProvider.overrideWith(
            (ref, url) => timelineColors(const [Color(0xFF1020C0)]),
          ),
        ],
        child: MaterialApp(
          theme: buildAnymusicTheme(AnymusicAppearance.standard),
          home: const MusicAccent(child: SizedBox(key: Key('bouton'))),
        ),
      ),
    );
    final button = t.element(find.byKey(const Key('bouton')));
    Color accent() => Theme.of(button).colorScheme.primary;
    expect(accent(), AppPalette.gold, reason: 'aucun morceau : or');

    final c = ProviderScope.containerOf(button);
    unawaited(c.read(playerControllerProvider.notifier).playSong(_song));
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 450));
    final blue = timelineColors(const [Color(0xFF1020C0)]).first;
    expect(accent(), isNot(anyOf(AppPalette.gold, blue)), reason: 'fondu');
    await t.pump(const Duration(seconds: 1));
    expect(accent(), blue);
    expect(button.amTokens.accentPrimary, blue);
    expect(AnymusicTokens.of(button).goldAccent, blue);
    // Bleu : la teinte la plus sombre à clarté égale (WCAG 1.4.11, 3:1).
    expect(
      (blue.computeLuminance() + 0.05) /
          (button.amTokens.btnPrimaryText.computeLuminance() + 0.05),
      greaterThanOrEqualTo(3),
    );
    await close(t);
  });
}
