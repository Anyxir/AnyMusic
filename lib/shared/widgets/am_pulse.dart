/// Horloge commune des animations sans fin : fond vivant, paroles,
/// égaliseur, pochette tournante.
///
/// Un `Ticker` suit l'écran : à 240 Hz, ces animations occupaient tout le
/// fil principal et Windows, qui livre les clics en dernier, n'arrivait plus
/// à les transmettre — l'app semblait gelée. Ici :
/// - une seule cadence, [framesPerSecond], partagée par tous les abonnés
///   (leurs changements tiennent dans la même image) ;
/// - l'image suivante n'est programmée qu'après le dessin de la précédente,
///   avec un répit garanti : une image lente ralentit l'animation, jamais
///   les clics ;
/// - rien ne tourne sans abonné, ni quand la fenêtre est masquée.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart';

/// Appelé à chaque battement avec le temps écoulé depuis le précédent, en
/// secondes (borné : pas de saut après une veille).
typedef AmPulseCallback = void Function(double dt);

class AmPulse {
  AmPulse._();

  static final AmPulse instance = AmPulse._();

  static const int framesPerSecond = 60;
  static const Duration _interval = Duration(
    microseconds: 1000000 ~/ framesPerSecond,
  );

  /// Répit minimal entre la fin d'une image et le battement suivant.
  static const Duration _rest = Duration(milliseconds: 5);
  static const double _maxStep = 0.1;

  final List<AmPulseCallback> _listeners = [];
  final Stopwatch _sinceTick = Stopwatch();
  Timer? _timer;

  /// Change à chaque arrêt : une attente d'image devenue caduque ne relance
  /// pas l'horloge.
  int _run = 0;

  bool get isRunning => _listeners.isNotEmpty;

  void add(AmPulseCallback listener) {
    if (_listeners.contains(listener)) return;
    _listeners.add(listener);
    if (_listeners.length > 1) return;
    _sinceTick
      ..reset()
      ..start();
    _timer = Timer(_interval, _tick);
  }

  void remove(AmPulseCallback listener) {
    if (!_listeners.remove(listener) || _listeners.isNotEmpty) return;
    _run++;
    _timer?.cancel();
    _timer = null;
    _sinceTick.stop();
  }

  Future<void> _tick() async {
    final run = _run;
    final dt = (_sinceTick.elapsedMicroseconds / 1e6).clamp(0.0, _maxStep);
    _sinceTick.reset();
    for (final listener in List.of(_listeners)) {
      if (_listeners.contains(listener)) listener(dt);
    }
    if (run != _run) return;
    await SchedulerBinding.instance.endOfFrame;
    if (run != _run) return;
    final left = _interval - _sinceTick.elapsed;
    _timer = Timer(left > _rest ? left : _rest, _tick);
  }
}
