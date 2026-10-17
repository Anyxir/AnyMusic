// Contrôle discriminant C4 (Phase C, spec §8.3, condition C4) :
// même moteur approuvé (`just_audio` 0.10.6 + `just_audio_windows` 0.2.3),
// mais lecture depuis un **fichier local** au lieu du flux CDN distant.
// Si la lecture locale réussit → H1 favorisée (chemin source/transport
// distant en cause) ; si elle échoue à l'identique → H2 favorisée
// (moteur/environnement) → bascule `media_kit` justifiée.
//
// Déroulé (identique à `playback_proof_test.dart`, sauf `setFilePath`) :
//
// 1. résolution réelle `GET /songs/WQhKX4KX` via `ListenFreeStreamResolver`
//    (1 seule requête catalogue) → `MediaStream` au conteneur `mp4` ;
// 2. **un seul** GET complet du flux choisi (sobriété C2 : 2 requêtes au
//    total avec la résolution), écrit dans un fichier de cache stable de
//    `Directory.systemTemp` (`anymusic_controle_c4_cache.mp4`), octets
//    vérifiés (> 0) et taille réelle journalisée — si ce cache est déjà
//    présent et non vide, les étapes 1 et 2 sont sautées : **zéro** requête
//    réseau (ré-exécution après changement de périphérique audio par
//    défaut) ;
// 3. montage du fichier local sur un vrai `AudioPlayer` (`setFilePath`)
//    qui atteint `ready`, sans erreur ;
// 4. lecture réelle : trajectoire 12 s (1 mesure/s) avec position **et**
//    `bufferedPosition` ; à la fin, position > 1 s et lecture active ;
// 5. `pause()` fige la position (2 mesures stables), la reprise la fait
//    repartir ;
// 6. `seek(30 s)` atterrit à +/- 5 s de la cible ;
// 7. aucune panne à aucun moment : ni `PlayerException` sur `errorStream`,
//    ni exception d'opération, `processingState` reste `ready`.
//
// Exécution (seule autorisée à émettre des requêtes réelles — C2, sobriété :
// exactement 1 requête catalogue + 1 GET du flux, ou **0** requête si le
// fichier de cache local existe déjà) :
//
//   flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_local_control_test.dart
//
// Sans le drapeau, le test est déclaré `skip` avec sa raison explicite —
// jamais « réussi » à vide, et **zéro** appel réseau (spec §10).
import 'dart:io';

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/repositories/stream_resolver_impl.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:just_audio/just_audio.dart';

/// Porte partagée avec la garde hors-ligne : sans
/// `--dart-define=LIVE_TESTS=true`, le contrôle est déclaré `skip`.
const bool kLiveTestsEnabled = bool.fromEnvironment('LIVE_TESTS');

/// Motif de skip affiché par le runner sans le drapeau.
const String kLiveTestsSkipReason =
    'LIVE_TESTS absent: controle fichier local non execute (spec §10)';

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
    'controle C4: lecture mp4/aac depuis fichier local sur windows',
    () async {
      // -- 0. Cache local stable : s'il est chaud, zéro requête réseau --
      // Chemin fixe (sans horodatage, concaténation simple : `path` n'est
      // pas une dépendance déclarée) pour permettre de refaire ce contrôle
      // après un changement de périphérique audio par défaut, à coût
      // réseau nul. Le fichier n'est jamais supprimé : c'est le cache.
      final tempFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'anymusic_controle_c4_cache.mp4',
      );
      final cacheExists = await tempFile.exists();
      final cachedByteSize = cacheExists ? await tempFile.length() : 0;

      if (cachedByteSize > 0) {
        // ignore: avoid_print
        print(
          '[controle] cache local: ${tempFile.path} '
          '($cachedByteSize octets) — aucune requête',
        );
      } else {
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
          '[controle] flux résolu: ${stream.qualityLabel} '
          '(${stream.bitrateKbps ?? '?'} kbps déclarés, conteneur ${stream.container})',
        );

        // -- 2. Un seul GET complet du flux, écrit dans le cache local --
        final downloadResponse = await httpClient.get(Uri.parse(stream.url));
        // ignore: avoid_print
        print(
          '[controle] GET flux: HTTP ${downloadResponse.statusCode}, '
          '${downloadResponse.bodyBytes.length} octets',
        );
        expect(
          downloadResponse.statusCode,
          200,
          reason: 'le GET unique du flux doit répondre 200',
        );
        expect(
          downloadResponse.bodyBytes,
          isNotEmpty,
          reason: 'le téléchargement doit rapporter des octets',
        );

        await tempFile.writeAsBytes(downloadResponse.bodyBytes, flush: true);
        final recordedByteSize = await tempFile.length();
        // ignore: avoid_print
        print(
          '[controle] fichier local: ${tempFile.path} '
          '($recordedByteSize octets)',
        );
        expect(
          recordedByteSize,
          downloadResponse.bodyBytes.length,
          reason: 'le fichier local doit contenir tous les octets téléchargés',
        );
      }

      // -- 3. Montage du fichier local sur un vrai AudioPlayer --
      final player = AudioPlayer();
      addTearDown(player.dispose);
      // Canal réel de panne de just_audio 0.10.6 (pas d'état failed).
      final playerErrors = <PlayerException>[];
      final errorSubscription = player.errorStream.listen((error) {
        playerErrors.add(error);
        // ignore: avoid_print
        print('[controle] PlayerException: code=${error.code} '
            'message=${error.message}');
      });
      addTearDown(errorSubscription.cancel);
      Object? playbackError;

      await player.setFilePath(tempFile.path);
      expect(
        playerErrors,
        isEmpty,
        reason: 'setFilePath ne doit émettre aucune PlayerException',
      );
      expect(
        player.processingState,
        ProcessingState.ready,
        reason: 'le fichier local doit être monté et prêt (ready), sans panne',
      );
      final observedDuration = player.duration;
      // ignore: avoid_print
      print(
        '[controle] durée lue par le moteur: '
        '${observedDuration?.inSeconds ?? 'inconnue'} s',
      );

      // -- 4. Lecture réelle : la position doit progresser --
      // Journalisation en direct de chaque état et de chaque erreur : la
      // sortie est la preuve, quel que soit le verdict.
      final stateSubscription = player.playerStateStream.listen((state) {
        // ignore: avoid_print
        print(
          '[controle] PlayerState: playing=${state.playing}, '
          'processing=${state.processingState}',
        );
      });
      addTearDown(stateSubscription.cancel);

      // `play()` se termine au pause/fin : jamais awaité ici, seulement
      // capturé pour transformer une erreur de lecture en échec explicite.
      final firstPlay = player.play().catchError((Object e) {
        playbackError = e;
        // ignore: avoid_print
        print('[controle] exception de play(): $e');
      });

      // Trajectoire observée sur 12 s (1 mesure/s) : source locale, donc
      // pas d'excuse réseau — l'horloge doit réellement avancer et le
      // lecteur doit rester en lecture. Position ET bufferedPosition sont
      // imprimées à chaque mesure.
      for (var i = 1; i <= 12; i++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        // ignore: avoid_print
        print(
          '[controle] t+${i}s: position=${player.position}, '
          'bufferedPosition=${player.bufferedPosition}, '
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

      // -- 5. pause() fige la position, la reprise la fait repartir --
      await player.pause();
      await firstPlay;
      final pausedPosition = player.position;
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      final pausedPositionLater = player.position;
      // ignore: avoid_print
      print(
        '[controle] pause: $pausedPosition puis $pausedPositionLater '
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
      print('[controle] reprise: $resumeFrom -> $resumedTo');
      expect(
        (resumedTo - resumeFrom) > const Duration(milliseconds: 500),
        isTrue,
        reason: 'après la reprise, la position doit repartir',
      );

      // -- 6. seek(30 s) atterrit à +/- 5 s de la cible --
      await player.seek(const Duration(seconds: 30));
      final positionAfterSeek = player.position;
      // ignore: avoid_print
      print('[controle] après seek(30 s): $positionAfterSeek');
      expect(
        (positionAfterSeek - const Duration(seconds: 30)).abs() <
            const Duration(seconds: 5),
        isTrue,
        reason: 'seek(30 s) doit atterrir à +/- 5 s de la cible',
      );

      // -- 7. Aucune panne à aucun moment (canaux réels de just_audio) --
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
        '[controle] verdict C4: lecture fichier local mp4/aac confirmée '
        '— H1 favorisée (chemin distant en cause)',
      );
    },
    timeout: Timeout(const Duration(minutes: 5)),
    skip: kLiveTestsEnabled ? false : kLiveTestsSkipReason,
  );
}
