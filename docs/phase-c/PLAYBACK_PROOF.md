# Preuve d'écoute MP4/AAC réelle sur Windows (C4) — Phase C, tâche 6

> **Verdict du moteur approuvé : PREUVE ÉCHOUÉE → `BLOCKED`** — le moteur
> approuvé `just_audio` 0.10.6 + `just_audio_windows` 0.2.3 (WinRT
> MediaPlayer) ne fait pas progresser la position sur le flux réel
> ListenFree dans cet environnement. **Décision du commanditaire (suite) :
> le repli documenté `media_kit` (spec §8.3) a été autorisé, installé, et la
> preuve C4 a été ré-exécutée avec succès — voir « Repli documenté
> `media_kit` … » en fin de document (remote PASSED / local PASSED).**
>
> **Contrôle discriminant (C4, §8.3) exécuté — H2 favorisée** : la même
> lecture depuis un **fichier local** (11 149 065 octets, durée lue 286 s)
> échoue **à l'identique** (position figée à 0 pendant 12 s, aucune
> `PlayerException`). Le chemin distant (CDN/transport, H1) est écarté ;
> c'est le moteur ou la pile audio de la machine qui ne joue rien. Voir
> « Contrôle fichier local discriminant » ci-dessous.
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

> **Note de cadre** : l'ajout de `integration_test` à l'allowlist des
> dépendances de développement de la garde (`_allowlistedDevDependencies`)
> est un point de cadrage à **ratifier par le commanditaire en tâche 8** —
> ce n'est pas une extension silencieuse de la liste approuvée.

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

> **Note de cadre** : la ligne de pile `just_audio_gating_test.dart 81:9`
> de ce cadre rouge correspond à la ligne **83** du fichier commité : le
> post-rouge a ajouté la normalisation CRLF `trimRight()` ( commentaire +
> `final line = rawLine.trimRight();` ), décalant l'`expect` de 2 lignes.
> C'est le correctif documenté, pas une divergence de contenu.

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

> **Note de cadre** : seul le variant de harnais de l'exécution 3 (la
> trajectoire 12 s, décisive) est le fichier commité
> `integration_test/playback_proof_test.dart`. Les exécutions 1 et 2 ont
> utilisé des variants intermédiaires du harnais, aujourd'hui non
> conservés — seules leurs sorties console (verbatim ci-dessus) font foi.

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

- **Canal d'erreur du plugin non câblé : écarté — diagnostic le plus fort.**
  `just_audio_windows` 0.2.3 branche explicitement les événements d'échec
  WinRT : `MediaPlayer.MediaFailed`
  (`windows/player.hpp:178-204`) et `MediaPlaybackItem.ItemFailed`
  (`:211-240`). Chacun écrit **à la fois** sur la stderr native
  (`std::cerr << "[just_audio_windows] Media error: …"` / `"Item error: …"`,
  lignes 182 et 217) **et** sur le canal d'erreur Dart côté client
  (`event_sink_->Error(code, …)`, lignes 203 et 239 → `errorStream` côté
  Dart). Sur les 3 exécutions verbatim ci-dessus, **aucune** ligne
  `[just_audio_windows] Media error:` ni `Item error:` n'apparaît, et
  `errorStream` n'a émis aucune `PlayerException` : **WinRT lui-même n'a
  jamais levé d'événement d'échec**. L'hypothèse « le plugin n'a pas
  câblé le canal d'erreur » est donc fermée.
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
  (état au contrôle, avant l'accord media_kit)
- la bascule documentée `media_kit` est soumise à une **décision du
  commanditaire**, sur la base des sorties verbatim ci-dessus ;
- la preuve reste exécutable à l'identique pour trancher après toute
  correction (commande en tête de document) ;
- **preuve Android : non exécutée (reportée par décision du commanditaire)**.

Vérifications hors-ligne restantes vertes au moment du commit :
`flutter analyze` → `No issues found!` ; `flutter test` (suite complète,
hors preuve vivante) → `00:08 +103: All tests passed!`.

## Contrôle fichier local discriminant (C4, §8.3) — 2026-10-17 23:21:58 UTC

Ré-exécutions à coût réseau nul : le MP4 téléchargé est conservé dans un
fichier de cache stable `anymusic_controle_c4_cache.mp4` de
`Directory.systemTemp`, réutilisé s'il existe et dépasse 0 octet — les
exécutions suivantes (par exemple après un changement de périphérique
audio par défaut de la machine) journalisent alors
`[controle] cache local: … — aucune requête` et **ne font aucune requête
réseau**.

**Question** : l'échec vient-il du flux distant (H1 : source/transport
Media Foundation × CDN ListenFree) ou bien le moteur/l'environnement
échoue-t-il sur **toute** lecture (H2 : moteur ou pile audio de la
machine) ? Contrôle : **même moteur `just_audio` approuvé**, mêmes
assertions que la preuve, mais lecture depuis un **fichier local** — le
même MP4 téléchargé une seule fois.

**Sobriété (C2)** : exactement **2 requêtes** pour cette exécution —
(1) 1 appel catalogue `GET /songs/WQhKX4KX` (repli borné du client),
(2) **1 seul GET complet** du flux 320 kbps `.mp4` (HTTP 200,
11 149 065 octets), écrit tel quel dans `Directory.systemTemp`. Aucune
boucle de retry, aucun autre endpoint, aucune re-télécharge. Hors
drapeau `LIVE_TESTS`, le test est `skip` avec sa raison explicite :
exécution de contrôle hors-ligne confirmée `All tests skipped.` (aucun
appel réseau).

Fichier : `integration_test/playback_local_control_test.dart` (nouveau).
Commande (seule autorisée à émettre des requêtes réelles) :

```
flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_local_control_test.dart
```

Sortie verbatim (exécution unique, 2026-10-17 23:21 UTC) :

```
00:00 +0: loading C:/AnyProject/AnyMusic/integration_test/playback_local_control_test.dart
Building Windows application...                                    17,5s
√ Built build\windows\x64\runner\Debug\anymusic.exe
00:00 +0: controle C4: lecture mp4/aac depuis fichier local sur windows
[controle] flux résolu: 320kbps (320 kbps déclarés, conteneur mp4)
[controle] GET flux: HTTP 200, 11149065 octets
[controle] fichier local: C:\Users\akram\AppData\Local\Temp\anymusic_controle_c4_1792279276777.mp4 (11149065 octets)
[controle] durée lue par le moteur: 286 s
[controle] PlayerState: playing=false, processing=ProcessingState.ready
[controle] PlayerState: playing=true, processing=ProcessingState.ready
[controle] PlayerState: playing=false, processing=ProcessingState.ready
[controle] t+1s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+2s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+3s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+4s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+5s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+6s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+7s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+8s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+9s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+10s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+11s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
[controle] t+12s: position=0:00:00.000000, bufferedPosition=0:00:00.000000, playing=false, processing=ProcessingState.ready
00:13 +0 -1: controle C4: lecture mp4/aac depuis fichier local sur windows [E]
  Expected: true
    Actual: <false>
  après 12 s d'observation, le lecteur doit encore être en lecture (jamais redescendu ni réinitialisé)
  
  package:matcher                                                                                              expect
  package:flutter_test/src/widget_tester.dart 473:18                                                           expect
  integration_test\playback_local_control_test.dart 196:7                                                      main.<fn>
  ===== asynchronous gap ===========================
  package:stream_channel                                                                                       _GuaranteeSink.add
  c:/Users/akram/AppData/Local/Temp/flutter_tools.4a24e2aa/flutter_test_listener.d5e304c0/listener.dart 56:22  main.<fn>
  
00:13 +0 -1: (tearDownAll)
00:13 +0 -1: Some tests failed.

Failing tests:
  C:/AnyProject/AnyMusic/integration_test/playback_local_control_test.dart: controle C4: lecture mp4/aac depuis fichier local sur windows
```

### Résultat du contrôle, assertion par assertion

| Étape (identique à la preuve) | Résultat du contrôle local |
|---|---|
| 1. Résolution réelle → `container == 'mp4'`, URL https | **RÉUSSIE** (320 kbps). |
| 2. GET unique → octets > 0, taille réelle journalisée | **RÉUSSIE** : HTTP 200, **11 149 065 octets**, fichier local de taille identique. |
| 3. `setFilePath` sans panne, fichier monté | **RÉUSSIE** : `processingState == ready`, aucune `PlayerException`, durée lue **286 s** — le fichier local est compris par Media Foundation, exactement comme le flux distant. |
| 4. Position qui progresse (> 1 s après ≥ 3 s) et lecture active à 12 s | **ÉCHOUÉE** : même signature qu'avec le CDN — clignotement `Playing` puis `playing=false` dès t+1 s ; `position` **et** `bufferedPosition` figées à **0** pendant 12 s. Échec de l'assertion « le lecteur doit encore être en lecture » (`playback_local_control_test.dart 196:7`). |
| 5. pause fige / reprise repart | Non atteinte (échec de l'étape 4 en amont). |
| 6. `seek(30 s)` ± 5 s | Non atteinte (idem). |
| 7. Aucune panne (canaux réels) | Aucune `PlayerException` sur `errorStream`, aucune exception `play()`, aucune ligne `[just_audio_windows] Media error:`/`Item error:` — échec **silencieux**, à l'identique du flux distant. |

### Verdict du contrôle

**H2 favorisée.** Avec un fichier local de 11 149 065 octets (aucun
réseau, aucune redirection, aucun transport distant), le moteur approuvé
reproduit **exactement** la défaillance observée sur le flux CDN :
`ready` + durée 286 s, clignotement `Playing` de ~1 ms, position (et
bufferedPosition) remises à 0 puis figées sur toute la fenêtre
d'observation, sans aucun événement d'échec WinRT. Le chemin
source/transport distant (H1) est donc **écarté** comme cause : c'est le
moteur ou la pile audio de la machine (ASIOVADPRO/VB-Cable) qui
n'accomplit aucune lecture, quelle que soit la source.

**bascule media_kit : accord du commanditaire requis** — rien n'est
installé ici (`media_kit` absent de `pubspec.yaml`/`pubspec.lock`) ; ce
contrôle fournit au commanditaire la donnée discriminante qui justifie
la décision (toujours `BLOCKED` pour la preuve C4 en l'état).
(état au contrôle, avant l'accord media_kit)

> **Suite : accord rendu.** Le commanditaire a autorisé l'installation du
> repli documenté `media_kit` 1.2.6 + `media_kit_libs_audio` 1.0.7 ; il a
> été installé et la preuve C4 ré-exécutée avec succès (voir la section
> finale « Repli documenté `media_kit` »).

## Repli documenté `media_kit` installé, preuve C4 ré-exécutée — 2026-10-17 23:39 → 23:59 UTC

> **Verdict du repli : PREUVE C4 RÉUSSIE — remote `PASSED`, local `PASSED`.**
> Le même harnais, les mêmes assertions, la même machine, le même flux et le
> même fichier : seul le moteur change (`just_audio` → `media_kit`) et seul le
> verdict change (`FAILED` ×4 → `PASSED` ×2). **Le résultat soutient H2 au
> niveau moteur : WinRT MediaPlayer / Media Foundation de
> `just_audio_windows` 0.2.3 est en cause** (détail dans « Lecture du
> résultat » ci-dessous).

### Décision et dépendances installées (liste approuvée, cadrage exact)

Autorisation explicite du commanditaire (repli de la spec §8.1/§8.3),
exécutée **après** la défaillance du moteur approuvé (3 exécutions distant +
1 contrôle local, tous `BLOCKED` ci-dessus) :

| Dépendance | Rôle | Version verrouillée (pubspec.lock) |
|---|---|---|
| `media_kit` | dépendance directe (runtime) — moteur de repli (libmpv) | **1.2.6** (`direct main`) |
| `media_kit_libs_audio` | dépendance directe (runtime) — bibliothèques natives audio | **1.0.7** (`direct main`) |

Rien d'autre : `just_audio` 0.10.6 et `just_audio_windows` 0.2.3 **restent**
déclarés (non retirés), `lib/main.dart` n'a pas été touché
(`MediaKit.ensureInitialized()` est appelé dans le harnais de preuve, sous
le drapeau `LIVE_TESTS`, avant toute création de `Player` — le câblage
application viendra en phase ultérieure).

Transitifs **nouveaux** dans `pubspec.lock` (aucune saisie directe) :
`archive 4.5.2`, `image 4.12.0`, `media_kit_libs_android_audio 1.3.8`,
`media_kit_libs_ios_audio 1.1.4`, `media_kit_libs_linux 1.2.1`,
`media_kit_libs_macos_audio 1.1.4`, `media_kit_libs_windows_audio 1.0.9`,
`posix 6.5.2`, `safe_local_storage 2.0.6`, `universal_platform 1.1.0`,
`uri_parser 3.0.2`.

Note de cadre (pas un endpoint du service) : à la compilation, le plugin
`media_kit_libs_windows_audio` 1.0.9 télécharge **une seule fois** l'archive
`mpv-dev-x86_64-20230924-git-652a1dd.7z` (5 392 413 octets, md5 vérifié par
CMake) depuis les releases GitHub `media-kit/libmpv-win32-audio-build` ;
elle est conservée dans `build/windows/x64/` (ignoré par git). Résultat
observable : `libmpv-2.dll` (15 525 902 octets) empaqueté à côté de
`anymusic.exe`, avec `media_kit_libs_windows_audio_plugin.dll` — c'est une
dépendance de compilation, **pas** une requête vers le service (C2
inchangé). Le registre de plugins Windows a été régénéré mécaniquement par
`flutter pub get` (`windows/flutter/generated_plugins.cmake`,
`windows/flutter/generated_plugin_registrant.cc`), sur le même modèle que
le commit `1c5c92e` après l'ajout de `just_audio`.

### Garde hors-ligne mise à jour (TDD : rouge avant / vert après)

Fichier : `test/player/just_audio_gating_test.dart` — `media_kit` et
`media_kit_libs_audio` ajoutés à `_allowlistedDependencies` **et** à
`_approvedAudioDependencies` (cadrage exact `1.2.6` / `1.0.7`) ; les
assertions `just_audio` sont **conservées à l'identique** ; la vérification
du gate `LIVE_TESTS` des fichiers de preuve couvre désormais les deux
harnais (preuve `just_audio` + preuve `media_kit`).

**Rouge avant l'ajout au `pubspec.yaml`** (exécuté entre 23:39:43 et
23:39:56 UTC, bornes vérifiées sur les mtimes des deux fichiers) — sortie
verbatim :

```
00:00 +0: loading C:/AnyProject/AnyMusic/test/player/just_audio_gating_test.dart
00:00 +0: gating tâche 6 — dépendances audio approuvées audio dependencies are declared as approved
00:00 +0 -1: gating tâche 6 — dépendances audio approuvées audio dependencies are declared as approved [E]
  Expected: '1.2.6'
    Actual: <null>
     Which: not an <Instance of 'String'>
  pubspec.yaml doit déclarer media_kit: 1.2.6 (cadrage exact approuvé, aucune autre version)
  
  package:matcher                                     expect
  package:flutter_test/src/widget_tester.dart 473:18  expect
  test\player\just_audio_gating_test.dart 96:9        main.<fn>.<fn>
  
00:00 +0 -1: gating tâche 6 — dépendances audio approuvées live proof test is skipped without LIVE_TESTS
00:00 +1 -1: gating tâche 6 — dépendances audio approuvées live proof file declares its LIVE_TESTS gate
00:00 +2 -1: Some tests failed.

Failing tests:
  C:/AnyProject/AnyMusic/test/player/just_audio_gating_test.dart: gating tâche 6 — dépendances audio approuvées audio dependencies are declared as approved
```

> La seule ligne de pile `just_audio_gating_test.dart 96:9` est celle de
> l'`expect` du cadrage exact (les assertions `just_audio` ne sont pas en
> échec : leur clé du pubspec est toujours présente).

**Vert après `flutter pub get`** (`pubspec.lock` réécrit à 23:40:08 UTC ;
exécution située entre 23:40:08 et 23:46:20 UTC) — sortie verbatim :

```
00:00 +0: loading C:/AnyProject/AnyMusic/test/player/just_audio_gating_test.dart
00:00 +0: gating tâche 6 — dépendances audio approuvées audio dependencies are declared as approved
00:00 +1: gating tâche 6 — dépendances audio approuvées live proof test is skipped without LIVE_TESTS
00:00 +2: gating tâche 6 — dépendances audio approuvées live proof file declares its LIVE_TESTS gate
00:00 +3: All tests passed!
```

### Harnais ajouté : `integration_test/playback_proof_media_kit_test.dart` (nouveau)

Deux tests dans un seul fichier, **assertions identiques** à
`playback_proof_test.dart` / `playback_local_control_test.dart` (bornes de
pause ramenées à 500 ms comme cadrage C4) :

- **variante distant** : résolution réelle (1 requête catalogue) →
  `Media(stream.url)` ouvert par libmpv ;
- **variante local** : `Media(file:///…anymusic_controle_c4_cache.mp4)` —
  **zéro requête réseau** (échec explicite si le cache est absent/vide) ;
- gate : `skip` avec raison explicite sans `--dart-define=LIVE_TESTS=true`
  (`MediaKit.ensureInitialized()` n'est alors même pas invoqué) ;
- à chaque échantillon : `position`, `buffer` (tampon libmpv),
  `playing`, `state` ; tous les `player.stream.error` sont collectés en
  verbatim, les logs mpv de niveau `error`/`fatal` sont imprimés ;
- le `Player` est fermé **au teardown**, après quoi l'absence totale d'erreur
  est ré-assertée.
- journalisation (durcissement post-revue) : le hôte de l'URL résolue est tracé par le harnais (`[media_kit][distant] hôte résolu: …`) et asserté non vide — le nom d'hôte exact n'est pas imposé (CDN susceptible de tourner).

### Exécution de la preuve media_kit — 1 exécution, 2 variantes, 0 échec

Commande (seule autorisée à émettre des requêtes réelles) :

```
flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_proof_media_kit_test.dart
```

**Sobriété réseau (C2)** : exactement **1 requête catalogue**
(`GET /songs/WQhKX4KX`, variante distant) **+ le flux CDN** ouvert par
libmpv ; variante locale : fichier de cache de 11 149 065 octets → **0
requête**. Une seule exécution réseau au total pour ce repli (aucune
boucle, aucun autre endpoint). Hors drapeau : `skip` confirmé, **0 requête**.

Horodatage exécution unique : **23:47:28 → 23:48:26 UTC**. Sortie verbatim
(intégrale, les deux variantes) :

```
00:00 +0: loading C:/AnyProject/AnyMusic/integration_test/playback_proof_media_kit_test.dart
Building Windows application...                                    20,9s
√ Built build\windows\x64\runner\Debug\anymusic.exe
00:00 +0: preuve C4 (media_kit): lecture mp4/aac reelle sur windows
00:00 +0: loading C:/AnyProject/AnyMusic/integration_test/playback_proof_media_kit_test.dart
media_kit: NativeReferenceHolder: Allocated 2274528705600
00:00 +0: preuve C4 (media_kit): lecture mp4/aac reelle sur windows
[media_kit][distant] flux résolu: 320kbps (320 kbps déclarés, conteneur mp4)
[media_kit][distant] mpv error (media_kit): error: property not found _setProperty(osc, 1)
[media_kit][distant] mpv error (lavf): Failed to create file cache.
[media_kit][distant] durée lue par le moteur: 286 s (attendu 286 s +/- 5 s)
[media_kit][distant] durée conforme à la cible +/- 5 s
[media_kit][distant] t+1s: position=0:00:01.170117, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+2s: position=0:00:02.190116, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+3s: position=0:00:03.190158, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+4s: position=0:00:04.140235, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+5s: position=0:00:05.140197, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+6s: position=0:00:06.160207, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+7s: position=0:00:07.160132, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+8s: position=0:00:08.180133, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+9s: position=0:00:09.200231, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+10s: position=0:00:10.170120, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+11s: position=0:00:11.200136, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] t+12s: position=0:00:12.190135, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][distant] pause: 0:00:12.190135 puis 0:00:12.190135 (stable attendu)
[media_kit][distant] reprise: 0:00:12.190135 -> 0:00:14.240236
[media_kit][distant] après seek(30 s): 0:00:14.240236 puis position retenue 0:00:30.050497
[media_kit][distant] verdict C4: lecture mp4/aac réelle confirmée avec media_kit sur windows
00:17 +1: preuve C4 (media_kit): lecture fichier local mp4/aac (zero reseau)
[media_kit][local] cache local: C:\Users\akram\AppData\Local\Temp\anymusic_controle_c4_cache.mp4 (11149065 octets) — aucune requête
[media_kit][local] mpv error (media_kit): error: property not found _setProperty(osc, 1)
[media_kit][local] mpv error (lavf): Failed to create file cache.
[media_kit][local] durée lue par le moteur: 286 s (attendu 286 s +/- 5 s)
[media_kit][local] durée conforme à la cible +/- 5 s
[media_kit][local] t+1s: position=0:00:00.820138, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+2s: position=0:00:01.820136, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+3s: position=0:00:02.829234, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+4s: position=0:00:03.840118, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+5s: position=0:00:04.860182, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+6s: position=0:00:05.860158, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+7s: position=0:00:06.880183, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+8s: position=0:00:07.880234, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+9s: position=0:00:08.850133, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+10s: position=0:00:09.830221, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+11s: position=0:00:10.870133, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] t+12s: position=0:00:11.850208, buffer=0:04:46.464580, playing=true, state={playing: true, buffering: false, completed: false, duration: 0:04:46.503219}
[media_kit][local] pause: 0:00:11.850208 puis 0:00:11.850208 (stable attendu)
[media_kit][local] reprise: 0:00:11.850208 -> 0:00:13.940161
[media_kit][local] après seek(30 s): 0:00:13.940161 puis position retenue 0:00:30.085792
[media_kit][local] verdict C4: lecture fichier local mp4/aac confirmée avec media_kit sur windows
00:33 +2: (tearDownAll)
00:33 +2: All tests passed!
```

Deux lignes mpv de niveau `error` apparaissent dans les **logs** (jamais
dans `stream.error`, et sans effet sur le rendu) : `property not found
_setProperty(osc, 1)` (option d'overlay vidéo sans objet sur une
bibliothèque audio-only) et `lavf: Failed to create file cache.` (cache
disque de libavformat refusé — le tampon mémoire atteint quand même
4:46/4:46). La ligne `media_kit: NativeReferenceHolder: Allocated …` est
une trace de débogage émise à la création du `Player`. Aucun des trois
n'est un événement d'erreur du lecteur : la liste `stream.error` est vide à
la fin de chaque variante **et** après `dispose()` (assertion du teardown).

### Résultat assertion par assertion — les deux moteurs, mêmes assertions

| Étape C4 (assertions identiques) | `just_audio` 0.10.6 + `just_audio_windows` 0.2.3 | `media_kit` 1.2.6 — variante **distant** | `media_kit` 1.2.6 — variante **local** |
|---|---|---|---|
| 1. Résolution réelle → `container == 'mp4'` | **RÉUSSIE** (3/3) | **RÉUSSIE** (320 kbps, mp4) | non applicable (cache local, 0 requête) |
| 2. Montage sans panne, durée lue > 0 (≈ 286 s) | **RÉUSSIE** (286 s) | **RÉUSSIE** (286 s, écart 0 s) | **RÉUSSIE** (286 s, écart 0 s) |
| 3. Position > 1 s après 12 s **et** lecture encore active | **ÉCHOUÉE** : position 0 s sur 12 mesures, `playing=false` (×4 exécutions) | **RÉUSSIE** : position **12,190 s**, `playing=true` à t+12 s | **RÉUSSIE** : position **11,850 s**, `playing=true` à t+12 s |
| 4. `pause()` fige / reprise repart | Non atteinte (échec en amont) | **RÉUSSIE** : écart 0 ms sur 1,5 s ; reprise +2,050 s | **RÉUSSIE** : écart 0 ms sur 1,5 s ; reprise +2,090 s |
| 5. `seek(30 s)` à ± 5 s | Non atteinte | **RÉUSSIE** : 30,050 s | **RÉUSSIE** : 30,086 s |
| 6. Aucun événement d'erreur (canaux réels) | Aucune `PlayerException` — mais échec **silencieux** | **RÉUSSIE** : 0 `stream.error`, y compris après `dispose()` | idem |
| **Verdict moteur** | **FAILED** (×4 exécutions : 3 distant + 1 local) | **PASSED** | **PASSED** |

### Lecture du résultat : hypothèse soutenue

- **H2 confirmée et localisée au moteur WinRT** : machine, fichier, flux,
  résolution, assertions et horloge d'observation sont identiques ; **seul
  le moteur change, seul le verdict change**. C'est la définition d'un
  facteur discriminant : la défaillance est dans `just_audio_windows` 0.2.3
  (WinRT `MediaPlayer` / Media Foundation) dans cet environnement, pas dans
  le harnais ni dans les données.
- **H1 (source/transport distant) définitivement écartée** : libmpv joue le
  **flux CDN réel** de bout en bout (position 1 → 12 s, pause, reprise,
  seek) : réseau, DNS, TLS, redirections et plage HTTP du CDN
  fonctionnent.
- **Pile audio de la machine (hypothèse n° 2, ASIOVADPRO/VB-Cable)
  écartée** : le rendu de libmpv démarre et se stabilise sur la même
  machine et le même périphérique par défaut ; si la pile audio était en
  cause, media_kit échouerait aussi.
- **Conséquence pour la suite** : la condition C4 Windows (lecture MP4/AAC
  réelle, position qui progresse, pause/seek fonctionnels, aucune panne)
  est **satisfaite avec le repli `media_kit`**. Le problème observé n'était
  pas « machine-wide » : il est propre au moteur approuvé. Android reste
  **non exécuté** (reporté par décision du commanditaire — hors périmètre).

### Vérifications hors-lignes après exécution

- `flutter analyze` (23:56:33 UTC) → verbatim : `No issues found! (ran in 5.5s)`.
- Preuve **hors drapeau** : `flutter test integration_test/playback_proof_media_kit_test.dart`
  (23:58:59 → 23:59:24 UTC, `EXIT=0`) → les deux tests `skip` avec leur
  raison, sortie verbatim **intégrale** :

```
00:00 +0: loading C:/AnyProject/AnyMusic/integration_test/playback_proof_media_kit_test.dart
Building Windows application...                                    20,5s
√ Built build\windows\x64\runner\Debug\anymusic.exe
00:00 +0: preuve C4 (media_kit): lecture mp4/aac reelle sur windows
  Skip: LIVE_TESTS absent: preuve media_kit non executee (spec §10)
00:00 +0 ~1: preuve C4 (media_kit): lecture fichier local mp4/aac (zero reseau)
  Skip: LIVE_TESTS absent: preuve media_kit non executee (spec §10)
00:00 +0 ~2: (tearDownAll)
00:00 +0 ~2: All tests skipped.
```

  (La construction publie les DLL natives, mais **aucun** `Player` n'est
  créé et **aucune** requête n'est émise : `MediaKit.ensureInitialized()`
  est sous le drapeau. À la première construction du repli, le plugin
  `media_kit_libs_windows_audio` émet un avertissement CMake **non
  bloquant** — `CMake Warning (dev) … CMakeLists.txt:89
  (add_custom_command) : Exactly one of PRE_BUILD, PRE_LINK, or POST_BUILD
  must be given … Policy CMP0175 is not set` — la construction réussit.)

- Suite complète (23:56:41 → 23:57:04 UTC, `flutter test`, 15 suites dont
  la garde) → verbatim : `00:18 +103: All tests passed!` (exit 0).
  Analyse du rapporteur JSON d'une exécution équivalente
  (23:51:18 → 23:52:23 UTC) : 103 `testDone`, dont **3/3 `success` pour
  `test/player/just_audio_gating_test.dart`** et 0 test sauvé. Par défaut
  `flutter test` n'exécute que `test/**` : les fichiers
  `integration_test/` (preuves vivantes) s'exécutent explicitement, et la
  preuve media_kit y est `skip` hors drapeau — donc **jamais « réussie »
  à vide**.

### Verdict C4 après repli

**Preuve C4 Windows : RÉUSSIE avec le repli `media_kit` 1.2.6 — remote
`PASSED`, local `PASSED`.** L'enchaînement complet est désormais : moteur
approuvé `FAILED` (distant ×3 + local ×1) → contrôle discriminant qui
favorise H2 → repli documenté autorisé puis **réussi**. Le `BLOCKED`
initial de ce document est attribuable à `just_audio_windows` 0.2.3, ni au
réseau, ni au fichier, ni à la machine.

---

## Retrait de just_audio � note du 2026-10-18 (Phase D, t�che 1)

D�cision du commanditaire : **`media_kit` 1.2.6 (+ `media_kit_libs_audio` 1.0.7) devient le moteur audio unique** du projet. `just_audio` 0.10.6 et `just_audio_windows` 0.2.3 sont retir�s de `pubspec.yaml` � aucun des deux n'a pass� la moindre preuve sur cette machine (verdicts FAILED du moteur approuv�, inchang�s ci-dessus).

- Les deux fichiers de preuve historiques du moteur approuv�,
  `integration_test/playback_proof_test.dart` (distant) et
  `integration_test/playback_local_control_test.dart` (contr�le fichier
  local), sont **conserv�s comme documents-evidence** : leur verdict
  enregistr� est inchang�, mais le corps ex�cutable `just_audio` a �t�
  neutralis� (extrait verbatim en commentaire, `skip:` inconditionnel) car
  le moteur n'est plus une d�pendance du projet. Ils ne s'ex�cutent plus
  jamais.
- La garde hors-ligne `test/player/just_audio_gating_test.dart` est
  retendue : un test nomm� `just_audio is fully removed from the
  dependency list` �choue si l'une des deux cl�s r�appara�t dans le
  pubspec (filet de r�gression du retrait).
- Tous les verdicts historiques de ce document (BLOCKED initial, FAILED
  distant -3/�chec local -1, contr�le discriminant favorisant H2, repli
  media_kit R�USSIE) restent **inchang�s** : cette note ne fait que
  consigner le retrait du moteur approuv�.

(Related task: Phase D, task 1 � retrait de just_audio, media_kit devient le moteur unique.)
