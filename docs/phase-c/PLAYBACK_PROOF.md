# Preuve d'écoute MP4/AAC réelle sur Windows (C4) — Phase C, tâche 6

> **Verdict : PREUVE ÉCHOUÉE → `BLOCKED`** — le moteur approuvé
> `just_audio` 0.10.6 + `just_audio_windows` 0.2.3 (WinRT MediaPlayer) ne
> fait pas progresser la position sur le flux réel ListenFree dans cet
> environnement. Aucun repli n'a été installé : la bascule documentée
> `media_kit` (spec §8.3) exige une décision du commanditaire.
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
