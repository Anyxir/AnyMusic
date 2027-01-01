/// Minuteur de veille : baisse doucement la musique puis met en pause.
library;

import 'dart:async';

import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Heure courante du minuteur, remplacée dans les tests.
final sleepClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Temps restant, à la seconde ; `null` sans minuteur. La variante « fin du
/// titre » vit dans [PlayerState.stopAtTrackEnd].
final sleepTimerProvider = NotifierProvider<SleepTimer, Duration?>(
  SleepTimer.new,
);

class SleepTimer extends Notifier<Duration?> {
  /// Durée de la baisse du son avant l'arrêt.
  static const Duration fade = Duration(seconds: 15);

  Timer? _tick;
  DateTime? _end;

  PlayerNotifier get _player => ref.read(playerControllerProvider.notifier);

  @override
  Duration? build() {
    ref.onDispose(() => _tick?.cancel());
    return null;
  }

  void start(Duration delay) {
    _player.setStopAtTrackEnd(false);
    _arm(ref.read(sleepClockProvider)().add(delay));
  }

  void extend(Duration by) {
    final end = _end;
    if (end != null) _arm(end.add(by));
  }

  void atTrackEnd() {
    cancel();
    _player.setStopAtTrackEnd(true);
  }

  void cancel() {
    final armed = _end != null;
    _clear();
    _player.setStopAtTrackEnd(false);
    if (armed) _level(1);
  }

  void _clear() {
    _tick?.cancel();
    _end = null;
    state = null;
  }

  void _arm(DateTime end) {
    _end = end;
    _level(1);
    _run();
  }

  void _run() {
    _tick?.cancel();
    final left = _end!.difference(ref.read(sleepClockProvider)());
    if (left <= Duration.zero) {
      // Entre deux titres, la pause serait perdue : elle attend le suivant.
      if (ref.read(playerControllerProvider).status == PlayerStatus.loading) {
        _tick = Timer(const Duration(milliseconds: 500), _run);
      } else {
        unawaited(_finish());
      }
      return;
    }
    state = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    final fading = left < fade;
    if (fading) _level(left.inMilliseconds / fade.inMilliseconds);
    // Hors fondu, réveil pile au changement de seconde affichée.
    final rest = left.inMilliseconds % 1000;
    _tick = Timer(
      Duration(milliseconds: fading ? 200 : (rest == 0 ? 1000 : rest)),
      _run,
    );
  }

  Future<void> _finish() async {
    _clear();
    if (ref.read(playerControllerProvider).status == PlayerStatus.playing) {
      await _player.togglePlayPause();
    }
    // La prochaine lecture repart au volume choisi.
    if (ref.mounted) _level(1);
  }

  /// Part du volume choisi réellement envoyée au moteur.
  void _level(double part) {
    final PlayerState(:volume, :remote) = ref.read(playerControllerProvider);
    // En télécommande, l'arrêt se fait sans fondu : le moteur d'ici est muet.
    if (remote != null) return;
    unawaited(ref.read(playbackEngineProvider).setVolume(volume * part));
  }
}
