/// Intensité d'un morceau au fil du temps : basses et aigus, de 0 à 1.
library;

import 'dart:math' as math;

/// Se remplit par morceaux de son brut (16 bits, mono, [sampleRate]) pendant
/// que l'écran la lit.
class SoundLevels {
  static const sampleRate = 11025;

  /// Échantillons par mesure : environ 43 mesures par seconde.
  static const _window = 256;

  final _bass = _Band();
  final _treble = _Band();
  double _low = 0;
  double _mid = 0;
  int _count = 0;
  double _bassSum = 0;
  double _trebleSum = 0;

  /// Secondes déjà mesurées.
  double get seconds => _bass.values.length * _window / sampleRate;

  /// Force des basses (grosse caisse, basse) à [seconds].
  double bassAt(double seconds) => _bass.at(seconds * sampleRate / _window);

  /// Force du reste (voix, cymbales) à [seconds].
  double trebleAt(double seconds) => _treble.at(seconds * sampleRate / _window);

  void add(Iterable<int> samples) {
    for (final sample in samples) {
      final value = sample / 32768;
      // Passe-bas simple, coupure vers 150 Hz.
      _low += (value - _low) * 0.082;
      // Aigus : ce qui dépasse 600 Hz environ, sans la grosse caisse.
      _mid += (value - _mid) * 0.29;
      final high = value - _mid;
      _bassSum += _low * _low;
      _trebleSum += high * high;
      if (++_count < _window) continue;
      _bass.push(math.sqrt(_bassSum / _window));
      _treble.push(math.sqrt(_trebleSum / _window));
      _count = 0;
      _bassSum = 0;
      _trebleSum = 0;
    }
  }
}

/// Une bande : chaque mesure ressort d'autant plus qu'elle dépasse la seconde
/// qui la précède, pour que le rythme se voie même dans un morceau très fort.
class _Band {
  final values = <double>[];
  double _peak = 0.02;
  double _average = 0;

  void push(double raw) {
    _peak = math.max(_peak * 0.9997, raw);
    final hit = ((raw - _average) / (_average * 0.7 + 0.004)).clamp(0.0, 1.0);
    _average += (raw - _average) * 0.035;
    final level = raw / _peak * (0.3 + 0.7 * hit);
    // Montée immédiate, retombée douce.
    final previous = values.isEmpty ? 0.0 : values.last;
    values.add(math.max(level, previous * 0.87));
  }

  double at(double index) {
    if (index < 0 || values.isEmpty) return 0;
    final i = index.floor();
    if (i + 1 >= values.length) return 0;
    return values[i] + (values[i + 1] - values[i]) * (index - i);
  }
}
