// ===========================================================================
// REGISTRE HISTORIQUE — NE S'EXÉCUTE PLUS JAMAIS (Phase D, tâche 1)
// ===========================================================================
//
// Ce fichier était le contrôle discriminant C4 (Phase C, spec §8.3,
// condition C4) : même moteur approuvé (`just_audio` 0.10.6 +
// `just_audio_windows` 0.2.3), mais lecture depuis un **fichier local** au
// lieu du flux CDN distant. Rôle historique : si la lecture locale réussissait
// → H1 favorisée (chemin source/transport distant en cause) ; si elle
// échouait à l'identique → H2 favorisée (moteur/environnement) → bascule
// `media_kit` justifiée. Verdict historique : ÉCHEC (échec identique à la
// preuve distante → H2 favorisée), consigné verbatim dans
// `docs/phase-c/PLAYBACK_PROOF.md` — ce verdict est inchangé.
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
// Exécution historique (lorsque le moteur approuvé était installé) :
//
//   flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_local_control_test.dart
//
// Ce déploiement est désormais **interdit** : `just_audio` n'est plus une
// dépendance du projet, et ce fichier ne s'exécute jamais.
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Porte partagée avec la garde hors-ligne : la preuve est déclarée `skip`
/// même AVEC le drapeau — registre permanent, plus jamais exécutée.
const bool kLiveTestsEnabled = bool.fromEnvironment('LIVE_TESTS');

/// Motif de skip affiché par le runner : doublement fermée (registre
/// historique + absence de drapeau).
const String kLiveTestsSkipReason =
    'registre historique: controle local echoue sur just_audio 0.10.6, '
    'moteur retire (Phase D tache 1), jamais execute';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test(
    'registre historique: controle C4 fichier local echoue sur just_audio '
    '0.10.6 (moteur retire, jamais execute)',
    // ignore: avoid_print
    () {
      // Extrait verbatim non exécutable du corps de contrôle d'origine, qui
      // montait le fichier local (`anymusic_controle_c4_cache.mp4`) sur
      // `AudioPlayer()` de `just_audio` :
      //
      //   final player = AudioPlayer();
      //   addTearDown(player.dispose);
      //   final playerErrors = <PlayerException>[];
      //   final errorSubscription =
      //       player.errorStream.listen((error) { playerErrors.add(error); });
      //   addTearDown(errorSubscription.cancel);
      //   Object? playbackError;
      //   await player.setFilePath(tempFile.path);
      //   expect(playerErrors, isEmpty, ...)
      //   expect(player.processingState, ProcessingState.ready, ...)
      //   ... 12 mesures position/bufferedPosition/playing/processing ...
      //   ... pause ... reprise ... seek(30 s) ± 5 s ...
      //   expect(playbackError, isNull, ...)
      //   expect(playerErrors, isEmpty, ...)
      //   expect(player.processingState, ProcessingState.ready, ...)
      //   await player.pause();
      //
      // Le moteur `just_audio` a échoué ce contrôle comme la preuve
      // distante (verdict FAILED consigné dans PLAYBACK_PROOF.md, H2
      // favorisée) : le corps n'est pas conservé exécutable, il ne peut
      // plus l'être sans le moteur retiré.
      fail(
        'registre historique non executerable: le controle C4 fichier local '
        'sur just_audio a echoue et le moteur a ete retire (Phase D tache '
        '1) — voir docs/phase-c/PLAYBACK_PROOF.md pour le verdict inchange',
      );
    },
    timeout: Timeout(const Duration(minutes: 5)),
    // Porte double : le registre historique ne s'exécute JAMAIS — skip
    // inconditionnel, drapeau LIVE_TESTS présent ou absent (constante
    // `kLiveTestsEnabled` conservée pour la gate hors-ligne).
    skip: kLiveTestsSkipReason,
  );
}
