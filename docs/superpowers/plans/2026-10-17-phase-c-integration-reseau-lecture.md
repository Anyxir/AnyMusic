# Phase C — Intégration ListenFree et preuve d'écoute Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Brancher AnyMusic sur les endpoints ListenFree réellement confirmés (recherche + navigation + résolution de flux, lecture seule) et prouver une écoute MP4/AAC réelle sur Windows avant toute construction par-dessus le lecteur.

**Architecture:** Couche `data/remote` isolée (client `http.Client` injecté, politiques de repli de base, DTO tolérants mappés vers le domaine), implémentations de `MusicCatalogRepository`/`StreamResolver` dans `data/repositories`, feature Recherche branchée sur les contrats du domaine (Riverpod `AsyncNotifier`), puis preuve d'écoute via `integration_test` sous `just_audio`. `domain/` reste pur — il ne change pas dans ce plan.

**Tech Stack:** Flutter 3.47.6 / Dart 3.13.5 · `http 1.6.0` (MockClient pour les tests) · `flutter_riverpod 3.4.3` · `just_audio 0.10.6` + `just_audio_windows 0.2.3` (option A approuvée, ajoutée en tâche 6) · `go_router 18.1.0` (déjà monté).

**Spec:** `docs/superpowers/specs/2026-10-17-anymusic-design.md` — les executors lisent aussi `docs/LISTENFREE_AUDIT.md` (§3.1 endpoints confirmés, §4 format audio).

**Décisions du commanditaire (2026-10-17) :** exécution directe sans validation intermédiaire de plan ; **preuve Android reportée** (Windows d'abord, décision ensuite) ; **builds de test locaux autorisés** (`flutter build apk --debug`, appbundles, `flutter test -d windows`) à condition qu'**aucun binaire ne soit distribué** ; builds de release/distribution restent interdits sans accord explicite.

## Global Constraints

- **C1 — GET uniquement, aucune écriture distante** : `data/remote/` n'expose que des opérations GET ; aucun `post|put|delete|patch` dans la couche remote (test source qui l'exige).
- **C2 — Requêtes sobres** : un seul appel réseau par opération, **timeout 8 s**, aucune boucle de retry, backoff `1 s × (n+1)` **uniquement sur 429** puis base suivante, annulation des recherches obsolètes. Une seule séquence de repli par opération, puis `Failure`.
- **Bases (ordre exact, audit §6.1)** : `https://backend2.listenfree.in/api` → `https://music-api2.albatross0071.workers.dev/api` → `https://backend.listenfree.in/api` → `https://music-api.albatross0071.workers.dev/api`. Première réponse 2xx gagne.
- **Endpoints = les 10 confirmés seulement** (audit §3.1) : `/search`, `/search/songs`, `/search/artists`, `/songs`, `/songs/{id}`, `/songs/{id}/suggestions`, `/albums`, `/artists/{id}`, `/artists/{id}/songs`, `/playlists`. Tout nouvel endpoint exige une vérification préalable.
- **C3 — Fournisseur derrière abstraction** : `domain/` ne change pas, n'importe ni `http`, ni Drift, ni Flutter (garde `test/architecture/domain_is_pure_test.dart`).
- **Codes de `Failure` utilisés** (déjà définis Phase A) : `no_connection`, `timeout`, `http_###`, `invalid_json`, `incomplete_data`, `rate_limited`, `search_cancelled`, `stream_missing`, `not_found` (les codes `stream_expired`/`codec_unsupported`/`playback_*` sont ceux de la Phase C audio).
- **`MediaStream.container == 'mp4'`** toujours ; qualité lue du libellé (`"320kbps"` → `320`).
- **Dépendances** : liste autorisée Phase A + `just_audio: ^0.10.6` + `just_audio_windows: ^0.2.3` (tâche 6 uniquement). Rien d'autre. Aucun secret en dur.
- **Tests fournisseur** : `bool.fromEnvironment('LIVE_TESTS')` ; sans le flag, les tests live sont **déclarés `skip` avec la raison** (jamais « réussis »).
- **Aucun `flutter build` de release/distribution** ; autorisés : `flutter analyze`, `flutter test`, `flutter test -d windows …`, `flutter build apk --debug` si nécessaire à une preuve, sans distribution.
- TDD : test échouant → implémentation → vert ; `flutter analyze` = `No issues found!` à chaque commit ; staging limité aux fichiers de la tâche (jamais `git add -A`).

## Review Focus

1. **Réponse 200 non-JSON** (cas réel Voxgig : `listenfree.in/api` renvoie le HTML du site) → un corps `text/html` en 2xx doit finir en `invalid_json` et passer à la base suivante, jamais en contenu partiellement mappé. *Test : tâche 1, `client parses html 200 as invalid_json and moves to the next base`.*
2. **Course entre recherches** : une réponse lente d'une saisie antérieure qui arrive après une saisie plus récente ne doit **jamais** remplacer les résultats récents. *Test : tâche 5, `stale response does not overwrite newer results`.*
3. **`downloadUrl` dégradé** : entrée sans `url`, sans libellé, ou URL non `.mp4` → aucune offre de lecture active (`hasPlayableStream` reste faux, `stream_missing`), aucun crash. *Tests : tâches 2 et 4.*
4. **429 borné** : exactement `1 s × (n+1)` une fois puis base suivante ; échec de toutes les bases → `rate_limited`/`timeout`/`no_connection` **sans** seconde séquence (mesure : nombre d'appels par `MockClient` ≤ 4). *Test : tâche 1, `all bases exhausted stops after one fallback sequence`.*
5. **Réseau coupé** (`SocketException`) → `no_connection` et état d'erreur explicite à l'écran, jamais de contenu inventé. *Tests : tâches 3 et 5.*
6. **Preuve d'écoute réelle (C4)** : la position doit **progresser** (pas seulement la source posée), pause puis reprise et seek doivent agir, aucun état `failed`. *Test : tâche 6, exécution vivante en `integration_test`, sortie consignée dans le rapport.*

---

### Task 1: Client ListenFree (repli de bases, timeout, annulation)

**Files:**
- Create: `lib/data/remote/listenfree_api_client.dart`
- Test: `test/data/remote/listenfree_api_client_test.dart`

**Interfaces:**
- Consumes: `lib/core/errors/result.dart` (`Ok`/`Err`), `lib/core/errors/failures.dart` (`Failure` codes).
- Produces: `class ListenFreeApiClient { ListenFreeApiClient({required http.Client client, Duration timeout}); Future<Result<String, Failure>> getJson(String pathAndQuery); }` — corps JSON brut en `Ok`, `Failure` en `Err`. Utilisé par les tâches 2-4. Constante `kListenFreeBases` (les 4 bases, ordre de la spec).

- [ ] **Step 1: Écrire le test échouant**

```dart
group('ListenFreeApiClient', () {
  test('first 2xx base wins and returns the body', () async { /* MockClient: base1 -> 200 {"a":1}; expect Ok('{"a":1}') ; un seul appel total */ });
  test('non-2xx moves to the next base in spec order', () async { /* base1 -> 500, base2 -> 200; expect Ok ; appels = 2, dans l\'ordre */ });
  test('200 with html body yields invalid_json and moves to the next base', () async { /* base1 -> 200 '<html>…', base2 -> 200 json; expect Ok from base2 */ });
  test('client parses html 200 as invalid_json and moves to the next base', () async { /* toutes les bases -> 200 html; expect Err(code: 'invalid_json') */ });
  test('all bases exhausted stops after one fallback sequence', () async { /* 4 bases -> 500; expect Err http_500 ; compteur d\'appels == 4 (pas de 5e) */ });
  test('429 waits 1s x (n+1) then tries the next base', () async { /* base1 -> 429; mesurer que la base2 n\'est appelée qu\'après >= 1 s (fake clock si injecté, sinon mesure d\'horloge réelle avec 1 s) ; appels == 2 */ });
  test('timeout maps to timeout failure', () async { /* client qui ne répond pas, timeout court injecté; expect Err code 'timeout' */ });
  test('socket error maps to no_connection', () async { /* MockClient qui throw SocketException('x'); expect Err code 'no_connection' */ });
});
```

- [ ] **Step 2: Lancer le test, vérifier l'échec**

Run: `flutter test test/data/remote/listenfree_api_client_test.dart`
Expected: FAIL (classe introuvable / non importable).

- [ ] **Step 3: Implémenter `ListenFreeApiClient`**

Ordre de traitement par base : appeler une seule fois ; si `SocketException` → `Err(no_connection)` (toutes bases testées ? non : la coupure réseau est globale, on sort) ; si timeout → base suivante puis `Err(timeout)` à la fin ; `!response.statusCode.inRange(200,299)` → 429 : backoff `1 s × (n+1)` puis base suivante, autre statut → base suivante ; corps non parsable en JSON ou `!success == true` → `invalid_json`, base suivante ; séquence unique (boucle bornée à 4 itérations), puis le `Failure` le plus spécifique collecté. `pathAndQuery` est préfixé par la base courante. Le code ne contient que `client.get(...)` (aucun verbe d'écriture).

- [ ] **Step 4: Lancer le test, vérifier le vert**

Run: `flutter test test/data/remote/listenfree_api_client_test.dart`
Expected: PASS (tous).

- [ ] **Step 5: Commit**

```powershell
git add lib/data/remote/listenfree_api_client.dart test/data/remote/listenfree_api_client_test.dart
git commit -m "feat(data): client ListenFree a repli de bases, timeout 8s et annulation"
```

---

### Task 2: DTO et mapping DTO → domaine

**Files:**
- Create: `lib/data/remote/dto/song_dtos.dart`, `lib/data/remote/dto/artist_dtos.dart`, `lib/data/remote/dto/album_dtos.dart`
- Create: `lib/data/remote/mappers.dart`
- Test: `test/data/remote/mappers_test.dart`

**Interfaces:**
- Consumes: modèles domaine `Song`, `MediaStream`, `SearchPage`, `ArtistDetail`, `AlbumDetail` (Phase A, inchangés).
- Produces: `SearchPage mapSearchSongsPage(Map<String, dynamic> json)` · `Song mapSong(Map<String, dynamic> json)` · `List<Song> mapSongList(dynamic data)` · `ArtistDetail mapArtist(Map<String, dynamic> json, List<Song> topSongs)` · `AlbumDetail mapAlbum(Map<String, dynamic> json)` · `Map<String, dynamic> mapSongDetail(...)` → `Song`. Chaque mapping lève `FormatException` sur structure corrompue (le repo la convertit en `invalid_json`/`incomplete_data`).

- [ ] **Step 1: Écrire le test échouant** (corps JSON = exemples réels de l'audit §3.1 et §4)

```dart
group('DTO -> domaine (audit réel)', () {
  test('search songs happy path maps the real example', () async {
    // JSON: {"success":true,"data":{"total":87,"start":0,"results":[{"id":"WQhKX4KX","name":"Skyfall","type":"song","year":"2012","duration":286,"language":"english","url":"https://www.jiosaavn.com/…","album":{"id":"17551313","name":"Skyfall"},"artists":{"primary":[{"id":"610905","name":"Adele"}]},"image":[{"quality":"500x500","url":"https://c.saavncdn.com/…"}],"downloadUrl":[…]}]}}
    // attendu: page.total == 87, page.page == 0, song.id 'WQhKX4KX', title 'Skyfall', artists == ['Adele'], albumName 'Skyfall', durationSeconds 286
  });
  test('downloadUrl maps to MediaStream with container mp4 and parsed quality', () {
    // downloadUrl: quality "320kbps", url "..._320.mp4" -> qualityLabel '320kbps', bitrateKbps 320, container 'mp4'
  });
  test('missing optional fields map to null without throwing', () { /* résultat sans album, sans image, sans duration, sans downloadUrl -> champs null, hasPlayableStream false */ });
  test('unknown fields are ignored', () { /* champ "extraField" présent -> aucune exception */ });
  test('song without id or name throws FormatException', () { /* results[{}] -> FormatException */ });
  test('entry without downloadUrl url maps to no playable stream', () { /* downloadUrl: [{}] -> List vide, hasPlayableStream false */ });
  test('artist happy path maps bio and top songs', () { /* GET /artists/{id} -> name, bio, topSongs */ });
  test('album happy path maps songs list', () { /* GET/albums -> id, name, songs[] */ });
});
```

- [ ] **Step 2: Lancer le test, vérifier l'échec**

Run: `flutter test test/data/remote/mappers_test.dart`
Expected: FAIL (import inexistant).

- [ ] **Step 3: Implémenter les DTOs et `mappers.dart`**

DTOs : classes finales avec constructeurs `const`, champs `nullable` sauf `id`/`name` (stricts), parse depuis `Map<String, dynamic>` tolérant aux clés absentes (`as String?`, casts nullables), parsing `duration` `String|int → int?`. Mapping : `artists.primary[*].name → List<String>`, `image[quality=='500x500'|0].url → coverUrl`, `downloadUrl[*] → MediaStream(url, qualityLabel, bitrateKbps: int.tryParse(quality.replaceAll('kbps','')), container: 'mp4')`, `total/start → SearchPage(page: start ~/ limitEffectif)` — si `start < 0` (constaté artistes : `start:-1`) → `page: 0`.

- [ ] **Step 4: Lancer le test, vérifier le vert**

Run: `flutter test test/data/remote/mappers_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add lib/data/remote/dto lib/data/remote/mappers.dart test/data/remote/mappers_test.dart
git commit -m "feat(data): DTOs et mapping DTO vers domaine pour les reponses reelles"
```

---

### Task 3: Repository catalogue (6 opérations)

**Files:**
- Create: `lib/data/repositories/music_catalog_repository_impl.dart`
- Test: `test/data/repositories/music_catalog_repository_test.dart`

**Interfaces:**
- Consumes: `ListenFreeApiClient.getJson` (tâche 1), `mappers.dart` (tâche 2), contrat `MusicCatalogRepository` (Phase A, inchangé).
- Produces: `class ListenFreeMusicCatalogRepository implements MusicCatalogRepository { ListenFreeMusicCatalogRepository(this._client); }` — les 6 signatures du contrat, retours `Result<T, Failure>`.

- [ ] **Step 1: Écrire le test échouant** (MockClient branché dans `ListenFreeApiClient`)

```dart
group('ListenFreeMusicCatalogRepository', () {
  test('search uses /search/songs with query and page', () async { /* 200 réel -> Ok(SearchPage); vérifie l\'URL appelée contient /search/songs?query=adele */ });
  test('song maps the real detail shape', () async { /* 200 {"success":true,"data":[{...downloadUrl...}]} -> Ok(Song) */ });
  test('404 maps to http_404', () async { /* 404 -> Err code 'http_404' */ });
  test('rate limited maps to rate_limited', () async { /* 429 sur toutes les bases -> Err 'rate_limited' */ });
  test('socket error maps to no_connection', () async { /* SocketException -> Err 'no_connection' */ });
  test('corrupt json maps to invalid_json', () async { /* 200 "{not json" -> Err 'invalid_json' */ });
  test('missing required field maps to incomplete_data', () async { /* results[{}] -> Err 'incomplete_data' */ });
  test('artist songs paginates with page param', () async { /* 200 data.songs -> Ok(List<Song>), URL contient page=2 */ });
  test('contract exposes no write operations', () async { /* lecture source du fichier: aucun post/put/delete/patch */ });
});
```

- [ ] **Step 2: Lancer le test, vérifier l'échec**

Run: `flutter test test/data/repositories/music_catalog_repository_test.dart`
Expected: FAIL (classe introuvable).

- [ ] **Step 3: Implémenter `ListenFreeMusicCatalogRepository`**

Chaque opération : `getJson(path)` → en `Err`, propage tel quel ; en `Ok(body)` : decode JSON (échec → `Err(invalid_json)`) ; navigue vers la vraie clé (`data.results`, `data.songs`, `data[0]` pour `/songs/{id}` — le détail renvoie un **tableau**) ; mapping (exception → `Err(incomplete_data)`). 404 → `NotFoundFailure` (`not_found`). Garantie : une seule requête réseau par opération (le repli de base est interne au client et borné).

- [ ] **Step 4: Lancer le test, vérifier le vert**

Run: `flutter test test/data/repositories/music_catalog_repository_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add lib/data/repositories/music_catalog_repository_impl.dart test/data/repositories/music_catalog_repository_test.dart
git commit -m "feat(data): repository catalogue ListenFree sur les six operations du contrat"
```

---

### Task 4: Résolveur de flux

**Files:**
- Create: `lib/data/repositories/stream_resolver_impl.dart`
- Test: `test/data/repositories/stream_resolver_test.dart`

**Interfaces:**
- Consumes: `ListenFreeApiClient` (tâche 1), mappers (tâche 2), contrat `StreamResolver` (Phase A).
- Produces: `class ListenFreeStreamResolver implements StreamResolver { ListenFreeStreamResolver(this._client); Future<Result<MediaStream, Failure>> resolve(Song song); }`

- [ ] **Step 1: Écrire le test échouant**

```dart
group('ListenFreeStreamResolver', () {
  test('resolves the song detail to the highest bitrate mp4 stream', () async {
    // downloadUrl 12/48/96/160/320 kbps (audit §4) -> Ok(mediaStream) avec bitrateKbps 320, container 'mp4', url se termine par .mp4
  });
  test('entry without url is skipped and missing all yields stream_missing', () async { /* downloadUrl [{}] -> Err 'stream_missing' */ });
  test('non mp4 urls are rejected -> stream_missing', () async { /* url ".m3a" partout -> Err 'stream_missing' */ });
  test('song detail 404 maps to not_found', () async { /* 404 -> Err 'not_found' */ });
  test('network failure maps to no_connection', () async { /* SocketException -> Err 'no_connection' */ });
  test('resolve result exposes hasPlayableStream true', () async { /* Ok -> result.value.hasPlayableStream == true */ });
});
```

- [ ] **Step 2: Lancer le test, vérifier l'échec**

Run: `flutter test test/data/repositories/stream_resolver_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implémenter `ListenFreeStreamResolver`**

`resolve` appelle `/songs/{song.id}` via le client, mappe les `downloadUrl`, **filtre** les entrées sans `url` valide ou sans extension `.mp4`, trie par `bitrateKbps` décroissant, retourne la meilleure ; liste vide → `Err(StreamFailure(missing))` (`stream_missing`). Une seule requête réseau.

- [ ] **Step 4: Lancer le test, vérifier le vert**

Run: `flutter test test/data/repositories/stream_resolver_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```powershell
git add lib/data/repositories/stream_resolver_impl.dart test/data/repositories/stream_resolver_test.dart
git commit -m "feat(data): resolution de flux mp4 avec repli de qualite et garde stream_missing"
```

---

### Task 5: Feature Recherche (states, annulation, wiring)

**Files:**
- Create: `lib/features/search/search_controller.dart`, `lib/features/search/search_view.dart`
- Modify: `lib/app/shell/app_shell.dart` (l'écran placeholder devient `SearchView` — vérifier que `Key('shell-content')` et les clés `nav-*` sont conservés)
- Test: `test/features/search/search_controller_test.dart`, `test/features/search/search_view_test.dart`

**Interfaces:**
- Consumes: `MusicCatalogRepository` (contrat Phase A, injecté — le provider accepte une surcharge pour les tests), `StateView`, `AnymusicTokens`.
- Produces: `@riverpod`-free, hand-written : `class SearchController extends AsyncNotifier<SearchResults>` avec `Future<void> query(String value)` ; état : `AsyncValue<SearchResults>` où `SearchResults{String query, SearchPage page}`. L'écran expose `Key('search-field')` sur le `TextField` et `Key('search-error')`/`Key('search-empty')` sur les états.

- [ ] **Step 1: Écrire les tests échouants**

```dart
// search_controller_test.dart
test('query loads results', () async { /* fake repo Ok(1 song) -> state AsyncData, results visibles */ });
test('empty result shows empty state data', () async { /* Ok(page vide) -> state avec 0 chanson */ });
test('failure surfaces the failure code', () async { /* Err(no_connection) -> state AsyncError contenant 'no_connection' */ });
test('stale response does not overwrite newer results', () async { /* fake repo dont la 1re réponse arrive APRES la 2e (completer manuellement les Completers) -> état final = résultats de la 2e requête */ });
test('obsolete query is cancelled', () async { /* fake repo qui enregistre les CancelToken: l'ancien token est annulé quand une nouvelle saisie arrive */ });

// search_view_test.dart
test('typing shows loading then results', () async { /* pump avec repo lent -> StateView.loading puis résultats */ });
test('error state shows message and retry invokes repository once', () async { /* Err -> [search-error] visible, tap retry -> 1 appel */ });
test('no results shows empty state', () async { /* page vide -> [search-empty] */ });
test('offline shows explicit error, never invented content', () async { /* Err(no_connection) -> texte d'erreur, aucun titre inventé */ });
```

- [ ] **Step 2: Lancer les tests, vérifier l'échec**

Run: `flutter test test/features/search`
Expected: FAIL (fichiers inexistants).

- [ ] **Step 3: Implémenter `SearchController` + `SearchView`**

`query()`: incrémente un compteur de génération ; le `Completer/Future` d'une génération antérieure est ignoré à la résolution (`if (generation != current) return;`) **et** son appel repository reçoit l'ordre d'annulation via le jetet du contrat (le contrat `search` est inchangé : l'annulation est portée par le contrôleur qui ignore la réponse périmée ; le jetet `CancelToken` vit dans le contrôleur et n'est exposé qu'aux tests). Anti-`\u2026` : debounce réel de 250 ms mesuré par `pump(Duration(milliseconds: 250))`. Vue : `TextField` (`[search-field]`), `AsyncValue.when` → `StateView.loading/error/empty` + liste des chansons. Le repository vient d'un `Provider` surchargeable (`searchRepositoryProvider`), branché sur `ListenFreeMusicCatalogRepository` en production — le wiring de production est dans cette tâche (composition `main.dart`/bootstrap : override explicite ou provider par défaut construisant le client).

- [ ] **Step 4: Lancer les tests, vérifier le vert**

Run: `flutter test test/features/search`
Expected: PASS. Puis `flutter test` (suite complète) et `flutter analyze`.

- [ ] **Step 5: Commit**

```powershell
git add lib/features/search lib/app/shell/app_shell.dart lib/main.dart test/features/search
git commit -m "feat(search): recherche reelle avec etats, debounce et anti-reponse-perimee"
```

---

### Task 6: Moteur audio et preuve d'écoute Windows (C4)

**Files:**
- Modify: `pubspec.yaml` (+ `just_audio: ^0.10.6`, `just_audio_windows: ^0.2.3`)
- Create: `integration_test/playback_proof_test.dart`
- Test: `test/player/just_audio_gating_test.dart` (garde: les dépendances attendues sont présentes, `LIVE_TESTS` respecté)

**Interfaces:**
- Consumes: `ListenFreeStreamResolver` (tâche 4), `JustAudioPlayer` de `package:just_audio`.
- Produces: preuve exécutable : `flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_proof_test.dart`. Résultat consigné dans `docs/phase-c/PLAYBACK_PROOF.md`.

- [ ] **Step 1: Écrire le test échouant (gating)**

```dart
test('audio dependencies are declared as approved', () {
  // lit pubspec.yaml: contient "just_audio: ^0.10.6" et "just_audio_windows: ^0.2.3", et rien d'autre hors allowlist
});
test('live proof test is skipped without LIVE_TESTS', () {
  // bool.fromEnvironment('LIVE_TESTS') == false -> le fichier de preuve se déclare skip (assert sur la constante partagée)
});
```

- [ ] **Step 2: Lancer le test, vérifier l'échec**

Run: `flutter test test/player/just_audio_gating_test.dart`
Expected: FAIL (dépendances absentes du pubspec).

- [ ] **Step 3: Ajouter les dépendances approuvées**

`flutter pub add just_audio:0.10.6 just_audio_windows:0.2.3` (cadré exact) — puis vérifier `pubspec.lock`.

- [ ] **Step 4: Lancer le test, vérifier le vert**

Run: `flutter test test/player/just_audio_gating_test.dart`
Expected: PASS.

- [ ] **Step 5: Écrire la preuve d'écoute (integration_test)**

```dart
// integration_test/playback_proof_test.dart — ignoré sans --dart-define=LIVE_TESTS=true
// 1. resolve(WQhKX4KX) contre l'API réelle (1 appel) -> Ok(MediaStream, container 'mp4')
// 2. AudioPlayer().setUrl(stream.url) sans exception d'état failed
// 3. position après >= 3 s de lecture réelle : position > 1 s (l'horloge avance vraiment)
// 4. pause() -> PositionStream s'arrête (position stable sur 2 mesures), reprise -> reprend
// 5. seek(30 s) -> position proche de 30 s (|p - 30| < 5)
// 6. aucune exception, aucun état PlayerState.processingState == failed
```

- [ ] **Step 6: Exécuter la preuve (réseau réel + Windows)**

Run: `flutter test -d windows --dart-define=LIVE_TESTS=true integration_test/playback_proof_test.dart`
Expected: PASS — sortie réelle consignée dans `docs/phase-c/PLAYBACK_PROOF.md` (commande, horodatage, débit observé, durée, verdict). **Échec** → rapport `BLOCKED` : bascule documentée `media_kit` (spec §8.3) + décision du commanditaire, sans installer `media_kit` de lui-même.

- [ ] **Step 7: Commit**

```powershell
git add pubspec.yaml pubspec.lock integration_test test/player docs/phase-c
git commit -m "feat(audio): just_audio approuve et preuve d'ecoute mp4/aac reelle sur windows"
```

---

### Task 7: Tests fournisseur vivants (recherche + résolution + plage)

**Files:**
- Create: `test/live/live_provider_test.dart`

**Interfaces:**
- Consumes: tâches 1, 3, 4 (client, repository, resolver).
- Produces: trois tests vivants gate par `LIVE_TESTS` : (a) recherche réelle `query=adele&limit=1` → ≥ 1 chanson avec id/nom ; (b) résolution réelle `WQhKX4KX` → `MediaStream` `mp4`, 5 bitrates 12/48/96/160/320 ; (c) requête `Range: bytes=0-1023` sur l'URL obtenue → `206` + `content-type: audio/mp4` + `accept-ranges: bytes`.

- [ ] **Step 1: Écrire les tests vivants (skip sans flag)**

```dart
final live = bool.fromEnvironment('LIVE_TESTS');
void main() {
  test('live: search returns a real song', () async { ... }, skip: !live ? 'non exécuté: LIVE_TESTS absent' : false);
  test('live: resolve yields five mp4 bitrates', () async { ... }, skip: !live ? ... : false);
  test('live: range request returns 206 audio/mp4', () async { ... }, skip: !live ? ... : false);
}
```

- [ ] **Step 2: Vérifier les deux états**

Run 1: `flutter test test/live/live_provider_test.dart` → 3 `skipped` avec raison (jamais « réussi »).
Run 2: `flutter test --dart-define=LIVE_TESTS=true test/live/live_provider_test.dart` → 3 PASS (réseau réel, 3 appels au total).

- [ ] **Step 3: Consigner et commit**

Les sorties des deux exécutions sont copiées dans `docs/phase-c/LIVE_TESTS.md`.

```powershell
git add test/live docs/phase-c/LIVE_TESTS.md
git commit -m "test(live): recherche, resolution et plage vivantes gatees par LIVE_TESTS"
```

---

### Task 8: Documentation de phase et vérification finale

**Files:**
- Create: `docs/phase-c/PHASE_C_REPORT.md`
- Modify: `docs/ARCHITECTURE.md` (état réel : `data/remote`, `data/repositories`, feature recherche, preuve d'écoute), `README.md` (état du projet)

**Interfaces:**
- Consumes: les 7 tâches précédentes (résultats réels).
- Produces: rapport de phase avec les commandes et sorties réelles.

- [ ] **Step 1: Exécuter la vérification complète**

Run et consigner les sorties réelles : `flutter analyze` ; `flutter test` (toute la suite, y compris les tests `skip` et leur raison) ; `flutter test --dart-define=LIVE_TESTS=true test/live/` ; `git status --porcelain` ; grep `lib/` : aucun `post|put|delete|patch` ; `pubspec.lock` : versions des 7 dépendances ; aucun artefact de build distribué.

- [ ] **Step 2: Mettre à jour la documentation**

`ARCHITECTURE.md` et `README.md` : état réel (recherche branchée sur l'API confirmée, preuve Windows consignée, Android reporté, aucun pari légal nouveau — le bloc légal reste intact et verbatim). Aucun TODO/TBD, aucune fonctionnalité revendiquée qui n'existe pas (favoris/playlists/lecteur complet toujours absents = Phase D).

- [ ] **Step 3: Rédiger `PHASE_C_REPORT.md`**

Commande → sortie réelle → PASS/FAIL pour chaque contrainte de ce plan (Global Constraints + les 6 Review Focus), y compris le verdict de la preuve d'écoute et la mention « preuve Android non exécutée (reportée par décision du commanditaire) ».

- [ ] **Step 4: Commit**

```powershell
git add docs/phase-c docs/ARCHITECTURE.md README.md
git commit -m "docs(phase-c): rapport de phase et etat reel apres integration"
```

---

## Self-review (writing-plans)

1. **Couverture spec** : §6.1 client+repli → T1 ; §6.2 DTO+mapping → T2 ; §6.3 erreurs → T1/T3 ; §5.1 contrats (inchangés, implémentés) → T3/T4 ; §2.1 recherche réelle → T5 ; §8.3+C4 preuve Windows → T6 (Android reporté, décision tracée) ; §10 tests fournisseur gate → T7 ; §11/C5 bloc légal → T8 (verbatim) ; §12 critères → T8. Gap assumé : paramètres « Source musicale » → Plan 3 (phase D, hors périmètre C).
2. **Granularité** : chaque étape = une action vérifiable (test → run → code → run → commit).
3. **Cohérence de types** : `getJson → Result<String, Failure>`, `resolve → Result<MediaStream, Failure>`, contrats `MusicCatalogRepository` repris à l'identique de la Phase A ; `searchRepositoryProvider` nommé de façon unique en T5.
4. **Review Focus** : 6 lignes, chacune portée par un test nommé dans sa tâche.
5. **Proportion** : blocs de code limités aux assertions de test ; les corps d'implémentation sont décrits en comportement, pas transcrits.
