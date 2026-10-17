# Preuve d'écoute MP4/AAC réelle sur Windows (C4) — Phase C, tâche 6

> **Verdict : PREUVE ÉCHOUÉE → `BLOCKED`** — le moteur approuvé
> `just_audio` 0.10.6 + `just_audio_windows` 0.2.3 (WinRT MediaPlayer) ne
> fait pas progresser la position sur le flux réel ListenFree dans cet
> environnement. Aucun repli n'a été installé : la bascule documentée
> `media_kit` (spec §8.3) exige une décision du commanditaire.
>
> **Preuve Android : non exécutée (reportée par décision du commanditaire,
> 2026-10-17)** — le périmètre de cette tâche était Windows seul.

## Environnement

- Machine : Windows 11 26H2 (build 26300.9711), Flutter 3.47.6 / Dart 3.13.5,
  Visual Studio Build Tools 2022 (toolchain Windows présente et fonctionnelle).
- Appareil cible : `windows` (windows-x64). Sorties horodatées en UTC
  (fuseau de la machine), locale fr-FR.
- Sobriété réseau (C2) : par exécution, exactement **1 requête catalogue**
  (`GET /songs/WQhKX4KX` via le repli borné du client) puis le **flux CDN**
  téléchargé par le lecteur. 3 exécutions au total, mêmes appels bornés,
  aucune boucle de retry, aucun autre endpoint.

## Dépendances ajoutées (liste approuvée, cadrage exact)

| Dépendance | Rôle | Version verrouillée (pubspec.lock) |
|---|---|---|
| `just_audio` | dépendance directe (runtime) | **0.10.6** (`direct main`) |
| `just_audio_windows` | dépendance directe (runtime) | **0.2.3** (`direct main`) |
| `integration_test` | dépendance directe (dev, package du **SDK Flutter**) — support d'exécution de la preuve sur appareil | `0.0.0 from sdk flutter` |

Transitives apparues avec les dépendances approuvées (aucune saisie directe) :
`audio_session 0.2.4`, `just_audio_platform_interface 4.6.0`,
`just_audio_web 0.4.16`, `rxdart 0.28.0`, `synchronized 3.5.0` (+ SDK :
`flutter_driver`, `fuchsia_remote_debug_protocol`, `process`, `sync_http`,
`webdriver`). **Aucun `media_kit` n'est présent dans l'arbre** (vérifié dans
`pubspec.lock`).

## Garde hors-ligne (`test/player/just_audio_gating_test.dart`)

Rouge réel **avant** l'ajout (2026-10-17) — sortie verbatim :

```
00:00 +0: loading C:/AnyProject/AnyMusic/test/player/just_audio_gating_test.dart
00:00 +0: gating tâche 6 — dépendances audio approuvées audio dependencies are declared as approved
00:00 +0 -1: gating tâche 6 — dépendances audio approuvées audio dependencies are declared as approved [E]
  Expected: '0.10.6'
    Actual: <null>
     Which: not an <Instance of 'String'>
  pubspec.yaml doit déclarer just_audio: 0.10.6 (cadrage exact approuvé, aucune autre version)
  
  package:matcher                                     expect
  package:flutter_test/src/widget_tester.dart 473:18  expect
  test\player\just_audio_gating_test.dart 81:9        main.<fn>.<fn>
  
00:00 +0 -1: gating tâche 6 — dépendances audio approuvées live proof test is skipped without LIVE_TESTS
00:00 +1 -1: gating tâche 6 — dépendances audio approuvées live proof file declares its LIVE_TESTS gate
00:00 +2 -1: Some tests failed.

Failing tests:
  C:/AnyProject/AnyMusic/test/player/just_audio_gating_test.dart: gating tâche 6 — dépendances audio approuvées audio dependencies are declared as approved
```

Vert **après** l'ajout des dépendances approuvées — sortie verbatim :

```
00:00 +0: loading C:/AnyProject/AnyMusic/test/player/just_audio_gating_test.dart
00:00 +0: gating tâche 6 — dépendances audio approuvées audio dependencies are declared as approved
00:00 +1: gating tâche 6 — dépendances audio approuvées live proof test is skipped without LIVE_TESTS
00:00 +2: gating tâche 6 — dépendances audio approuvées live proof file declares its LIVE_TESTS gate
00:00 +3: All tests passed!
```

La preuve vivante est gate par `LIVE_TESTS` : sans
`--dart-define=LIVE_TESTS=true`, le test est déclaré `skip` avec la raison
« `LIVE_TESTS absent: preuve reseau non executee (spec §10)` » — jamais
« réussi » à vide.

## Exécution de la preuve (2026-10-17) — 3 exécutions, échec reproductible

Commande (identique à chaque exécution, seule autorisée à émettre des
requêtes réelles) :

```
flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_proof_test.dart
```

### Exécution 1 — 21:42:15 UTC

```
00:00 +0: loading C:/AnyProject/AnyMusic/integration_test/playback_proof_test.dart
Building Windows application...                                    48,4s
√ Built build\windows\x64\runner\Debug\anymusic.exe
00:00 +0: preuve C4: lecture mp4/aac reelle sur windows
[preuve] flux résolu: 320kbps (320 kbps déclarés, conteneur mp4)
[preuve] durée lue par le moteur: 286 s
[preuve] position après 3 s de lecture: 0:00:00.000000
00:04 +0 -1: preuve C4: lecture mp4/aac reelle sur windows [E]
  Expected: true
    Actual: <false>
  le lecteur doit être en lecture
  
  package:matcher                                                                                            expect
  package:flutter_test/src/widget_tester.dart 473:18                                                         expect
  integration_test\playback_proof_test.dart 118:7                                                            main.<fn>
  ===== asynchronous gap ===========================
  package:stream_channel                                                                                     _GuaranteeSink.add
  c:/Users/akram/AppData/Local/Temp/flutter_tools.649cab/flutter_test_listener.c56ef72d/listener.dart 56:22  main.<fn>
  
00:04 +0 -1: (tearDownAll)
00:04 +0 -1: Some tests failed.

Failing tests:
  C:/AnyProject/AnyMusic/integration_test/playback_proof_test.dart: preuve C4: lecture mp4/aac reelle sur windows
```

### Exécution 2 — 21:48:34 UTC (instrumentation : états et erreurs en direct)

```
00:00 +0: loading C:/AnyProject/AnyMusic/integration_test/playback_proof_test.dart
Building Windows application...                                    18,6s
√ Built build\windows\x64\runner\Debug\anymusic.exe
00:00 +0: preuve C4: lecture mp4/aac reelle sur windows
[preuve] flux résolu: 320kbps (320 kbps déclarés, conteneur mp4)
[preuve] durée lue par le moteur: 286 s
[preuve] démarrage réel en 0 ms, position 0:00:00.001064, playing=true
[preuve] PlayerState: playing=false, processing=ProcessingState.ready
[preuve] PlayerState: playing=true, processing=ProcessingState.ready
[preuve] PlayerState: playing=false, processing=ProcessingState.ready
[preuve] position après la fenêtre de lecture: 0:00:00.000000
00:04 +0 -1: preuve C4: lecture mp4/aac reelle sur windows [E]
  Expected: true
    Actual: <false>
  le lecteur doit réellement être en lecture (démarrage borné à 15 s)
  
  package:matcher                                                                                            expect
  package:flutter_test/src/widget_tester.dart 473:18                                                         expect
  integration_test\playback_proof_test.dart 156:7                                                            main.<fn>
  ===== asynchronous gap ===========================
  package:stream_channel                                                                                     _GuaranteeSink.add
  c:/Users/akram/AppData/Local/Temp/flutter_tools.6caaed14/flutter_test_listener.af15fdd0/listener.dart 56:22  main.<fn>
  
00:04 +0 -1: (tearDownAll)
00:04 +0 -1: Some tests failed.

Failing tests:
  C:/AnyProject/AnyMusic/integration_test/playback_proof_test.dart: preuve C4: lecture mp4/aac reelle sur windows
```

### Exécution 3 — 21:52:31 UTC (trajectoire 12 s, 1 mesure/s — exécution décisive)

```
00:00 +0: loading C:/AnyProject/AnyMusic/integration_test/playback_proof_test.dart
Building Windows application...                                    17,9s
√ Built build\windows\x64\runner\Debug\anymusic.exe
00:00 +0: preuve C4: lecture mp4/aac reelle sur windows
[preuve] flux résolu: 320kbps (320 kbps déclarés, conteneur mp4)
[preuve] durée lue par le moteur: 286 s
[preuve] PlayerState: playing=false, processing=ProcessingState.ready
[preuve] PlayerState: playing=true, processing=ProcessingState.ready
[preuve] PlayerState: playing=false, processing=ProcessingState.ready
[preuve] t+1s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+2s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+3s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+4s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+5s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+6s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+7s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+8s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+9s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+10s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+11s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
[preuve] t+12s: position=0:00:00.000000, playing=false, processing=ProcessingState.ready
00:12 +0 -1: preuve C4: lecture mp4/aac reelle sur windows [E]
  Expected: true
    Actual: <false>
  après 12 s d'observation, le lecteur doit encore être en lecture (jamais redescendu ni réinitialisé)
  
  package:matcher                                                                                            expect
  package:flutter_test/src/widget_tester.dart 473:18                                                         expect
  integration_test\playback_proof_test.dart 146:7                                                            main.<fn>
  ===== asynchronous gap ===========================
  package:stream_channel                                                                                     _GuaranteeSink.add
  c:/Users/akram/AppData/Local/Temp/flutter_tools.d3223897/flutter_test_listener.db4ef920/listener.dart 56:22  main.<fn>
  
00:12 +0 -1: (tearDownAll)
00:12 +0 -1: Some tests failed.

Failing tests:
  C:/AnyProject/AnyMusic/integration_test/playback_proof_test.dart: preuve C4: lecture mp4/aac reelle sur windows
```

## Observations (données réelles, quel que soit le verdict)

| Étape C4 | Résultat |
|---|---|
| 1. Résolution réelle → `MediaStream` `container == 'mp4'` | **RÉUSSIE** (3 exécutions sur 3) : 320 kbps (meilleur des 5 bitrates de l'audit §4), URL https absolue. |
| 2. `setUrl` sans panne, flux monté | **RÉUSSIE** : `processingState == ready`, aucune `PlayerException`, durée lue par le moteur **286 s** (coordonne avec les métadonnées Skyfall — le conteneur mp4/aac est compris par Media Foundation). |
| 3. Position qui progresse (> 1 s après ≥ 3 s de lecture) | **ÉCHOUÉE** : position maximale observée **1,064 ms** (exécution 2), remise à **0** immédiatement, puis 0 s pendant 12 s d'observation (exécution 3). L'horloge de lecture n'avance jamais. |
| 4. pause fige / reprise repart | Non atteinte (échec de l'étape 3 en amont). |
| 5. `seek(30 s)` ± 5 s | Non atteinte (idem). |
| 6. Aucune panne observée (canaux réels) | Aucune `PlayerException` sur `errorStream`, aucune exception Dart, `processingState` reste `ready` côté Dart — **la panne est silencieuse côté moteur WinRT** : la session `Playing` retombe en non-lecture avec position réinitialisée à 0 (réouverture silencieuse de la source réseau). |

### Diagnostic (source-level, sans coût réseau supplémentaire)

Éléments **écartés** (vérifiés dans les sources des paquets installés et sur la machine) :

- `audio_session` bloquant : écarté — sur Windows, `setActive(true)` retourne
  `true` inconditionnellement (source `audio_session-0.2.4/lib/src/core.dart`,
  branche `return true`).
- Enceintes absentes : écarté — 256 endpoints audio `OK` (Realtek + virtuels).
- Rechargement par le plugin : écarté — `just_audio_windows` ne charge la
  source que depuis l'appel méthode `load` (source `player.hpp`).
- Erreur Media Foundation journalisée par Windows : aucune entrée
  (Application log, fenêtre de l'exécution).

Hypothèses restantes (pour l'arbitrage du commanditaire) :

1. Interaction Media Foundation × CDN ListenFree (redirections/plages de la
   source réseau WinRT) — Media Foundation réouvre silencieusement la source
   et ne reprend jamais.
2. Pile audio virtuelle de la machine (ASIOVADPRO/VB-Cable) — le rendu WinRT
   échoue au démarrage du flux malgré des endpoints présents.

## Verdict et suite

**`BLOCKED` pour la preuve C4 sur Windows.** La couche réseau/DTO/résolution
est prouvée vivante (1/6 et 2/6 réussies) ; le **moteur approuvé ne joue pas
le flux** dans cet environnement. Conformément au plan (tâche 6, Step 6) et à
la spec §8.3 :

- **aucun repli n'a été installé** — `media_kit` (1.2.6 + `media_kit_libs_audio`
  1.0.7) n'est **pas** dans `pubspec.yaml`/`pubspec.lock` ;
- la bascule documentée `media_kit` est soumise à une **décision du
  commanditaire**, sur la base des sorties verbatim ci-dessus ;
- la preuve reste exécutable à l'identique pour trancher après toute
  correction (commande en tête de document) ;
- **preuve Android : non exécutée (reportée par décision du commanditaire)**.

Vérifications hors-ligne restantes vertes au moment du commit :
`flutter analyze` → `No issues found!` ; `flutter test` (suite complète,
hors preuve vivante) → `00:08 +103: All tests passed!`.
