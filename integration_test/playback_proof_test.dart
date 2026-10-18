// ===========================================================================
// REGISTRE HISTORIQUE — NE S'EXÉCUTE PLUS JAMAIS (Phase D, tâche 1)
// ===========================================================================
//
// Ce fichier était la preuve vivante C4 (spec §8.3) de lecture mp4/aac réelle
// sur Windows avec le moteur approuvé `just_audio` 0.10.6 +
// `just_audio_windows` 0.2.3. Verdict historique : ÉCHEC (FAILED → BLOCKED),
// consigné verbatim dans `docs/phase-c/PLAYBACK_PROOF.md` — ce verdict est
// inchangé.
//
// Décision du commanditaire (Phase D, tâche 1) : `media_kit` 1.2.6 devient
// le moteur unique ; `just_audio` et `just_audio_windows` ont été retirés de
// `pubspec.yaml`. Ce fichier est donc conservé comme **document-evidence** :
// il ne compile plus contre le moteur retiré et ne doit plus jamais
// s'exécuter. Le code exécutable d'origine est remplacé par un enregistrement
// non exécutable ci-dessous ; la porte `LIVE_TESTS` et le `skip:` permanent
// restent en place (exigés par la garde hors-ligne
// `test/player/just_audio_gating_test.dart`).
//
// Historique du contenu d'origine (inchangé dans ses conclusions) :
//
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
// Exécution historique (lorsque le moteur approuvé était installé) :
//
//   flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_proof_test.dart
//
// Ce déploiement est désormais **interdit** : `just_audio` n'est plus une
// dépendance du projet, et ce fichier ne s'exécute jamais.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Porte partagée avec la garde hors-ligne
/// `test/player/just_audio_gating_test.dart` : la preuve est déclarée
/// `skip` même AVEC le drapeau — registre permanent, plus jamais exécutée.
const bool kLiveTestsEnabled = bool.fromEnvironment('LIVE_TESTS');

/// Motif de skip affiché par le runner : doublement fermée (registre
/// historique + absence de drapeau).
const String kLiveTestsSkipReason =
    'registre historique: preuve just_audio echouee, moteur retire '
    '(Phase D tache 1), jamais executee';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test(
    'registre historique: preuve C4 echouee sur just_audio 0.10.6 '
    '(moteur retire, jamais executee)',
    // ignore: avoid_print
    () {
      // Extrait verbatim non exécutable du corps de preuve d'origine, qui
      // montait le flux résolu sur `AudioPlayer()` de `just_audio` :
      //
      //   final player = AudioPlayer();
      //   addTearDown(player.dispose);
      //   final playerErrors = <PlayerException>[];
      //   final errorSubscription =
      //       player.errorStream.listen((error) { playerErrors.add(error); });
      //   addTearDown(errorSubscription.cancel);
      //   Object? playbackError;
      //   await player.setUrl(stream.url);
      //   expect(playerErrors, isEmpty, ...)
      //   expect(player.processingState, ProcessingState.ready, ...)
      //   ... 12 mesures position/playing/processing ... pause ... reprise ...
      //   ... seek(30 s) ± 5 s ...
      //   expect(playbackError, isNull, ...)
      //   expect(playerErrors, isEmpty, ...)
      //   expect(player.processingState, ProcessingState.ready, ...)
      //   await player.pause();
      //
      // Le moteur `just_audio` a échoué toutes ces épreuves sur cette
      // machine (verdict FAILED consigné dans PLAYBACK_PROOF.md) : le corps
      // n'est pas conservé exécutable, il ne peut plus l'être sans le
      // moteur retiré.
      fail(
        'registre historique non executerable: la preuve C4 sur just_audio '
        'a echoue et le moteur a ete retire (Phase D tache 1) — voir '
        'docs/phase-c/PLAYBACK_PROOF.md pour le verdict inchange',
      );
    },
    timeout: Timeout(const Duration(minutes: 3)),
    // Porte double : le registre historique ne s'exécute JAMAIS — skip
    // inconditionnel, drapeau LIVE_TESTS présent ou absent (constante
    // `kLiveTestsEnabled` conservée pour la gate hors-ligne).
    skip: kLiveTestsSkipReason,
  );
}
