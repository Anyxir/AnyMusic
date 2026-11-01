// Garde du manifeste Android (spec D6, cause racine du réveil casque) :
// le `PendingIntent` de réveil qu'enregistre androidx (`MediaSessionCompat`)
// n'existe que si le receiver `ACTION_MEDIA_BUTTON` est **unique** dans le
// manifeste fusionné — `MediaButtonReceiver.getMediaButtonReceiverComponent`
// renvoie `null` dès qu'il en trouve plus d'un (« More than one
// BroadcastReceiver … returning null ») et `MediaSessionService` n'a alors
// aucun holder à relancer après mort du processus.
//
// `flutter_media_session` (pont SMTC Windows, jamais monté côté Android)
// injecte un receiver et un service media3 doublons : le manifeste
// applicatif doit les neutraliser (`tools:node="remove"`) pour que le réveil
// AirPods existe. Comme `media_session_wiring_test`, cette garde lit le
// source : le manifeste fusionné dépend d'un build Gradle.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _manifestPath = 'android/app/src/main/AndroidManifest.xml';

/// Composants injectés par `flutter_media_session` mais jamais utilisés sur
/// Android (le port Windows est le seul à les monter).
const String _media3Receiver = 'androidx.media3.session.MediaButtonReceiver';
const String _mediaSessionService =
    'dev.wyrin.flutter_media_session.FlutterMediaSessionService';

void main() {
  final manifest = File(_manifestPath).readAsStringSync();

  /// Les balises `<receiver>` / `<service>` du manifeste applicatif, à
  /// vérifier une par une (ordre d'attributs libre).
  List<String> tagsOf(String tag) => RegExp(
    '<$tag[^>]*>',
    multiLine: true,
  ).allMatches(manifest).map((m) => m.group(0)!).toList();

  test(
    'le manifeste neutralise les composants media3 de flutter_media_session',
    () {
      expect(
        manifest,
        contains('xmlns:tools='),
        reason:
            'sans xmlns:tools, les entrées tools:node="remove" ne mergent pas',
      );

      final media3Receivers = tagsOf('receiver')
          .where((t) => t.contains(_media3Receiver))
          .toList();
      expect(
        media3Receivers,
        hasLength(1),
        reason:
            'le receiver media3 doit être neutralisé (tools:node="remove") : '
            'sans lui, deux receivers MEDIA_BUTTON et aucun PendingIntent',
      );
      expect(
        media3Receivers.single,
        contains('tools:node="remove"'),
        reason: 'le receiver media3 doit être retiré du manifeste fusionné',
      );

      final mediaSessionServices = tagsOf('service')
          .where((t) => t.contains(_mediaSessionService))
          .toList();
      expect(
        mediaSessionServices,
        hasLength(1),
        reason:
            'le service media3 (MediaBrowserService + MEDIA_BUTTON '
            'doublons) doit être neutralisé aussi',
      );
      expect(
        mediaSessionServices.single,
        contains('tools:node="remove"'),
        reason: 'le service media3 doit être retiré du manifeste fusionné',
      );
    },
  );

  test('un seul receiver déclare ACTION_MEDIA_BUTTON (unicité du réveil)', () {
    final mediaButtonActions = RegExp(
      'android\\.intent\\.action\\.MEDIA_BUTTON',
    ).allMatches(manifest).length;
    expect(
      mediaButtonActions,
      1,
      reason:
          'exactement un receiver MEDIA_BUTTON : plus d\'un et androidx '
          'n\'enregistre aucun PendingIntent de réveil (mediaButtonReceiver=null)',
    );
    expect(
      manifest,
      contains('com.ryanheise.audioservice.MediaButtonReceiver'),
      reason:
          'le receiver d\'audio_service (le vrai réveil) doit rester déclaré',
    );
  });

  test('un seul service déclare MediaBrowserService (unicité du service)', () {
    final browserServices = RegExp(
      'android\\.media\\.browse\\.MediaBrowserService',
    ).allMatches(manifest).length;
    expect(
      browserServices,
      1,
      reason:
          'le service MediaBrowserService doit rester unique : '
          'com.ryanheise.audioservice.AudioService',
    );
    expect(
      manifest,
      contains('com.ryanheise.audioservice.AudioService'),
      reason: 'le service audio_service doit rester déclaré',
    );
  });
}
