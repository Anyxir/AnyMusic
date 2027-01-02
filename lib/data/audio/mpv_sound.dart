/// Traduit les réglages du son en propriétés mpv.
library;

import 'dart:math' as math;

import 'package:anymusic/domain/models/sound_settings.dart';

typedef MpvSound = ({
  /// mpv garde la hauteur quand la vitesse change.
  bool keepPitch,
  double speed,

  /// Chaîne de filtres ; vide si aucun.
  String filters,

  /// Part du volume à garder : les bandes montées ne saturent pas.
  double volume,
});

MpvSound mpvSoundOf(SoundSettings sound) {
  final pitch = sound.heardPitch;
  final shifted = pitch.abs() > 0.01;
  // La hauteur change avec la vitesse de défilement ; `scaletempo` rend
  // ensuite le tempo voulu.
  final speed = shifted ? rateOfPitch(pitch) : sound.rate;
  final tempo = sound.rate / speed;
  final bands = [
    if (sound.eqOn)
      for (final (i, gain) in sound.gains.indexed)
        if (gain != 0) 'equalizer=f=${eqBands[i]}:t=q:w=1.4:g=$gain',
  ];
  final boost = sound.eqOn ? sound.gains.fold(0.0, math.max) : 0.0;
  return (
    keepPitch: !shifted,
    speed: speed,
    filters: [
      if (shifted && (tempo - 1).abs() > 0.002)
        'scaletempo:scale=${tempo.toStringAsFixed(6)}',
      // Après `scaletempo`, qui rend du 16 bits : l'égaliseur de notre mpv
      // n'accepte que ses propres formats, et le flottant ne sature pas.
      if (bands.isNotEmpty) ...[
        'format=format=floatp',
        'lavfi=[${bands.join(',')}]',
      ],
    ].join(','),
    // Le volume de mpv est cubique.
    volume: math.pow(10, -boost / 60).toDouble(),
  );
}
