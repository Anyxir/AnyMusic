/// Réverbération, absente de notre mpv : l'app l'ajoute elle-même à sa sortie
/// son, avec le même calcul (`native/reverb.h`) sous Windows et Android.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

class PlatformReverb {
  static const _channel = MethodChannel('anymusic/audio');

  /// Sous Android, s'insère dans la sortie son. À créer avant le lecteur :
  /// une fois le son ouvert, certains téléphones refusent.
  PlatformReverb() {
    if (!Platform.isAndroid) return;
    try {
      final library = DynamicLibrary.open('libanymusic_reverb.so');
      final install = library.lookupFunction<Int32 Function(), int Function()>(
        'anymusic_reverb_install',
      );
      if (install() == 1) {
        _setLevel = library
            .lookupFunction<Void Function(Float), void Function(double)>(
              'anymusic_reverb_set',
            );
      }
    } on ArgumentError catch (error) {
      debugPrint('[anymusic][son] réverbération indisponible : $error');
    }
  }

  void Function(double level)? _setLevel;
  bool _ready = false;
  double _level = 0;

  /// Dose la réverbération de [player], de 0 (éteinte) à 1. Faux si elle est
  /// indisponible.
  Future<bool> set(double level, NativePlayer player) async {
    if (level == _level) return true;
    if (_setLevel case final setLevel?) {
      setLevel(level);
      _level = level;
      return true;
    }
    if (!Platform.isWindows) return level == 0;
    try {
      final done = await _channel.invokeMethod<bool>('setReverb', level);
      if (done != true) return level == 0;
      _level = level;
      if (!_ready) {
        _ready = true;
        await player.command(['ao-reload']);
      }
      return true;
    } on PlatformException catch (error) {
      debugPrint('[anymusic][son] réverbération indisponible : $error');
      return level == 0;
    } on MissingPluginException {
      return level == 0;
    }
  }
}
