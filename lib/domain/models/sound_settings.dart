/// Réglages du son : vitesse, tonalité, réverbération, égaliseur.
library;

import 'dart:math' as math;

/// Fréquences centrales de l'égaliseur, en hertz.
const eqBands = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];

/// Gain maximal d'une bande, en décibels.
const double eqMaxDb = 12;

const double maxPitch = 12;

/// Tonalité d'un disque joué à [rate], en demi-tons.
double pitchOfRate(double rate) => 12 * math.log(rate) / math.ln2;

double rateOfPitch(double pitch) => math.pow(2, pitch / 12).toDouble();

class SoundSettings {
  const SoundSettings({
    this.rate = 1,
    this.pitch = 0,
    this.linked = false,
    this.reverbOn = false,
    this.reverbLevel = 0.4,
    this.eqOn = false,
    this.gains = flat,
  });

  /// Valeurs illisibles ou hors bornes : remplacées, jamais d'exception.
  factory SoundSettings.fromJson(Object? json) {
    if (json is! Map) return const SoundSettings();
    double number(String key, double fallback, double min, double max) =>
        switch (json[key]) {
          final num v when v.isFinite => v.toDouble().clamp(min, max),
          _ => fallback,
        };
    return SoundSettings(
      rate: number('rate', 1, 0.5, 2),
      pitch: number('pitch', 0, -maxPitch, maxPitch),
      linked: json['linked'] == true,
      reverbOn: json['reverbOn'] == true,
      reverbLevel: number('reverbLevel', 0.4, 0.05, 1),
      eqOn: json['eqOn'] == true,
      gains: gainsFromJson(json['gains']),
    );
  }

  static const flat = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

  final double rate;

  /// En demi-tons. Ignorée si [linked] : elle découle alors de [rate].
  final double pitch;

  /// La vitesse entraîne la tonalité, comme sur un vinyle.
  final bool linked;
  final bool reverbOn;
  final double reverbLevel;
  final bool eqOn;

  /// Gain de chaque bande d'[eqBands], en décibels.
  final List<double> gains;

  double get heardPitch => linked ? pitchOfRate(rate) : pitch;

  /// Vrai si autre chose que la vitesse est modifié.
  bool get hasEffect =>
      heardPitch.abs() > 0.01 || reverbOn || (eqOn && gains.any((g) => g != 0));

  SoundSettings copyWith({
    double? rate,
    double? pitch,
    bool? linked,
    bool? reverbOn,
    double? reverbLevel,
    bool? eqOn,
    List<double>? gains,
  }) => SoundSettings(
    rate: rate ?? this.rate,
    pitch: pitch ?? this.pitch,
    linked: linked ?? this.linked,
    reverbOn: reverbOn ?? this.reverbOn,
    reverbLevel: reverbLevel ?? this.reverbLevel,
    eqOn: eqOn ?? this.eqOn,
    gains: gains ?? this.gains,
  );

  Map<String, Object> toJson() => {
    'rate': rate,
    'pitch': pitch,
    'linked': linked,
    'reverbOn': reverbOn,
    'reverbLevel': reverbLevel,
    'eqOn': eqOn,
    'gains': gains,
  };

  @override
  bool operator ==(Object other) =>
      other is SoundSettings &&
      other.rate == rate &&
      other.pitch == pitch &&
      other.linked == linked &&
      other.reverbOn == reverbOn &&
      other.reverbLevel == reverbLevel &&
      other.eqOn == eqOn &&
      _sameGains(other.gains, gains);

  @override
  int get hashCode => Object.hash(
    rate,
    pitch,
    linked,
    reverbOn,
    reverbLevel,
    eqOn,
    Object.hashAll(gains),
  );
}

List<double> gainsFromJson(Object? json) =>
    json is List && json.length == eqBands.length
    ? [
        for (final g in json)
          g is num && g.isFinite ? g.toDouble().clamp(-eqMaxDb, eqMaxDb) : 0,
      ]
    : SoundSettings.flat;

bool _sameGains(List<double> a, List<double> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
