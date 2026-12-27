/// Horloge à la cadence de l'écran (240 images par seconde à 240 Hz), pour
/// les animations assez légères pour la tenir : les paroles.
///
/// [AmPulse] reste l'horloge des décors. Celle-ci suit l'écran, mais se
/// surveille : le temps passé à préparer chaque image est mesuré, et si les
/// images prennent trop de place, elle en saute une sur deux, sur trois… Les
/// clics gardent ainsi toujours leur part du fil principal, et une machine
/// lente reçoit une cadence régulière plutôt que des à-coups.
library;

import 'dart:async';
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:anymusic/shared/widgets/am_pulse.dart' show AmPulseCallback;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

class AmFrameClock {
  AmFrameClock._();

  static final AmFrameClock instance = AmFrameClock._();

  static const double _maxStep = 0.1;

  final List<AmPulseCallback> _listeners = [];
  final FramePacer _pacer = FramePacer();
  int? _frame;
  Timer? _skip;
  Duration? _last;

  bool get isRunning => _listeners.isNotEmpty;

  void add(AmPulseCallback listener) {
    if (_listeners.contains(listener)) return;
    _listeners.add(listener);
    if (_listeners.length > 1) return;
    _last = null;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _request();
  }

  void remove(AmPulseCallback listener) {
    if (!_listeners.remove(listener) || _listeners.isNotEmpty) return;
    final frame = _frame;
    if (frame != null) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(frame);
    }
    _frame = null;
    _skip?.cancel();
    _skip = null;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
  }

  void _request() {
    _frame = SchedulerBinding.instance.scheduleFrameCallback(_tick);
  }

  void _tick(Duration stamp) {
    _frame = null;
    final last = _last;
    _last = stamp;
    final dt = last == null
        ? 0.0
        : ((stamp - last).inMicroseconds / 1e6).clamp(0.0, _maxStep);
    for (final listener in List.of(_listeners)) {
      if (_listeners.contains(listener)) listener(dt);
    }
    if (_listeners.isEmpty || _frame != null || (_skip?.isActive ?? false)) {
      return;
    }
    final stride = _pacer.stride;
    if (stride == 1) return _request();
    // Attente un peu plus courte que les images sautées : la demande part
    // avant le rafraîchissement visé.
    _skip = Timer(_interval * (stride - 1.5), _request);
  }

  static Duration get _interval {
    final displays = PlatformDispatcher.instance.displays;
    final hz = displays.isEmpty ? 60.0 : displays.first.refreshRate;
    return Duration(microseconds: 1000000 ~/ (hz < 30 ? 60 : hz));
  }

  void _onTimings(List<FrameTiming> timings) {
    final interval = _interval;
    for (final t in timings) {
      _pacer.report(
        ui: Duration(
          microseconds:
              t.timestampInMicroseconds(FramePhase.buildFinish) -
              t.timestampInMicroseconds(FramePhase.buildStart),
        ),
        raster: t.rasterDuration,
        interval: interval,
      );
    }
  }
}

/// Choisit une image sur combien dessiner, d'après leur coût mesuré.
@visibleForTesting
class FramePacer {
  /// Part de l'intervalle laissée au fil principal, et à la carte graphique.
  static const double _uiShare = 0.5;
  static const double _rasterShare = 0.85;
  static const int _maxStride = 8;

  double _load = 0;
  int _stride = 1;

  int get stride => _stride;

  void report({
    required Duration ui,
    required Duration raster,
    required Duration interval,
  }) {
    final us = interval.inMicroseconds;
    final a = ui.inMicroseconds / (us * _uiShare);
    final b = raster.inMicroseconds / (us * _rasterShare);
    // Moyenne lente : une image lourde isolée ne change pas la cadence.
    _load += ((a > b ? a : b) - _load) * 0.04;
    if (_load > _stride) {
      _stride = (_stride + 1).clamp(1, _maxStride);
      _load = _load.clamp(0, _stride - 0.3);
    } else if (_stride > 1 && _load < (_stride - 1) * 0.75) {
      _stride--;
    }
  }
}
