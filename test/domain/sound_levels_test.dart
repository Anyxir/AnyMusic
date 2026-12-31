/// Mesure du son : le rythme des basses et des aigus se retrouve à l'instant
/// exact, chacun dans sa bande.
library;

import 'dart:math' as math;

import 'package:anymusic/domain/models/sound_levels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('grosse caisse à chaque demi-seconde, cymbale entre deux', () {
    const rate = SoundLevels.sampleRate;
    final levels = SoundLevels()
      ..add([
        for (var i = 0; i < rate * 6; i++)
          () {
            final beat = (i / rate) % 0.5;
            final off = (i / rate + 0.25) % 0.5;
            final kick =
                math.sin(2 * math.pi * 60 * beat) * math.exp(-beat * 18);
            final hat =
                math.sin(2 * math.pi * 4000 * off) * math.exp(-off * 45);
            return ((0.7 * kick + 0.2 * hat) * 32000).round();
          }(),
      ]);

    expect(levels.seconds, closeTo(6, 0.05));
    expect(levels.bassAt(4.03), greaterThan(0.6));
    expect(levels.bassAt(4.45), lessThan(0.2));
    expect(levels.trebleAt(4.28), greaterThan(0.6));
    expect(
      levels.trebleAt(4.28),
      greaterThan(levels.trebleAt(4.2) * 3),
      reason: 'la grosse caisse ne compte pas dans les aigus',
    );
    expect(levels.bassAt(60), 0, reason: 'pas encore mesuré');
    expect(levels.bassAt(-1), 0);
  });
}
