// Mouvements des paroles : mêmes à 60 et à 240 images par seconde, sans
// tremblement quand le lecteur donne sa position en retard.
import 'package:anymusic/features/lyrics/lyrics_motion.dart';
import 'package:anymusic/shared/widgets/am_frame_clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('horloge : avance sans reculer malgré des positions décalées', () {
    final clock = LyricClock()..sync(10, playing: true);
    var last = clock.time;
    for (var i = 1; i <= 2400; i++) {
      // Toutes les 200 ms, une position en avance ou en retard de 60 ms.
      if (i % 48 == 0) {
        clock.sync(10 + i / 240 + (i % 96 == 0 ? 0.06 : -0.06), playing: true);
      }
      clock.advance(1 / 240);
      expect(clock.time, greaterThan(last));
      expect(clock.time - last, lessThan(2 / 240));
      last = clock.time;
    }
    expect(clock.time, closeTo(20, 0.07));
  });

  test('horloge : un saut est suivi aussitôt, la pause l arrête', () {
    final clock = LyricClock()
      ..sync(10, playing: true)
      ..sync(80, playing: true);
    expect(clock.time, 80);
    clock
      ..sync(81, playing: false)
      ..advance(1);
    expect(clock.time, 81);
  });

  test('ressort : même course quelle que soit la cadence, puis repos', () {
    Spring run(int hz) {
      final s = Spring(speed: 10, damping: 0.7, value: 100)..target = 0;
      for (var i = 0; i < hz ~/ 4; i++) {
        s.step(1 / hz);
      }
      return s;
    }

    expect(run(240).value, closeTo(run(60).value, 0.01));
    final s = run(240);
    for (var i = 0; i < 1200; i++) {
      s.step(1 / 240);
    }
    expect(s.atRest, isTrue);
    expect(s.value, 0);
  });

  test('élan d une lettre : rien avant, sommet, puis repos', () {
    expect(letterPop(-0.1), 0);
    expect(letterPop(0.09), inInclusiveRange(0.7, 1.1));
    expect(letterPop(2), 0);
  });

  group('cadence', () {
    const hz240 = Duration(microseconds: 4167);
    FramePacer fed(int uiMicros, {int frames = 600}) {
      final p = FramePacer();
      for (var i = 0; i < frames; i++) {
        p.report(
          ui: Duration(microseconds: uiMicros),
          raster: const Duration(microseconds: 500),
          interval: hz240,
        );
      }
      return p;
    }

    test('images légères : toutes celles de l écran', () {
      expect(fed(800).stride, 1);
    });

    test('images lourdes : en saute, pour laisser passer les clics', () {
      expect(fed(3500).stride, 2);
      expect(fed(9000).stride, greaterThanOrEqualTo(4));
    });

    test('revient à pleine cadence quand la charge retombe', () {
      final p = fed(9000);
      for (var i = 0; i < 600; i++) {
        p.report(
          ui: const Duration(microseconds: 500),
          raster: const Duration(microseconds: 500),
          interval: hz240,
        );
      }
      expect(p.stride, 1);
    });
  });
}
