// Preuve d'écoute réelle MP4/AAC sur Windows (C4, spec §8.3) :
//
// 1. résolution réelle `GET /songs/WQhKX4KX` via `ListenFreeStreamResolver`
//    (1 seule requête catalogue) → `MediaStream` au conteneur `mp4` ;
// 2. montage du flux sur un vrai `AudioPlayer` (`setUrl`) qui atteint `ready`,
//    sans erreur ;
// 3. lecture réelle : après >= 3 s, la position doit avoir progressé (> 1 s) ;
// 4. `pause()` fige la position (2 mesures stables), la reprise la fait
//    repartir ;
// 5. `seek(30 s)` atterrit à +/- 5 s de la cible ;
// 6. aucune panne à aucun moment : ni `PlayerException` sur `errorStream`,
//    ni exception d'opération, et le lecteur atteint puis reste dans un état
//    jouable (`ready`). `just_audio` 0.10.6 n'expose pas d'état
//    `ProcessingState.failed` : ces trois canaux sont la manifestation réelle
//    d'une panne sur cette version (vérifiés dans le package installé).
//
// Exécution (seule autorisée à émettre des requêtes réelles — C2, sobriété :
// exactement 1 requête catalogue + le flux CDN) :
//
//   flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_proof_test.dart
//
// Sans le drapeau, le test est déclaré `skip` avec sa raison explicite —
// jamais « réussi » à vide (spec §10, même discipline que test/live/).
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/repositories/stream_resolver_impl.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';

/// Porte partagée avec la garde hors-ligne
/// `test/player/just_audio_gating_test.dart` : sans
/// `--dart-define=LIVE_TESTS=true`, la preuve est déclarée `skip`.
const bool kLiveTestsEnabled = bool.fromEnvironment('LIVE_TESTS');

/// Motif de skip affiché par le runner sans le drapeau.
const String kLiveTestsSkipReason =
    'LIVE_TESTS absent: preuve reseau non executee (spec §10)';

/// Morceau de l'audit (§3.1/§4) : Skyfall d'Adele, 5 bitrates mp4/aac.
const Song kProofSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test(
    'preuve C4: lecture mp4/aac reelle sur windows',
    () async {
      // -- 1. Résolution réelle (1 requête catalogue, repli borné interne) --
      final httpClient = http.Client();
      addTearDown(httpClient.close);
      final resolver = ListenFreeStreamResolver(
        ListenFreeApiClient(client: httpClient),
      );

      final resolved = await resolver.resolve(kProofSong);
      final stream = switch (resolved) {
        Ok(:final value) => value,
        Err(:final failure) =>
          fail('resolution reelle en echec: ${failure.code}'),
      };
      expect(
        stream.container,
        'mp4',
        reason: 'le flux résolu doit être un conteneur mp4 (audit §4)',
      );
      expect(stream.url, startsWith('https://'));
      // ignore: avoid_print
      print(
        '[preuve] flux résolu: ${stream.qualityLabel} '
        '(${stream.bitrateKbps ?? '?'} kbps déclarés, conteneur ${stream.container})',
      );

      // -- 2. Montage sur un vrai AudioPlayer, sans jamais de panne --
      final player = AudioPlayer();
      addTearDown(player.dispose);
      // Canal réel de panne de just_audio 0.10.6 (pas d'état failed).
      final playerErrors = <PlayerException>[];
      final errorSubscription = player.errorStream.listen((error) {
        playerErrors.add(error);
        // ignore: avoid_print
        print('[preuve] PlayerException: code=${error.code} '
            'message=${error.message}');
      });
      addTearDown(errorSubscription.cancel);
      Object? playbackError;

      await player.setUrl(stream.url);
      expect(
        playerErrors,
        isEmpty,
        reason: 'setUrl ne doit émettre aucune PlayerException',
      );
      expect(
        player.processingState,
        ProcessingState.ready,
        reason: 'le flux doit être monté et prêt (ready), sans panne',
      );
      final observedDuration = player.duration;
      // ignore: avoid_print
      print(
        '[preuve] durée lue par le moteur: '
        '${observedDuration?.inSeconds ?? 'inconnue'} s',
      );

      // -- 3. Lecture réelle : la position doit progresser --
      // Journalisation en direct de chaque état et de chaque erreur : la
      // sortie est la preuve, quel que soit le verdict.
      final stateSubscription = player.playerStateStream.listen((state) {
        // ignore: avoid_print
        print(
          '[preuve] PlayerState: playing=${state.playing}, '
          'processing=${state.processingState}',
        );
      });
      addTearDown(stateSubscription.cancel);

      // `play()` se termine au pause/fin : jamais awaité ici, seulement
      // capturé pour transformer une erreur de lecture en échec explicite.
      final firstPlay = player.play().catchError((Object e) {
        playbackError = e;
        // ignore: avoid_print
        print('[preuve] exception de play(): $e');
      });

      // Trajectoire observée sur 12 s (1 mesure/s) : la source est réseau,
      // le moteur peut bufferer, mais l'horloge doit réellement avancer et
      // le lecteur doit rester en lecture. Chaque mesure est imprimée : la
      // sortie EST la preuve, quel que soit le verdict.
      for (var i = 1; i <= 12; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        // ignore: avoid_print
        print(
          '[preuve] t+${i}s: position=${player.position}, '
          'playing=${player.playing}, processing=${player.processingState}',
        );
      }
      final positionAfterPlay = player.position;
      expect(
        player.playing,
        isTrue,
        reason:
            'après 12 s d\'observation, le lecteur doit encore être en lecture '
            '(jamais redescendu ni réinitialisé)',
      );
      expect(
        positionAfterPlay > const Duration(seconds: 1),
        isTrue,
        reason:
            "après >= 3 s de lecture réelle, la position doit avoir progressé "
            "(> 1 s), pas seulement la source posée",
      );

      // -- 4. pause() fige la position, la reprise la fait repartir --
      await player.pause();
      await firstPlay;
      final pausedPosition = player.position;
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      final pausedPositionLater = player.position;
      // ignore: avoid_print
      print(
        '[preuve] pause: $pausedPosition puis $pausedPositionLater '
        '(stable attendu)',
      );
      expect(
        (pausedPositionLater - pausedPosition).abs() < const Duration(seconds: 1),
        isTrue,
        reason: 'en pause, la position doit rester stable sur deux mesures',
      );

      final secondPlay = player.play().catchError((Object e) {
        playbackError = e;
      });
      final resumeFrom = player.position;
      await Future<void>.delayed(const Duration(seconds: 2));
      final resumedTo = player.position;
      // ignore: avoid_print
      print('[preuve] reprise: $resumeFrom -> $resumedTo');
      expect(
        (resumedTo - resumeFrom) > const Duration(milliseconds: 500),
        isTrue,
        reason: 'après la reprise, la position doit repartir',
      );

      // -- 5. seek(30 s) atterrit à +/- 5 s de la cible --
      await player.seek(const Duration(seconds: 30));
      final positionAfterSeek = player.position;
      // ignore: avoid_print
      print('[preuve] après seek(30 s): $positionAfterSeek');
      expect(
        (positionAfterSeek - const Duration(seconds: 30)).abs() <
            const Duration(seconds: 5),
        isTrue,
        reason: 'seek(30 s) doit atterrir à +/- 5 s de la cible',
      );

      // -- 6. Aucune panne à aucun moment (canaux réels de just_audio) --
      expect(
        playbackError,
        isNull,
        reason: "la lecture n'a levé aucune exception",
      );
      expect(
        playerErrors,
        isEmpty,
        reason: "aucune PlayerException sur errorStream pendant toute l'épreuve",
      );
      expect(
        player.processingState,
        ProcessingState.ready,
        reason: 'le lecteur reste dans un état jouable (jamais de panne)',
      );

      // Arrêt propre : complète les futurs de play() retenus ci-dessus.
      await player.pause();
      await secondPlay;
      // ignore: avoid_print
      print(
        '[preuve] verdict C4: lecture mp4/aac réelle confirmée sur windows',
      );
    },
    timeout: Timeout(const Duration(minutes: 3)),
    skip: kLiveTestsEnabled ? false : kLiveTestsSkipReason,
  );
}
