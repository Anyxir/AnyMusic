/// Téléchargements en arrière-plan (Android) : tant qu'il en reste, un
/// service affiché en notification empêche Android de geler l'app.
library;

import 'dart:async';

import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _channel = MethodChannel('anymusic/android');

/// Suit le contrôleur directement, hors des widgets : rien n'y est redessiné
/// quand l'app est en arrière-plan.
void keepDownloadsAlive(ProviderContainer container) {
  ({String text, int? percent})? shown;
  container.listen(downloadsControllerProvider, (_, next) {
    final now = downloadNotice(next);
    if (now == shown) return;
    shown = now;
    unawaited(
      now == null
          ? _send('downloadDone')
          : _send('downloadProgress', {
              'text': now.text,
              'percent': now.percent,
            }),
    );
  });
}

/// Texte et avancement de la notification ; null sans téléchargement.
/// L'avancement va par pas de 5 : Android ignore les mises à jour en rafale.
({String text, int? percent})? downloadNotice(DownloadsState state) {
  final active = [
    for (final song in state.songStates.values)
      if (song.status == SongDownloadStatus.downloading)
        song.progress?.percent ?? 0,
  ];
  final queue = state.queue;
  if (queue != null) {
    final current = queue.currentId == null
        ? 0
        : state.progressOf(queue.currentId!)?.percent ?? 0;
    final percent = (queue.done * 100 + current) ~/ queue.total;
    return (
      text:
          'Titre ${(queue.done + 1).clamp(1, queue.total)} sur ${queue.total}',
      percent: percent.clamp(0, 100) ~/ 5 * 5,
    );
  }
  if (active.isEmpty) return null;
  final percent = active.reduce((a, b) => a + b) ~/ active.length;
  return (
    text: active.length == 1 ? '1 titre' : '${active.length} titres',
    // Taille inconnue ou pas encore commencé : barre sans valeur.
    percent: percent == 0 ? null : percent ~/ 5 * 5,
  );
}

Future<void> _send(String method, [Object? arguments]) async {
  try {
    await _channel.invokeMethod<void>(method, arguments);
  } on PlatformException {
    // Le téléchargement continue, sans garantie en arrière-plan.
  } on MissingPluginException {
    // App réveillée par le casque, sans activité : idem.
  }
}
