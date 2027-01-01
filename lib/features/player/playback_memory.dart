/// Volume et vitesse retrouvés d'une ouverture de l'app à l'autre.
library;

import 'dart:async';

import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _volumeKey = 'player_volume';
const String _rateKey = 'player_rate';

/// Applique les valeurs enregistrées, puis enregistre chaque changement.
void rememberPlayback(ProviderContainer container, SharedPreferences prefs) {
  final player = container.read(playerControllerProvider.notifier);
  if (prefs.getDouble(_volumeKey) case final volume?) {
    unawaited(player.setVolume(volume));
  }
  if (prefs.getDouble(_rateKey) case final rate?) {
    unawaited(player.setRate(rate));
  }
  // Un curseur glissé n'est écrit qu'une fois posé.
  Timer? save;
  container.listen(playerControllerProvider.select((s) => (s.volume, s.rate)), (
    _,
    next,
  ) {
    // En télécommande, ce sont les réglages de l'autre appareil.
    if (container.read(playerControllerProvider).remote != null) return;
    save?.cancel();
    save = Timer(const Duration(milliseconds: 400), () {
      unawaited(prefs.setDouble(_volumeKey, next.$1));
      unawaited(prefs.setDouble(_rateKey, next.$2));
    });
  });
}
