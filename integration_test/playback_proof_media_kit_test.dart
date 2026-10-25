// Preuve d'écoute MP4/AAC réelle sur Windows avec le **repli documenté**
// `media_kit` (C4, Phase C, spec §8.1/§8.3) :
//
// le moteur approuvé `just_audio` 0.10.6 + `just_audio_windows` 0.2.3 a
// échoué sur le flux distant ET sur le fichier local discriminant (voir
// `docs/phase-c/PLAYBACK_PROOF.md`) ; le commanditaire a autorisé
// l'installation du repli `media_kit` 1.2.6 + `media_kit_libs_audio` 1.0.7
// (libmpv). Ce harnais reprend **exactement les mêmes assertions** que
// `playback_proof_test.dart` / `playback_local_control_test.dart` pour que
// les deux moteurs soient comparables :
//
// 1. résolution réelle `GET /songs/WQhKX4KX` via `ListenFreeStreamResolver`
//    (1 seule requête catalogue) → `MediaStream` au conteneur `mp4`
//    (variante **distant** uniquement) ;
// 2. `MediaKit.ensureInitialized()` puis `Player().open(Media(...))` →
//    `duration` lue ≈ 286 s (± 5 s) — **assertion dure** des deux
//    variantes (une durée hors cible, ex. 30 s, échoue), tous les
//    événements `player.stream.error` enregistrés verbatim ;
// 3. trajectoire 12 s (1 mesure/s) avec `position`, `buffer` (tampon
//    libmpv), `playing`, `state` → à la fin **position > 1 s** (l'assertion
//    exacte que `just_audio` fait échouer) et lecture encore active ;
// 4. `pause()` fige la position (2 mesures ≥ 1,5 s d'écart, delta < 500 ms),
//    la reprise la fait repartir ;
// 5. `seek(30 s)` atterrit à +/- 5 s de la cible ;
// 6. le lecteur est fermé au teardown et **aucun** événement `stream.error`
//    n'a été levé pendant toute l'épreuve (ni à la fermeture).
//
// Deux variantes dans le même fichier :
//   - **distant** : flux CDN réel (1 requête catalogue + le flux CDN) ;
//   - **local** : fichier de cache
//     `%TEMP%\anymusic_controle_c4_cache.mp4` (11 149 065 octets) —
//     **zéro requête réseau**.
//
// Exécution (seule autorisée à émettre des requêtes réelles — C2, sobriété :
// 1 requête catalogue + le flux CDN, quel que soit le nombre de variantes) :
//
//   flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_proof_media_kit_test.dart
//
// Sans le drapeau, les deux tests sont déclarés `skip` avec leur raison
// explicite — jamais « réussi » à vide, et **zéro** appel réseau :
// `MediaKit.ensureInitialized()` (chargement du DLL libmpv) n'est même pas
// invoqué hors du drapeau (spec §10).
import 'dart:io';

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/repositories/stream_resolver_impl.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';

/// Porte partagée avec la garde hors-ligne
/// `test/player/just_audio_gating_test.dart` : sans
/// `--dart-define=LIVE_TESTS=true`, la preuve est déclarée `skip`.
const bool kLiveTestsEnabled = bool.fromEnvironment('LIVE_TESTS');

/// Motif de skip affiché par le runner sans le drapeau.
const String kLiveTestsSkipReason =
    'LIVE_TESTS absent: preuve media_kit non executee (spec §10)';

/// Morceau de l'audit (§3.1/§4) : Skyfall d'Adele, 5 bitrates mp4/aac.
const Song kProofSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

/// Durée attendue lue par le moteur (audit), tolérance +/- 5 s.
const Duration kExpectedDuration = Duration(seconds: 286);

/// Journalisation de la preuve : la sortie console EST l'évidence, quel que
/// soit le verdict (une seule ignore `avoid_print`, centralisée ici).
void _log(String message) {
  // ignore: avoid_print
  print(message);
}

/// Attend que le moteur rapporte une durée `> 0` (borné à [timeout]).
Future<Duration> _waitForDuration(
  Player player, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (player.state.duration == Duration.zero &&
      DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  return player.state.duration;
}

/// Épreuve commune aux deux variantes (distant / local), assertions
/// identiques à celles de la preuve `just_audio` pour comparabilité moteur
/// à moteur — sauf la borne de pause (500 ms, cadrage C4 de ce harnais).
///
/// [label] est le préfixe de journalisation de la variante
/// (`[media_kit][distant]` / `[media_kit][local]`) ; [errors] collecte les
/// événements `player.stream.error` enregistrés verbatim.
Future<void> _exercise({
  required String label,
  required Media media,
  required List<String> errors,
}) async {
  // -- 2. Montage du média sur un vrai Player media_kit --
  final player = Player();
  final errorSubscription = player.stream.error.listen((message) {
    errors.add(message);
    _log('$label stream.error: $message');
  });
  final logSubscription = player.stream.log.listen((log) {
    if (log.level == 'error' || log.level == 'fatal') {
      _log('$label mpv ${log.level} (${log.prefix}): ${log.text}');
    }
  });
  // Fermeture du lecteur au teardown, puis vérification finale : aucun
  // événement d'erreur n'a été levé, même pendant la fermeture.
  addTearDown(() async {
    await player.dispose();
    await errorSubscription.cancel();
    await logSubscription.cancel();
    expect(
      errors,
      isEmpty,
      reason:
          'aucun événement stream.error pendant toute l\'épreuve, '
          'y compris à la fermeture (dispose() au teardown)',
    );
  });

  await player.open(media);
  final observedDuration = await _waitForDuration(player);
  final durationDelta = (observedDuration - kExpectedDuration).abs();
  _log(
    '$label durée lue par le moteur: ${observedDuration.inSeconds} s '
    '(attendu ${kExpectedDuration.inSeconds} s +/- 5 s)',
  );
  if (durationDelta > const Duration(seconds: 5)) {
    _log(
      '$label écart de durée: ${durationDelta.inSeconds} s '
      '(> 5 s) — la cible +/- 5 s n\'est pas satisfaite',
    );
  } else {
    _log('$label durée conforme à la cible +/- 5 s');
  }
  expect(
    observedDuration > Duration.zero,
    isTrue,
    reason: 'le moteur doit rapporter une durée > 0 (montage réussi)',
  );
  // Assertion dure (revue) : la durée lue doit être à +/- 5 s des 286 s du
  // morceau de preuve — les DEUX variantes partagent cette constante
  // (distant : flux résolu du morceau Skyfall ; local : cache Skyfall figé
  // de 11 149 065 octets). Un fichier de 30 s, ou toute durée hors cible,
  // échoue ici même si la lecture « progresse » : le log ci-dessus reste
  // l'évidence, cette assertion porte le verdict.
  expect(
    durationDelta <= const Duration(seconds: 5),
    isTrue,
    reason:
        'la durée lue (${observedDuration.inSeconds} s) doit être à '
        '+/- 5 s de la cible ${kExpectedDuration.inSeconds} s '
        '(morceau de preuve Skyfall, écart ${durationDelta.inMilliseconds} ms)',
  );
  expect(
    errors,
    isEmpty,
    reason: 'open() + montage du média ne doivent lever aucune erreur',
  );

  // -- 3. Lecture réelle : la position doit progresser --
  // Trajectoire observée sur 12 s (1 mesure/s) : chaque mesure est
  // imprimée (position, tampon libmpv, playing, state) — la sortie EST la
  // preuve, quel que soit le verdict.
  for (var i = 1; i <= 12; i++) {
    await Future<void>.delayed(const Duration(seconds: 1));
    final state = player.state;
    _log(
      '$label t+${i}s: position=${state.position}, buffer=${state.buffer}, '
      'playing=${state.playing}, '
      'state={playing: ${state.playing}, buffering: ${state.buffering}, '
      'completed: ${state.completed}, duration: ${state.duration}}',
    );
  }
  final positionAfterPlay = player.state.position;
  expect(
    player.state.playing,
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
  final pausedPosition = player.state.position;
  await Future<void>.delayed(const Duration(milliseconds: 1500));
  final pausedPositionLater = player.state.position;
  _log(
    '$label pause: $pausedPosition puis $pausedPositionLater '
    '(stable attendu)',
  );
  expect(
    (pausedPositionLater - pausedPosition).abs() <
        const Duration(milliseconds: 500),
    isTrue,
    reason: 'en pause, la position doit rester stable (écart < 500 ms)',
  );

  await player.play();
  final resumeFrom = player.state.position;
  await Future<void>.delayed(const Duration(seconds: 2));
  final resumedTo = player.state.position;
  _log('$label reprise: $resumeFrom -> $resumedTo');
  expect(
    (resumedTo - resumeFrom) > const Duration(milliseconds: 500),
    isTrue,
    reason: 'après la reprise, la position doit repartir',
  );

  // -- 5. seek(30 s) atterrit à +/- 5 s de la cible --
  // libmpv applique le seek de façon asynchrone : la position est retenue
  // après une fenêtre bornée de 5 s (100 ms de cadence), puis assertée.
  await player.seek(const Duration(seconds: 30));
  final positionAtSeek = player.state.position;
  var positionAfterSeek = positionAtSeek;
  final seekDeadline = DateTime.now().add(const Duration(seconds: 5));
  while ((positionAfterSeek - const Duration(seconds: 30)).abs() >=
          const Duration(seconds: 5) &&
      DateTime.now().isBefore(seekDeadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    positionAfterSeek = player.state.position;
  }
  _log(
    '$label après seek(30 s): $positionAtSeek puis position retenue '
    '$positionAfterSeek',
  );
  expect(
    (positionAfterSeek - const Duration(seconds: 30)).abs() <
        const Duration(seconds: 5),
    isTrue,
    reason: 'seek(30 s) doit atterrir à +/- 5 s de la cible',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // `media_kit` exige `MediaKit.ensureInitialized()` AVANT toute création
  // de `Player` : appel de haut niveau ici, sous le seul drapeau
  // LIVE_TESTS — hors drapeau, le DLL libmpv n'est pas chargé et les tests
  // restent `skip` (zéro réseau, zéro ressource native).
  if (kLiveTestsEnabled) {
    MediaKit.ensureInitialized();
  }

  test(
    'preuve C4 (media_kit): lecture mp4/aac reelle sur windows',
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
        Err(:final failure) => fail(
          'resolution reelle en echec: ${failure.code}',
        ),
      };
      expect(
        stream.container,
        'mp4',
        reason: 'le flux résolu doit être un conteneur mp4 (audit §4)',
      );
      expect(stream.url, startsWith('https://'));
      // Hôte résolu journalisé (revue) : la trace complète la preuve de
      // cette exécution, mais le NOM d'hôte exact n'est jamais asserté —
      // le CDN peut tourner ; seule l'existence d'un hôte est exigée.
      final resolvedHost = Uri.parse(stream.url).host;
      _log('[media_kit][distant] hôte résolu: $resolvedHost');
      expect(
        resolvedHost,
        isNotEmpty,
        reason: "l'URL résolue doit viser un hôte CDN non vide (audit §4)",
      );
      _log(
        '[media_kit][distant] flux résolu: ${stream.qualityLabel} '
        '(${stream.bitrateKbps ?? '?'} kbps déclarés, '
        'conteneur ${stream.container})',
      );

      // -- 2 à 6. Épreuve du moteur, assertions identiques à just_audio --
      final errors = <String>[];
      await _exercise(
        label: '[media_kit][distant]',
        media: Media(stream.url),
        errors: errors,
      );

      // -- 6. Aucune erreur à aucun moment (canal réel de media_kit) --
      expect(
        errors,
        isEmpty,
        reason: "aucun événement stream.error pendant toute l'épreuve",
      );
      _log(
        '[media_kit][distant] verdict C4: lecture mp4/aac réelle '
        'confirmée avec media_kit sur windows',
      );
    },
    timeout: Timeout(const Duration(minutes: 5)),
    skip: kLiveTestsEnabled ? false : kLiveTestsSkipReason,
  );

  test(
    'preuve C4 (media_kit): lecture fichier local mp4/aac (zero reseau)',
    () async {
      // -- Variante locale : cache stable, aucune requête réseau --
      final tempFile = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}'
        'anymusic_controle_c4_cache.mp4',
      );
      final cacheExists = await tempFile.exists();
      final cachedByteSize = cacheExists ? await tempFile.length() : 0;
      expect(
        cachedByteSize,
        greaterThan(0),
        reason:
            'fichier de cache local absent ou vide : la variante locale ne '
            'doit jamais déclencher de requête (zéro réseau exigé)',
      );
      _log(
        '[media_kit][local] cache local: ${tempFile.path} '
        '($cachedByteSize octets) — aucune requête',
      );

      // -- 2 à 6. Épreuve du moteur, assertions identiques à distant --
      final errors = <String>[];
      await _exercise(
        label: '[media_kit][local]',
        media: Media(Uri.file(tempFile.path).toString()),
        errors: errors,
      );

      // -- 6. Aucune erreur à aucun moment (canal réel de media_kit) --
      expect(
        errors,
        isEmpty,
        reason: "aucun événement stream.error pendant toute l'épreuve",
      );
      _log(
        '[media_kit][local] verdict C4: lecture fichier local mp4/aac '
        'confirmée avec media_kit sur windows',
      );
    },
    timeout: Timeout(const Duration(minutes: 5)),
    skip: kLiveTestsEnabled ? false : kLiveTestsSkipReason,
  );
}
