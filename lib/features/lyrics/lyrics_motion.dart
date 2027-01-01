/// Mouvements des paroles : horloge lissée, ressorts et vie d'une lettre.
///
/// Rien ici ne dessine. Tout dépend du temps écoulé, jamais du nombre
/// d'images : le mouvement est le même à 60 et à 240 images par seconde.
library;

import 'dart:math' as math;

/// Position de lecture continue. Le lecteur ne la donne que quelques fois par
/// seconde, avec un léger décalage : la suivre telle quelle ferait trembler
/// les mots. Ici le temps avance seul et rattrape l'écart en douceur, sans
/// jamais reculer ; un vrai saut est suivi d'un coup.
class LyricClock {
  static const double _snap = 0.3;
  static const double _maxLead = 1.5;

  double _time = 0;
  double _base = 0;
  double _since = 0;
  bool playing = false;

  /// Vitesse de lecture : secondes de musique par seconde réelle.
  double rate = 1;

  /// Temps affiché, en secondes.
  double get time => _time;

  void sync(double position, {required bool playing}) {
    this.playing = playing;
    _base = position;
    _since = 0;
    if (!playing || (position - _time).abs() > _snap) _time = position;
  }

  void jump(double position) {
    _base = _time = position;
    _since = 0;
  }

  void advance(double dt) {
    if (!playing) return;
    dt *= rate;
    _since += dt;
    // Lecteur muet : jamais plus d'1,5 s de musique d'avance.
    final expected = _base + math.min(_since, _maxLead);
    _time += dt;
    final gap = expected - _time;
    if (gap.abs() > _snap) {
      _time = expected;
    } else {
      _time += gap * (1 - math.exp(-2.5 * dt));
    }
  }
}

/// Ressort amorti, résolu exactement : stable quel que soit le pas.
class Spring {
  Spring({required this.speed, required this.damping, this.value = 0})
    : target = value;

  /// Pulsation (rad/s) et amortissement (moins de 1 : il dépasse puis revient).
  final double speed;
  final double damping;

  double value;
  double target;
  double velocity = 0;

  bool get atRest => value == target && velocity == 0;

  void snap(double to) {
    value = target = to;
    velocity = 0;
  }

  void step(double dt) {
    if (atRest || dt <= 0) return;
    final x = value - target;
    final decay = math.exp(-damping * speed * dt);
    final wd = speed * math.sqrt(1 - damping * damping);
    final c = math.cos(wd * dt), s = math.sin(wd * dt);
    final b = (velocity + damping * speed * x) / wd;
    final nx = decay * (x * c + b * s);
    velocity =
        decay *
        (velocity * c -
            (speed * speed * x + damping * speed * velocity) / wd * s);
    value = target + nx;
    if (nx.abs() < 1e-3 && velocity.abs() < 1e-2) snap(target);
  }
}

/// Élan d'une lettre [since] secondes après son attaque : montée en un
/// souffle, léger rebond sous sa place, puis repos. Sommet proche de 1.
double letterPop(double since) {
  if (since <= 0 || since > 1.6) return 0;
  return 1.5 *
      (1 - math.exp(-since / 0.05)) *
      math.exp(-since / 0.2) *
      math.cos(since * 4.2);
}

/// Passage doux de 0 à 1.
double smooth(double x) {
  final c = x < 0 ? 0.0 : (x > 1 ? 1.0 : x);
  return c * c * (3 - 2 * c);
}

/// Hasard reproductible, de 0 à 1 : une poussière garde sa course d'une
/// image à l'autre sans rien mémoriser.
double scatter(int a, int b, int c) {
  var h = (a * 73856093) ^ (b * 19349663) ^ (c * 83492791);
  h = ((h ^ (h >> 13)) * 1274126177) & 0x7fffffff;
  return ((h ^ (h >> 16)) & 0xffff) / 0xffff;
}
