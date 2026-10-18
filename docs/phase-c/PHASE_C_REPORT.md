# Rapport de phase — Phase C : intégration ListenFree et preuve d'écoute

- **Date du rapport** : 2026-10-18 (horodatages UTC machine).
- **Branche** : `phase-a-b` — base de phase `dd41c43` (plan), état avant la rédaction de ce rapport : `ed1c452`, arbre propre. **Addendum de clôture en §9** : verdicts de revue postérieurs à la rédaction et fix-round 2 (`0c773de` + `8c83080`).
- **Plan** : `docs/superpowers/plans/2026-10-17-phase-c-integration-reseau-lecture.md` (8 tâches).
- **Spécification** : `docs/superpowers/specs/2026-10-17-anymusic-design.md` (§6 remote, §8.1/8.3 moteur + preuves, §10 tests).
- **Preuves détaillées** : `docs/phase-c/PLAYBACK_PROOF.md` (tâche 6), `docs/phase-c/LIVE_TESTS.md` (tâche 7).
- **Ce rapport n'a émis aucune requête réseau** ; aucune commande de ce rapport n'a défini `LIVE_TESTS` (la dépense réseau de la phase est consommée par les tâches 6 et 7, leurs sorties sont consignées et citées ci-dessous).

## 1. Périmètre et méthode

Plan de 8 tâches exécutées en TDD (test rouge → implémentation → vert, `flutter analyze` = `No issues found!` à chaque commit), **un implémentateur + un revueur par tâche**, staging limité aux fichiers de la tâche (jamais `git add -A`), décisions du commanditaire tracées dans le ledger `.superpowers/sdd/2026-10-17-phase-c-integration-reseau-lecture/progress.md` :

- exécution directe sans validation intermédiaire de plan ;
- tâches parallélisées uniquement sur ensembles de fichiers disjoints (vagues A/B : tâches 1+2 puis 3+4) ; **tâches vivantes sérialisées** (jamais deux exécutions réseau réel en parallèle, C2) ;
- **preuve Android reportée** (Windows d'abord) — décision commanditaire (plan, « Décisions du commanditaire », et `progress.md` ruling) ;
- builds de test locaux autorisés, **aucun binaire distribué**, aucun build de release exécuté ;
- bascule `media_kit` (repli documenté spec §8.1/§8.3) installée **uniquement après accord explicite** du commanditaire, suite à l'échec reproductible du moteur approuvé.

## 2. Synthèse par tâche

Verdicts tels qu'enregistrés dans `progress.md` (le registre fait foi). À la date de rédaction, les revues de T6 (preuve `media_kit`) et T7 étaient encore « EN COURS » au registre — **elles se sont clôturées ensuite : APPROVED toutes les deux** (consignées en §9, addendum de clôture) ; les verdicts de la colonne n'ont pas été réécrits a posteriori pour préserver le contexte de rédaction.

| Tâche | Commit(s) | Verdict enregistré | Preuve (fichier relu) |
|---|---|---|---|
| T1 — Client ListenFree (repli 4 bases, timeout 8 s, annulation) | `c34a159` | `DONE_WITH_CONCERNS` ; revue **Approved** avec 1 Important (Retry-After non borné vs C2) + minors → **Important corrigé** au round 1 (`9741bc0`) | `.superpowers/sdd/2026-10-17-phase-c-integration-reseau-lecture/task-1-report.md`, `task-1-15af838..c34a159.md` |
| T2 — DTO + mapping DTO→domaine | `15af838` | `DONE` ; revue **Needs fixes** (le mapping attachait `resolvedStream`, contraire au contrat domaine) → **corrigé** (`9741bc0`) | `task-2-report.md`, `fix-round-1-report.md` |
| T3 — Repository catalogue (6 opérations) | `e9a505b` | `DONE` ; revue **Needs fixes** (hazard cross-task dans un test) → **corrigé** (`9741bc0`) | `task-3-report.md`, `fix-round-1-report.md` |
| T4 — Résolveur de flux mp4 | `f56d35e` | `DONE` ; revue **Approved** (minors consignés) | `task-4-report.md` |
| T5 — Feature Recherche (states, debounce, anti-réponse-périmée, wiring) | `6237947` | `DONE_WITH_CONCERNS` (déviation de liste de fichiers assumée : délégation `search_screen.dart` → `SearchView`) ; revue **Approved** | `task-5-report.md` |
| Round de correction 1 | `9741bc0` | **Re-revue APPROVED** (findings A/B corrigés, RED réel 5 échecs puis 89/89) | `fix-round-1-report.md` |
| T6 — Moteur audio + preuve d'écoute Windows (C4) | `933344a` + `1c5c92e` (just_audio) ; `21a5e8d` + `ab8dd7e` (contrôle fichier local + cache) ; `ee034eb` + `d1372de` (repli media_kit + registre plugins) | Preuve moteur approuvé **FAILED → BLOCKED** ; contrôle local **FAILED** (H2 favorisée) ; repli `media_kit` autorisé puis preuve **PASSED (remote + local)** — C4 Windows satisfaite par repli documenté | `docs/phase-c/PLAYBACK_PROOF.md`, `control-report.md`, `media-kit-proof-report.md` |
| T7 — Tests fournisseur vivants | `ed1c452` | `DONE` : sans drapeau 3 `skip` (0 requête), avec drapeau 3 PASS en **exactement 3 requêtes** (budget observé) ; revue « EN COURS » à la rédaction → **clôturée APPROVED**, fix important (tolérance de sous-ensemble de bitrates) corrigé en fix-round 2 — voir §9 | `docs/phase-c/LIVE_TESTS.md`, `task-7-report.md` |
| T8 — Documentation de phase (ce rapport) | `6707a83` + addendum §9 | `DONE_WITH_CONCERNS` (écart 11 vs 15/16 mineurs signalé ; verdicts de revue alors en cours) | `task-8-report.md` |

## 3. Vérifications finales — commandes et sorties réelles (re-exécutées pour ce rapport)

### 3.1 `flutter analyze` — PASS

```
> flutter analyze            # exécuté 2026-10-18 00:23:25 → 00:23:35 UTC, exit 0
Analyzing AnyMusic...
No issues found! (ran in 6.2s)
```

### 3.2 `flutter test` (suite complète, hors-ligne) — PASS

```
> flutter test               # exécuté 2026-10-18 00:23:41 → 00:23:57 UTC, exit 0
00:02 +66 ~2: C:/AnyProject/AnyMusic/test/live/live_provider_test.dart: live: range request returns 206 audio/mp4
  Skip: non exécuté: LIVE_TESTS absent
… (suite complète, flux régulier, aucun échec) …
00:07 +103 ~3: All tests passed!
```

**103 tests passent, 3 sont sautés** — les 3 sauts sont exactement `test/live/live_provider_test.dart`, chacun avec la raison `non exécuté: LIVE_TESTS absent`. Aucun test vivant n'est rapporté « réussi » sans drapeau. (Les fichiers `integration_test/` ne sont pas inclus dans `flutter test` par défaut ; exécutés hors drapeau lors de la tâche 6, ils se déclarent `skip` avec leur raison — sorties consignées `PLAYBACK_PROOF.md`.)

### 3.3 Fichier vivant seul, hors drapeau — 3 `skip`, 0 requête

```
> flutter test test/live/live_provider_test.dart    # exécuté 2026-10-18 00:24:16 → 00:24:20 UTC, exit 0
00:00 +0: loading C:/AnyProject/AnyMusic/test/live/live_provider_test.dart
00:00 +0: live: search returns a real song
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~1: live: resolve yields five mp4 bitrates
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~2: live: range request returns 206 audio/mp4
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~3: All tests skipped.
```

### 3.4 État du dépôt et artefacts

```
> git status --porcelain     # 2026-10-18, avant staging — vide (arbre propre)
> git ls-files build         # (aucune sortie : aucun artefact de build suivi par git)
```

Aucun `flutter build` de release/distribution n'a été exécuté cette phase ; aucun binaire n'a été distribué (rulings `progress.md`, contrainte C7).

### 3.5 C1 — aucun verbe d'écriture dans `lib/`

```
> Select-String -Path lib\**\*.dart -Pattern "(?i)\.(post|put|delete|patch)\s*\("
(aucune occurrence)
```

Plus la garde de contrat côté repository : `ListenFreeMusicCatalogRepository contract exposes no write operations` — vert dans la suite (tâche 3).

### 3.6 Versions verrouillées des 7 dépendances (`pubspec.lock`, relu à `ed1c452`)

| Paquet | Version | Rôle |
|---|---|---|
| `flutter_riverpod` | 3.4.3 | direct main |
| `http` | 1.6.0 | direct main (client injecté, `MockClient` en test) |
| `just_audio` | 0.10.6 | direct main — moteur approuvé (tâche 6) |
| `just_audio_windows` | 0.2.3 | direct main — implémentation WinRT (tâche 6) |
| `media_kit` | 1.2.6 | direct main — repli documenté (spec §8.1/§8.3, accord commanditaire) |
| `media_kit_libs_audio` | 1.0.7 | direct main — natives du repli |
| `integration_test` | 0.0.0 (`source: sdk`) | direct **dev** — support de la preuve sur appareil (voir §5 : ratification requise) |

Aucune autre dépendance n'a été ajoutée en Phase C.

### 3.7 Extrait des deux exécutions T7 (telles que consignées `docs/phase-c/LIVE_TESTS.md`)

Exécution 1 — **sans** le drapeau (2026-10-18, par la tâche 7) :

```text
00:00 +0: loading C:/AnyProject/AnyMusic/test/live/live_provider_test.dart
00:00 +0: live: search returns a real song
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~1: live: resolve yields five mp4 bitrates
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~2: live: range request returns 206 audio/mp4
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~3: All tests skipped.
WALL_CLOCK_SECONDS=4.35
```

Exécution 2 — avec `--dart-define=LIVE_TESTS=true` (par la tâche 7 ; **non re-exécutée ici** — la dépense réseau de la phase est consommée, la sortie consignée fait foi) :

```text
00:00 +0: loading C:/AnyProject/AnyMusic/test/live/live_provider_test.dart
00:00 +0: live: search returns a real song
[live:search] requêtes: [GET https://backend2.listenfree.in/api/search/songs?query=adele&page=0&limit=10]
[live:search] total=87, première chanson: WQhKX4KX "Skyfall" [Adele]
00:00 +1: live: resolve yields five mp4 bitrates
[live:resolve] requêtes: [GET https://backend2.listenfree.in/api/songs/WQhKX4KX]
[live:resolve] flux retenu: 320kbps (320 kbps, mp4)
[live:resolve] débits observés: {12, 48, 96, 160, 320} (audit §4: {12, 48, 96, 160, 320})
00:01 +2: live: range request returns 206 audio/mp4
[live:range] GET Range: bytes=0-1023 → 206, content-type: audio/mp4, accept-ranges: bytes, corps: 1024 octets
00:01 +3: All tests passed!
WALL_CLOCK_SECONDS=11.8
```

Exactement **3 requêtes réseau**, toutes sur la première base, aucun repli, aucun 429 (budget C2 observé, §6 ci-dessous).

### 3.8 Extrait de l'exécution de la preuve `media_kit` (tel que consigné `docs/phase-c/PLAYBACK_PROOF.md`)

Commande `flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_proof_media_kit_test.dart`, exécution unique 2026-10-17 23:47:28 → 23:48:26 UTC ; sortie verbatim intégrale dans le fichier de preuve. Extrait des lignes décisives (variante distant, puis verdicts) :

```
[media_kit][distant] flux résolu: 320kbps (320 kbps déclarés, conteneur mp4)
[media_kit][distant] durée lue par le moteur: 286 s (attendu 286 s +/- 5 s)
[media_kit][distant] t+1s: position=0:00:01.170117, buffer=0:04:46.464580, playing=true, …
…
[media_kit][distant] t+12s: position=0:00:12.190135, buffer=0:04:46.464580, playing=true, …
[media_kit][distant] pause: 0:00:12.190135 puis 0:00:12.190135 (stable attendu)
[media_kit][distant] reprise: 0:00:12.190135 -> 0:00:14.240236
[media_kit][distant] après seek(30 s): 0:00:14.240236 puis position retenue 0:00:30.050497
[media_kit][distant] verdict C4: lecture mp4/aac réelle confirmée avec media_kit sur windows
00:17 +1: preuve C4 (media_kit): lecture fichier local mp4/aac (zero reseau)
[media_kit][local] cache local: …anymusic_controle_c4_cache.mp4 (11149065 octets) — aucune requête
…
[media_kit][local] verdict C4: lecture fichier local mp4/aac confirmée avec media_kit sur windows
00:33 +2: All tests passed!
```

0 erreur lecteur : `stream.error` vide à la fin de chaque variante **et** après `dispose()` (assertion du teardown). Les deux lignes mpv de niveau `error` des logs (`property not found _setProperty(osc, 1)`, `lavf: Failed to create file cache.`) sont expliquées dans `PLAYBACK_PROOF.md` : ni événement d'échec, ni effet sur le rendu (tampon atteint 4:46/4:46).

## 4. Saga de la preuve d'écoute (condition C4, spec §8.3)

Chronologie complète, consignée verbatim dans `docs/phase-c/PLAYBACK_PROOF.md` et `progress.md` :

1. **Moteur approuvé `just_audio` 0.10.6 + `just_audio_windows` 0.2.3 (WinRT MediaPlayer)** — 3 exécutions sur le flux CDN réel (Skyfall, 320 kbps) → **FAILED ×3** : `processingState == ready`, durée lue 286 s, mais position **figée à 0** pendant 12 s d'observation, session `Playing` retombant immédiatement, **aucune erreur WinRT** (canal d'erreur du plugin vérifié câblé dans les sources, aucune ligne `Media error:`/`Item error:`, aucun `PlayerException`).
2. **Contrôle discriminant fichier local** (`21a5e8d`) : même moteur, mêmes assertions, lecture depuis un fichier local de **11 149 065 octets** (HTTP 200, durée lue 286 s) → **FAILED à l'identique** (position et bufferedPosition figées à 0 sur 12 s, échec silencieux). **L'hypothèse « source/transport distant (CDN) » est écartée** — le chemin réseau n'est pas en cause.
3. **Relance du contrôle sur la sortie matérielle `Casque (Realtek(R) Audio)` comme périphérique par défaut** → **FAILED à l'identique**. **L'hypothèse « pile audio virtuelle de la machine (ASIOVADPRO/VB-Cable) » est écartée** (source : `progress.md`, ligne « Relance controle sur Casque Realtek … »). Il reste le moteur lui-même.
4. **Le commanditaire autorise le repli documenté** `media_kit` (spec §8.1/§8.3). Installation `media_kit 1.2.6` + `media_kit_libs_audio 1.0.7` (cadrage exact, garde TDD rouge→vert mise à jour).
5. **Preuve `media_kit` : PASSED remote ET local** (exécution unique, 2026-10-17 23:47 UTC) : position **`0:00:01.17 → 0:00:12.19`** en lecture réelle (localement `0:00:00.82 → 0:00:11.85`), **pause figée** (écart 0 ms sur 1,5 s), **reprise +2,05 s** (local +2,09 s), **seek(30 s) → `0:00:30.05`** (local `0:00:30.09`), **0 erreur** lecteur, aucune panne. Mêmes assertions que le moteur approuvé ; seul le moteur change, seul le verdict change.

**Condition C4 (Windows) : satisfaite via le repli documenté** — la spec §8.3 prévoit explicitement « en échec → bascule documentée sur `media_kit` » ; l'échec du moteur approuvé, le contrôle discriminant et la décision du commanditaire sont tracés ci-dessus et verbatim dans `PLAYBACK_PROOF.md`. La défaillance est localisée à `just_audio_windows` 0.2.3 (WinRT/Media Foundation) sur cette machine, **ni le réseau, ni le fichier, ni la pile audio de la machine ne sont en cause** (le CDN réel joue de bout en bout sous libmpv).

**`just_audio` n'a PAS été retiré de l'application** : `just_audio` 0.10.6 et `just_audio_windows` 0.2.3 restent déclarés aux côtés de `media_kit` dans `pubspec.yaml` — les deux moteurs **coexistent pour l'instant**. Aucun moteur n'est câblé dans l'application (`lib/main.dart` ne crée aucun `Player` ; `MediaKit.ensureInitialized()` n'est appelé que dans le harnais de preuve, sous le drapeau `LIVE_TESTS`). **La décision de câblage revient à une phase ultérieure** (`PLAYBACK_PROOF.md`, section « Repli documenté media_kit », paragraphe « Rien d'autre »).

**Preuve Android : NON EXÉCUTÉE — reportée par décision explicite du commanditaire** (plan, « Décisions du commanditaire (2026-10-17) » ; ruling `progress.md` ; `PLAYBACK_PROOF.md`, encadré de tête). Rien n'est prétendu pour Android ; la condition C4 Android reste ouverte (§5).

## 5. Lacunes connues (aucune n'est masquée)

1. **Preuve Android non exécutée** — reportée par décision du commanditaire (Windows d'abord, décision ensuite). C4 Android reste à prouver avant toute construction par-dessus le lecteur sur cette plateforme (spec §8.3).
2. **Coexistence `just_audio` / `media_kit` sans câblage** — les deux moteurs sont déclarés ; le choix du moteur de production et le retrait éventuel de l'autre sont une décision de câblage (Phase D), pas de cette phase.
3. **`integration_test` dans l'allowlist des dépendances de dev de la garde** — ajout package du SDK Flutter pour la preuve ; son inscription à `_allowlistedDevDependencies` **doit être ratifiée par le commanditaire** (note de cadre `PLAYBACK_PROOF.md`, section « Dépendances ajoutées »). Ce n'est pas une extension silencieuse de la liste approuvée.
4. **Minors de revue ouverts** — consignés dans `progress.md` (registre fait foi) sur 5 revues : T1 « 2 minors » (parenthèse listant : `Err(collected!)`, garde 429 morte, test horloge réel < 2 s), T2 : 3 (divergence spec §6.2, précédence topSongs, `data[]` → not_found), T4 : 2 (garde `data.isEmpty` morte, id non encodé en chemin), re-revue round 1 : 3 (typo « attient », retry-after vestigial dans le test repo, `{"success":false}` non testé), T5 : 5 (debounce pinné d'un seul côté, retry avec debounce, `@visibleForTesting` mal placé, `StackTrace.current` fabriqué, `SearchCancelToken` seulement état). **Écart à signaler au contrôleur** : mon brief de tâche évoquait « 11 minors » ; le registre en annonce **15** au total (2+3+2+3+5 ; **16** si l'on compte les 3 items réellement listés pour T1 plutôt que son « 2 minors » annoncé). La source (`progress.md`) l'emporte ; l'écart est signalé ici plutôt que réconcilié de force. Aucun n'affecte un comportement prouvé par la suite.
5. ~~Verdicts de revue T6/T7 non consignés au ledger à la date de ce rapport~~ — **clôturé en §9** : les deux revues se sont terminées **APPROVED** après la rédaction de ce rapport ; le fix-round 2 qui en découle (`0c773de`, `8c83080`) est consigné là-bas.
6. **Paramètres « Source musicale »** (mention fournisseur à l'écran, spec §11) : gap assumé et documenté du plan → Phase D.
7. Critères de terminé de la spec §12 encore ouverts par nature : favoris/playlists persistés, écrans complets, vérification Android — Phases D/E. Aucune fonctionnalité de lecture, de favoris ou de playlist n'est revendiquée ici : elle n'existe pas encore.

## 6. Registre de sobriété réseau (C2) pour la phase

Chaque événement réseau réel de la phase, avec sa source écrite :

| Quand | Qui | Requêtes | Source |
|---|---|---|---|
| 2026-10-17, 3 exécutions | Preuve T6 `just_audio` (remote) | Par exécution : **1 requête catalogue** `GET /songs/WQhKX4KX` (repli borné du client) **puis le flux CDN** ouvert par le lecteur. Aucune boucle, aucun autre endpoint. | `PLAYBACK_PROOF.md`, « Environnement » |
| 2026-10-17 23:21 UTC | Contrôle fichier local (`21a5e8d`) | **2 requêtes** : 1 catalogue + **1 seul GET complet** du flux 320 kbps (HTTP 200, 11 149 065 octets), écrit en `Directory.systemTemp` | `PLAYBACK_PROOF.md`, « Sobriété (C2) » |
| Après `ab8dd7e` | Relances du contrôle | **0 requête** : le cache de 11 149 065 octets est réutilisé (log `aucune requête`) | `PLAYBACK_PROOF.md`, « Contrôle fichier local discriminant » |
| Relance contrôle (contrôleur, sortie `Casque (Realtek(R) Audio)`) | Re-vérification périphérique | **1 GET** (cache absent à ce moment) | `progress.md` |
| 2026-10-17 23:47 UTC | Preuve T6 `media_kit` (remote + local) | **1 exécution réseau** : 1 requête catalogue + le flux CDN ouvert par libmpv ; variante locale : **0 requête** (cache) | `PLAYBACK_PROOF.md`, « Sobriété réseau (C2) » |
| Hors drapeau, à chaque exécution | Preuves vivantes | **0 requête** : `skip` avec raison, corps de test non exécutés | `PLAYBACK_PROOF.md`, `LIVE_TESTS.md` |
| 2026-10-18 | T7 exécution 1 (sans drapeau) | **0 requête** (3 `skip`, aucune ligne `[live:*]`) | `LIVE_TESTS.md` |
| 2026-10-18 | T7 exécution 2 (avec drapeau) | **exactement 3 requêtes** (budget de 3 respecté) : `search/songs?query=adele&page=0&limit=10`, `songs/WQhKX4KX`, `Range: bytes=0-1023` sur l'URL déjà résolue. Toutes sur la première base, aucun repli, aucun 429 | `LIVE_TESTS.md` |
| Compile (pas un service) | Ajout du repli `media_kit` | 1 archive `mpv-dev-…7z` (5 392 413 octets, md5 vérifié par CMake) téléchargée **une fois** par GitHub releases à la compilation Windows — dépendance de compilation, **pas** une requête vers le service (C2 inchangé) | `PLAYBACK_PROOF.md`, « Note de cadre » |
| 2026-10-18 | T8 (ce rapport) | **0 requête** ; aucune commande avec `--dart-define=LIVE_TESTS=true` ; vérifications = `flutter analyze`, `flutter test`, greps, lectures de fichiers | ce rapport, §3 |

Discipline structurelle constatée dans le code et les tests (relu) : timeout 8 s par tentative, backoff `1 s × (n+1)` **uniquement** sur 429 (header `Retry-After` ignoré depuis `9741bc0`), **une seule** séquence de repli bornée à 4 itérations puis `Failure`, annulation des recherches obsolètes. Les tâches vivantes (6, 7) ont été **sérialisées** (ruling `progress.md`) : jamais deux exécutions réseau réel en parallèle.

## 7. Conformité aux contraintes du plan

### 7.1 Global Constraints — commande → sortie réelle → verdict

| Contrainte | Vérification (re-exécutée ou citée) | Verdict |
|---|---|---|
| **C1** GET uniquement, aucune écriture distante | grep `lib/**.dart` sur `.(post\|put\|delete\|patch)(` → aucune occurrence (§3.5) ; test de contrat `contract exposes no write operations` vert | **PASS** |
| **C2** requêtes sobres (1 appel/opération, timeout 8 s, backoff 429 borné, pas de boucle) | registre §6 ; tests T1 (`all bases exhausted stops after one fallback sequence` : 4 appels, pas de 5ᵉ) + round 1 (Retry-After ignoré, `retryAfter == 1 s`) verts | **PASS** |
| 4 bases dans l'ordre exact, première 2xx gagne | `kListenFreeBases` dans `lib/data/remote/listenfree_api_client.dart` (ordre audit §6.1) ; tests `first 2xx base wins`, `non-2xx moves to the next base in spec order` verts ; exécution T7 : 3/3 requêtes sur la première base | **PASS** |
| Endpoints = les 10 confirmés seulement | chemins réels de `lib/data/repositories/*` : `/search/songs`, `/songs/{id}`, `/songs/{id}/suggestions`, `/artists/{id}`, `/artists/{id}/songs`, `/albums` — 6 parmi les 10 confirmés, aucun autre | **PASS** |
| **C3** fournisseur derrière abstraction, `domain/` pur | garde `test/architecture/domain_is_pure_test.dart` vert dans la suite ; le wiring de production est un override de `searchRepositoryProvider` en `main.dart` (la feature ne dépend que des contrats) | **PASS** |
| Codes `Failure` | usage conforme : `invalid_json`, `http_###`, `no_connection`, `timeout`, `rate_limited`, `incomplete_data`, `not_found`, `search_cancelled`, `stream_missing` — chacun porté par un test nommé (T1/T3/T4/T5 ; couverture nommée de tous les mappages erreur→message en §9) | **PASS** |
| `MediaStream.container == 'mp4'`, qualité du libellé | tests T2 (`downloadUrl maps to MediaStream with container mp4 and parsed quality`) et T4 (meilleur bitrate, non-mp4 rejetés) verts ; vivant : `320kbps (320 kbps, mp4)` (§3.7) | **PASS** |
| Dépendances : liste Phase A + `just_audio`/`just_audio_windows` (tâche 6), rien d'autre | §3.6 ; `media_kit`/`media_kit_libs_audio` ajoutés **après accord explicite** du commanditaire (repli spec §8.3) ; garde `test/player/just_audio_gating_test.dart` cadrage exact vert | **PASS** (avec l'accord tracé) |
| Tests fournisseur gate `LIVE_TESTS`, `skip` avec raison, jamais « réussi » à vide | §3.2/§3.3 ; `LIVE_TESTS.md` exécution 1 | **PASS** |
| Aucun build de release/distribution ; staging limité | aucun `flutter build` de distribution ; `git ls-files build` vide (§3.4) ; chaque commit listé en §2 a un staging explicite (rapports de tâches) | **PASS** |
| TDD, `flutter analyze` = `No issues found!` à chaque commit | chaque rapport de tâche consigne rouge→vert ; re-run final §3.1 | **PASS** |

### 7.2 Review Focus (les 6 lignes)

| # | Focus | Preuve (test nommé / exécution) | Verdict |
|---|---|---|---|
| 1 | Réponse 200 non-JSON → `invalid_json`, jamais de contenu partiel | T1 : `client parses html 200 as invalid_json and moves to the next base` (et `200 with html body …`) — verts | **PASS** |
| 2 | Course entre recherches : une réponse périmée ne remplace jamais les résultats récents | T5 : `stale response does not overwrite newer results` + `obsolete query is cancelled` — verts (revue Approved) | **PASS** |
| 3 | `downloadUrl` dégradé → aucune offre de lecture active, aucun crash | T2 : `entry without downloadUrl url maps to no playable stream` / `missing optional fields … hasPlayableStream false` ; T4 : `entry without url is skipped and missing all yields stream_missing`, `non mp4 urls are rejected -> stream_missing` — verts | **PASS** |
| 4 | 429 borné : `1 s × (n+1)` une fois, ≤ 4 appels, pas de seconde séquence | T1 : `all bases exhausted stops after one fallback sequence` (compteur == 4) + round 1 : `failure reports the bounded backoff, not the server Retry-After` — verts | **PASS** |
| 5 | Réseau coupé → `no_connection` + état d'erreur explicite, jamais de contenu inventé | T1/T3 : `socket error maps to no_connection` ; T5 : `offline shows explicit error, never invented content` — verts | **PASS** |
| 6 | Preuve d'écoute réelle (C4) : position qui progresse, pause/seek agissent, aucun `failed` | Exécutions vivantes §4 : `just_audio` FAILED (documenté) → **`media_kit` PASSED remote + local** (position 1,17 s → 12,19 s, pause figée, reprise +2,05 s, seek 30,05 s, 0 erreur) | **PASS** (via repli documenté ; Android non exécuté) |

## 8. État des lieux spec (fin de phase)

- §6.1 client + repli : **livré** (T1). §6.2 DTO + mapping : **livré** (T2). §6.3 erreurs : **livré** (T1/T3, codes portés par des tests).
- §5.1 contrats : **inchangés et implémentés** (`domain/` non modifié cette phase — garde verte).
- §2.1 recherche réelle : **livrée et branchée** (T5, wiring `main.dart`).
- §8.3 + C4 Windows : **satisfaite par repli documenté `media_kit`** ; **Android : non exécuté (reporté par décision du commanditaire)**.
- §10 tests fournisseur : **gate livré** (3 skip hors drapeau / 3 PASS avec drapeau, 3 requêtes).
- §11/C5 bloc légal : **intact** — le bloc légal du `README.md` est conservé mot pour mot (vérifié par empreinte SHA-256 avant/après de la mise à jour documentaire de cette tâche).
- §12 critères de terminé : partiellement satisfaits (recherche et lecture Windows démontrées) ; favoris/playlists, Android et écrans complets restent Phases D/E.

## 9. Addendum de clôture (postérieur à la rédaction de §1–§8)

Rédigé après la fin des revues de T6/T7 et la **revue de branche Phase C** (transverse), pour consigner ce qui s'est clôturé pendant/juste après la rédaction du reste du rapport. Les sections §1–§8 restent le compte rendu de leur date ; ce paragraphe fait foi pour l'état final.

### 9.1 Verdicts de revue de tâche alors encore « en cours »

| Revue | Verdict | Fix qui en découle |
|---|---|---|
| Revue de la preuve `media_kit` (T6, `ee034eb`+`d1372de`) | **APPROVED** — preuve non vacuitée : URL distante réelle, temps réel (12 s mesurées), assertion dure de la progression, historique d'échec `just_audio` intact, sobriété C2 (1 catalogue + 1 flux) | fix-round 2 (`0c773de`) : durée 286 s ± 5 désormais **assertée** (était log-only), hôte CDN journalisé, marqueurs chronologiques (`8c83080`) |
| Revue de T7 (tests vivants, `ed1c452`) | **APPROVED** — gate vérifié empiriquement : 3 `skip`, 0 exécution, 0 requête hors drapeau ; budget 3 requêtes auto-asserté | fix-round 2 (`0c773de`) : bitrates assertés **inconditionnellement** (la branche de tolérance « sous-ensemble » était une leniency inventée), corps == 1024, `limit=10` pinné, gate du fichier de preuve strict |
| Revue de branche Phase C (transverse `2f5ad8b..6707a83`) | **APPROVED** — contraintes globales toutes vertes (GET seul, 10 endpoints, 8 s, backoff 429 borné, `domain/` pur, aucun secret, aucun binaire), cohérence inter-tâches sans dérive, 12 claims du rapport confrontés à la réalité | addendum présent §9 (rapport périmé vs état final) + 2 mineurs corrigés : couverture nommée `search_cancelled` (`test/features/search/search_error_message_test.dart`, 9 tests) et garde incluant le contrôle fichier local (`just_audio_gating_test.dart`) |

### 9.2 Vérifications finales de clôture (re-exécutées, verbatim)

```
> flutter analyze            # exécuté 2026-10-18, exit 0
Analyzing AnyMusic...
No issues found! (ran in 3.8s)

> flutter test               # suite complète, hors-ligne (LIVE_TESTS jamais défini)
00:07 +112 ~3: All tests passed!
```

**112 tests passent, 3 sont sautés** (les 3 sauts = `test/live/live_provider_test.dart`, raison `non exécuté: LIVE_TESTS absent`). Le passage de 103 à 112 vient des 9 tests de couverture nommée des mappages erreur→message (§9.1). Aucune requête réseau émise lors de ces exécutions ; arbre propre après le commit de clôture.

### 9.3 Lacunes inchangées

Toutes les lacunes de §5 restent ouvertes et **inchangées** par cet addendum : preuve Android non exécutée (reportée), coexistence `just_audio`/`media_kit` sans câblage (décision Phase D), ratification de `integration_test` dans l'allowlist dev de la garde **toujours à prononcer par le commanditaire**, écart 11 vs 15/16 sur le compte de mineurs (registre fait foi), paramètres « Source musicale » et critères spec §12 restants en Phases D/E.
