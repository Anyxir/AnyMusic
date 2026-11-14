# Plan : import de playlist depuis 5 plateformes (port Liner)

- **Date :** 2026-11-12
- **Spec :** `docs/superpowers/specs/2026-11-12-import-playlist-design.md` (approuvée)
- **Rapport source :** `C:\AnyProject\playlist import.md` (Liner 0.2.11)
- **Prérequis :** plan `2026-11-12-icone-mingcute-solar.md` exécuté en premier
  (l'UI d'import utilise `AppIcon`).
- **Baseline :** `flutter test` = 795 passed / 3 skips ; `flutter analyze` = No issues.

## Ce que tu construis

L'utilisateur colle un lien YouTube / Spotify / Deezer / Apple Music /
SoundCloud → l'app récupère les pistes, les apparie au catalogue listenfree
(seuil 75), propose une revue des pistes douteuses (défaut : refus), puis
crée une playlist locale Drift jouable. Côté client uniquement, sans compte.

## Outils et contraintes

- TDD : test d'abord (rouge → vert) sur chaque tâche.
- PowerShell 5.1 : jamais de `&&`, une commande par ligne.
- Chaque tâche : `dart format .` → `flutter analyze` → `flutter test`
  (complet) → commit. **Aucun commit cassé.**
- Commits en français sans accent, style `type : description`.
- Domaine pur : `lib/domain/**` sans `http`/`drift`/`flutter`/`dart:io`
  (garde `test/architecture/domain_is_pure_test.dart` — les nouveaux
  fichiers de `lib/domain/import/` sont parcourus par la garde).
- Erreurs typées : `Result<T, Failure>` partout, jamais d'exception au-delà
  d'une frontière, jamais de contenu inventé.
- Pas d'émulateur nécessaire (tests unit/widget purs) ; builds finaux
  séquentiels (16 Go).

## Faits du code vérifiés à l'écriture du plan

- `MusicCatalogRepository.search(String query, {int page = 0})` →
  `Result<SearchPage, Failure>` ; provider existant
  `searchRepositoryProvider` (placeholder qui lève, surchargé dans `main.dart`)
  — le matching **réutilise ce provider**, zéro nouveau contrat de catalogue.
- `PlaylistRepository.create(String name)` → `Result<Playlist, Failure>`
  (nom > 100 chars → `PlaylistFailure(invalidName)`), `addSong(playlistId,
  song)` idempotent (dédoublonnage porté par l'index unique du dépôt).
- `Result` = `sealed` `Ok(value)` / `Err(failure)` + extension `when`.
- `Failure` = `sealed`, motif typé + `code` littéral (pattern `PlaylistFailure`
  à suivre pour `ImportFailure`).
- Feuille type : `GlassModalSheet.show` + `GlassSheetDetent.medium` +
  `Material(transparency)` + contrôles standard (pattern
  `playlist_name_dialog.dart`), cibles `minimumSize: Size(44, 44)`.
- Composition : `main.dart` construit un `ProviderContainer` avec des
  overrides ; le harnais de test `test/helpers/app.dart` réutilise les mêmes
  builders (`buildDownloadWiring`, `buildPlaylistWiring`) → le wiring import
  suivra le même motif `buildImportOverrides`.
- Fixtures réseau : `MockClient` (`package:http/testing`) déjà utilisé
  (`test/app/composition_test.dart`, `test/data/downloads/…`).
- `crypto` 3.0.7 déjà en transitif (lock) → promu direct.
- Providers contrôleur : `NotifierProvider<…>` non autoDispose (pattern
  `playlistsControllerProvider`) — le job survit à la fermeture de la
  feuille (spec décision 0 : pas d'annulation v1).

## Constantes (portées du rapport §5.12, figées par la spec)

```dart
// lib/domain/import/matching.dart (top-level const)
const int kMatchThreshold = 75;        // score minimal d'approbation auto
const int kMatchConcurrency = 4;       // recherches catalogue simultanées
const int kMaxCandidates = 10;         // candidats examinés par piste
const Duration kCatalogSearchTimeout = Duration(milliseconds: 2500);
// bonus durée (ms d'écart | bonus) : ≤3000→+30, ≤5000→+22, ≤8000→+12,
// ≤12000→+2, ≤15000→−20, >15000→−100 (disqualification)
// titre 0..45 + artiste 0..30 + bonus durée
```

## Architecture

**Pipeline** (rapport §4) : `detectImportSource(url)` → `load(url)` (fetcher
de la source) → `matchTracks(tracks)` (concurrence 4, seuil 75) →
`awaitingDecision` (toujours, pending = 0 autorisé) → `finalizing` →
`completed` | `failed`.

**Fichiers domaine (purs)** — `lib/domain/import/` :

- `import_source.dart` : `enum ImportSource { youtube, spotify, deezer,
  appleMusic, soundCloud }` + `ImportSource? detectImportSource(String url)`
  — normalisation `https://` si absent, host en minuscules, table
  host+chemin portée **exactement** du rapport §5.1 (playlist/album/piste
  acceptés ; `null` si inconnu → `ImportFailure(unsupportedHost)` côté
  contrôleur).
- `imported_track.dart` : `ImportedTrack { title, artists: List<String>,
  durationMs: int?, coverUrl: String? }` +
  `ImportedPlaylist { title, description, tracks, sourceTotal, isPartial }`
  (`isPartial` = troncature visible, spec décision 1b : jamais de perte
  muette — affichée « X sur Y »).
- `track_match.dart` : `enum MatchStatus { approved, pending }`,
  `enum MatchReason { lowConfidence, ambiguous, durationMismatch,
  noCatalogCandidates, catalogLookupFailed }`,
  `MatchCandidate { song: Song, score: int }`,
  `TrackMatch { track, status, reason?, candidates: List<MatchCandidate>,
  selectedIndex? }`.
- `matching.dart` : constantes ci-dessus + fonctions pures
  `normalizeTitle`, `normalizeArtist`, `similarity` (Levenshtein normalisé,
  implémentation maison testée), `scoreCandidate(ImportedTrack, Song)` →
  int, `matchAgainstCandidates(...)` → `TrackMatch`.
- `track_matcher.dart` : orchestration — reçoit `MusicCatalogRepository`,
  pour chaque piste `search("$title $artist", page: 0)` avec timeout
  2 500 ms, examine ≤ `kMaxCandidates`, concurrence `kMatchConcurrency`
  (lots de 4) ; `Err` → `pending(catalogLookupFailed)` ; page vide →
  `pending(noCatalogCandidates)` ; `approve` si score ≥ 75.
  + `bool isSystemicFailure(List<TrackMatch>)` : vrai seulement si **0
  approbation** et cause dominante `catalogLookupFailed` (spec 1d).
- `playlist_source_loader.dart` : `abstract interface class
  PlaylistSourceLoader { Future<Result<ImportedPlaylist, Failure>>
  load(String url); }` + `class ImportSourceRegistry` (map
  `ImportSource` → loader, construite par le wiring).
- `import_job.dart` : `enum ImportJobStatus { running, awaitingDecision,
  finalizing, completed, failed }`,
  `ImportJob { status, url, source, name, matches, failure?, playlistId?,
  playlistTitle }` — valeur immuable, transitions par méthodes pures
  (`beginMatching`, `awaitDecisions`, `beginFinalizing`, `complete(id)`,
  `fail(f)`), **une seule transition legale par état** (machine testée).

**Erreurs** — `lib/core/errors/failures.dart` (fin de fichier, pattern
`PlaylistFailure`) : `enum ImportFailureReason { unsupportedHost,
fetchFailed, noTracks, matchingFailed, finalizeFailed,
catalogLookupFailed }` + `final class ImportFailure extends Failure` avec
codes `import_unsupported_host`, `import_fetch_failed`,
`import_no_tracks`, `import_matching_failed`, `import_finalize_failed`,
`import_catalog_lookup_failed`.

**Implémentations réseau** — `lib/data/import/` (un fichier par source,
toutes derrière `PlaylistSourceLoader`, chacune isole son échec derrière
`Err(ImportFailure(fetchFailed))` avec le message du rapport L-1
« playlist publique ? ») :

- `deezer_source_loader.dart` : API publique `api.deezer.com` (zéro auth),
  pagination bornée ;
- `youtube_source_loader.dart` : `youtube_explode_dart` (métadonnées
  uniquement, **spike validé en tâche 2** avant d'écrire ce fichier) ;
- `spotify_source_loader.dart` : pathfinder GraphQL + token TOTP
  (`crypto` HMAC-SHA1, rapport E-10/E-11), repli embed (100 titres max →
  `isPartial`/`sourceTotal`) ;
- `apple_music_source_loader.dart` : token développeur scrapé (rapport) ;
- `soundcloud_source_loader.dart` : `client_id` scrapé (rapport) ;
- `import_wiring.dart` : `buildImportOverrides({required http.Client
  client})` → `List<Override>` (registre réel sur le client partagé),
  utilisé par `main.dart` **et** `test/helpers/app.dart` (même motif que
  `buildDownloadWiring`).

**Feature** — `lib/features/import/` :

- `import_controller.dart` :
  `importSourceLoaderProvider` (placeholder qui lève, comme
  `searchRepositoryProvider`),
  `importControllerProvider = NotifierProvider<ImportNotifier, ImportJob?>`
  (**non autoDispose** — le job survit à la fermeture de la feuille) ;
  méthodes `start(String url)` (detect → load → match, en `running`),
  `decide(int index, bool approved)`, `selectAll()` (seulement les pistes à
  candidat), `selectNone()`, `confirm(String name)` (→ `finalizing` →
  `create` + `addSong` séquentiel → `completed`/`failed(finalizeFailed)` ;
  échec partiel : playlist laissée telle quelle + message, jamais de
  suppression silencieuse). Un seul job : `start` sur un job non terminal =
  no-op (la feuille montre le job courant).
- `presentation/import_sheet.dart` : `showImportSheet(context)` —
  `GlassModalSheet.show` (medium) avec 3 écrans internes selon le statut :
  1. **saisie** : champ lien (`Key('import-link-field')`), bouton
     « Importer » (`Key('import-submit')`), erreurs texte
     `paste_link_first` / `unsupported_link` (`Key('import-error')`) ;
  2. **course** : barre de progression + sémantique live
     (`Key('import-progress')`), fermeture libre (décision 0) ;
  3. **revue / confirmation** : champ nom pré-rempli titre source,
     `maxLength: 100` (`Key('import-name-field')`), troncature visible
     « X titres récupérés sur Y » si `isPartial`, liste des pending avec
     candidat + score + motif **en texte** (`Key('import-review-row-N')`),
     boutons « Tout sélectionner » (`import-review-select-all`, seulement
     les pistes avec candidat), « Tout ignorer » (`import-review-select-none`),
     « Importer la sélection (N) » (`import-review-confirm`) ;
  4. **fini** : bandeau `completed` + « Ouvrir la playlist »
     (`import-completed-open`, navigation vers le détail) ; échec : message
     lisible par code (`import-failure-message`).
  Icônes de l'UI : uniquement `AppIcon` (garde-source v2 de la spec icônes).
- `presentation/playlists_screen.dart` : entrée — un bouton
  `Semantics(button, label: 'Importer une playlist')`
  (`Key('playlists-import')`) au-dessus du FAB de création dans le même
  `Align` bottom-right (colonnes des deux boutons), icône
  `AppIcon(MingCuteIcons.downloadLine)`, ≥ 44 px.

**Tests** : fixtures JSON sous `test/data/import/fixtures/` (une par source,
enregistrées manuellement depuis les réponses réelles, formaté propre) ;
fetchers testés avec `MockClient` ; contrôleur testé en `ProviderContainer`
(loader faux + catalogue faux + **vrai dépôt Drift mémoire** — règle projet :
jamais un DAO mocké) ; UI en widget tests via le harnais existant.

## Tâches

### Tâche 1 — Dépendances + garde allowlist (TDD)

**Fichiers :** `test/player/just_audio_gating_test.dart`, `pubspec.yaml`,
`pubspec.lock`.

- [ ] Rouge : ajouter `_approvedImportWaveDependencies = {
      'youtube_explode_dart': '^3.1.0', 'crypto': '^3.0.7' }` (doc-comment :
      vague import 2026-11-12, BSD-3 / ISC, résolues 3.1.0 / 3.0.7),
      l'itéérer dans le test existant, ajouter `crypto` +
      `youtube_explode_dart` à `_allowlistedDependencies`. Relancer
      `flutter test test\player\just_audio_gating_test.dart` : rouge.
- [ ] Vert : `flutter pub add "youtube_explode_dart:^3.1.0" "crypto:^3.0.7"`
      puis relancer : vert. `git diff --stat pubspec.lock` : seuls les
      nouveaux nœuds (crypto passe de transitif à direct, rien d'autre ne
      bouge).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `deps : ajoute youtube_explode_dart et crypto pour l import de playlist`

### Tâche 2 — Spike YouTube (vérification avant engagement, spec 1f)

**Fichiers :** `tool/spike_youtube_playlist.dart` (nouveau, conservé comme
diagnostic, precedent `tool/generate_app_icons.ps1`).

- [ ] Écrire un script `dart run` qui prend une URL de playlist YouTube
      publique en argument, ouvre `YoutubeExplode`, charge la playlist puis
      ses vidéos, et imprime `titre | chaîne | durée` pour les 5 premières +
      le total.
- [ ] Exécuter : `dart run tool/spike_youtube_playlist.dart "https://www.youtube.com/playlist?list=<publique>"`
      (réseau réel, une playlist publique au choix).
- [ ] **Succès** = titres/chaînes/durées imprimés **sans erreur de challenge
      JS** (Android + Windows : le même `dart run` suffit, le package est
      pur Dart). Échec → **stop** : ne pas écrire le fetcher YouTube,
      rapporter à l'utilisateur (repli documenté spec 1f : approche
      Deezer+autre voie, pas de runtime Deno dans l'APK).
- [ ] Commit : `chore : spike youtube explode verifie sur playlist publique`

### Tâche 3 — Modèles domaine + détection + ImportFailure (TDD)

**Fichiers :** `lib/domain/import/import_source.dart`,
`lib/domain/import/imported_track.dart`, `lib/core/errors/failures.dart`
(finit), tests : `test/domain/import/detect_import_source_test.dart`,
`test/domain/import/imported_track_test.dart` (si comportement à prouver),
`test/core/failures_import_test.dart`.

- [ ] Rouge : table de cas de détection — les 5 plateformes × (playlist,
      album, piste) acceptées (hôtes + chemins du rapport §5.1 : `youtube.com`
      / `m.` / `music.` / `youtu.be`, `open.spotify.com`, `deezer.com` +
      `www.`, `music.apple.com`, `soundcloud.com` + `on.soundcloud.com`),
      `https://` ajouté si absent, host en minuscules, sous-requêtes
      conservées (`list=`, `id`…), hôte inconnu → `null`, URL vide → `null`.
      + test des codes `ImportFailure` (6 codes littéraux, égalité
      structurée).
- [ ] Exécuter : rouge (fichiers inexistants).
- [ ] Vert : écrire les 2 fichiers domaine + `ImportFailure` (fin de
      `failures.dart`, pattern `PlaylistFailure` : enum motif + `code` en
      switch + `==`/`hashCode`).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : modeles d import, detection des 5 sources et ImportFailure`

### Tâche 4 — Moteur de scoring pur (TDD)

**Fichiers :** `lib/domain/import/matching.dart`,
`test/domain/import/matching_test.dart`.

- [ ] Rouge : tests de :
  - `normalizeTitle` / `normalizeArtist` : minuscules, espaces collés,
    retrait de `feat.`/`ft.`, `remaster`, `live`, tags `[n]` (nettoyage CB
    du rapport) ;
  - `similarity` : Levenshtein normalisé (identique → 1.0, vide → 0.0,
    cas réels) ;
  - `scoreCandidate` : bornes du bonus durée exactes (Δ 3 000 → +30,
    3 001 → +22 ? non : 5 000 → +22, 8 000 → +12, 12 000 → +2, 15 000 →
    −20, 15 001 → −100 ; durée absente → bonus 0, jamais de
    disqualification muette), poids titre 45 / artiste 30, artiste apparié
    en inclusion, seuil : score 75 exact → approbable ;
  - titre faux + artiste juste → sous le seuil → `lowConfidence`.
- [ ] Exécuter : rouge.
- [ ] Vert : écrire `matching.dart` (constantes du plan + fonctions pures,
      doc-comment citant rapport F-03/E-08 et spec décision 3).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : moteur de scoring titre artiste duree (seuil 75)`

### Tâche 5 — Orchestration du matching (TDD)

**Fichiers :** `lib/domain/import/track_matcher.dart`,
`test/domain/import/track_matcher_test.dart` (faux catalogue : bare
`implements MusicCatalogRepository`, méthode `search` scriptée).

- [ ] Rouge : un seul appel `search("$title $artist", page: 0)` par piste ;
      timeout 2 500 ms → `TimeoutFailure` → `pending(catalogLookupFailed)` ;
      page vide → `pending(noCatalogCandidates)` ; meilleurs candidats ≥
      seuil → `approved` avec `candidates` triées par score ; concurrence 4
      (prouvé : les 4 premières recherches partent avant la première
      réponse — compteur d'appels simultanés dans le faux) ; ≤
      `kMaxCandidates` examinés ; `isSystemicFailure` : 0 approbation +
      dominante `catalogLookupFailed` → vrai, sinon faux (0 approbation +
      `lowConfidence` → faux : la revue a du sens).
- [ ] Exécuter : rouge.
- [ ] Vert : écrire `track_matcher.dart`.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : matching des pistes au catalogue listenfree (concurrence 4)`

### Tâche 6 — Machine à états du job (TDD)

**Fichiers :** `lib/domain/import/import_job.dart`,
`test/domain/import/import_job_test.dart`.

- [ ] Rouge : transitions légales seulement — `running → awaitingDecision
      → finalizing → completed|failed`, `running → failed` (fetch/no_tracks),
      `awaitingDecision → failed` (matching système) ; transition illégale →
      `StateError` (jamais de silently ignored) ; `selectAll` ne touche que
      les `TrackMatch` portant des candidats ; `selectNone` remet tout en
      pending ; états terminal : aucune autre transition.
- [ ] Exécuter : rouge.
- [ ] Vert : écrire `import_job.dart` (valeur immuable + méthodes de
      transition).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : machine a etats de l import (running a completed)`

### Tâche 7 — Interface loader + fetcher Deezer (TDD)

**Fichiers :** `lib/domain/import/playlist_source_loader.dart`,
`lib/data/import/deezer_source_loader.dart`,
`test/data/import/deezer_source_loader_test.dart` +
`test/data/import/fixtures/deezer_playlist_tracks_page1.json` (+ page 2
vide).

- [ ] Rouge : `PlaylistSourceLoader` + `ImportSourceRegistry` (domaine) ;
      Deezer : URL playlist → `GET api.deezer.com/playlist/{id}/tracks`
      paginé (limit 100, arrêt page vide **ou** 50 pages), mapping DTO →
      `ImportedTrack` (titre, artistes, durée ms, pochette), JSON invalide →
      `Err(InvalidJsonFailure)`, HTTP ≥ 400 → `Err(HttpFailure(status))`,
      réseau tombé → `Err(ImportFailure(fetchFailed))`, 0 piste →
      `Err(ImportFailure(noTracks))`, `sourceTotal` = total API,
      `isPartial` = troncature de pagination.
- [ ] Exécuter : rouge (`MockClient` + fixtures).
- [ ] Vert : écrire les fichiers.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : fetcher deezer (API publique, pagination bornee)`

### Tâche 8 — Fetcher YouTube (après spike vert)

**Fichiers :** `lib/data/import/youtube_source_loader.dart`,
`test/data/import/youtube_source_loader_test.dart`.

- [ ] Rouge : tests **purs** — extraction `PlaylistId`/`VideoId` depuis les
      formes d'URL (playlist `list=`, `youtu.be/`, `watch?v=`), mapping
      vidéo → `ImportedTrack` (titre, chaîne, durée ms), 0 piste →
      `noTracks`, échec `YoutubeExplodeException` →
      `Err(ImportFailure(fetchFailed))`. (Le réseau réel est couvert par le
      spike tâche 2 — le package n'accepte pas un `MockClient`.) Le
      fetcher prend un `YoutubeExplode` injecté pour rester testable sur le
      mapping.
- [ ] Exécuter : rouge.
- [ ] Vert : écrire `youtube_source_loader.dart` (tâche 2 verte
      obligatoire avant).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : fetcher youtube via youtube_explode (metadata only)`

### Tâche 9 — Fetcher Spotify (TDD)

**Fichiers :** `lib/data/import/spotify_source_loader.dart`,
`test/data/import/spotify_source_loader_test.dart` +
fixtures `spotify_pathfinder_playlist.json`, `spotify_embed_playlist.html`,
`spotify_token_vector.json`.

- [ ] Rouge :
  - TOTP : vecteur connu (secret + horodatage fixes → code attendu) —
    HMAC-SHA1 via `crypto`, pas de temps réel dans le test ;
  - pathfinder : réponse fixture → `ImportedTrack[]`, pagination bornée
    60 × 100 ;
  - repli embed : HTML fixture → ≤ 100 pistes + `isPartial: true`,
    `sourceTotal` du compteur affiché ;
  - réponse partenaire en erreur (429/HTML de blocage) → bascule embed, puis
    `Err(ImportFailure(fetchFailed))` si les deux échouent.
- [ ] Exécuter : rouge.
- [ ] Vert : écrire le fetcher (endpoints + empreinte rapport E-10/E-11 ;
      commentaire citant la fragilité L-1 : « playlist publique ? »).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : fetcher spotify pathfinder totp avec repli embed`

### Tâche 10 — Fetcher Apple Music (TDD)

**Fichiers :** `lib/data/import/apple_music_source_loader.dart`,
`test/data/import/apple_music_source_loader_test.dart` + fixtures
(`apple_music_page.html` pour l'extraction de token,
`apple_music_tracks.json`).

- [ ] Rouge : extraction du token développeur depuis le HTML fixture
      (fonction pure testée), appel `amp-api.music.apple.com` avec le token
      → mapping tracks (titre, artistes, durée, pochette), pagination bornée
      50 pages, token absent → `Err(ImportFailure(fetchFailed))` avec le
      message « playlist publique ? ».
- [ ] Exécuter : rouge.
- [ ] Vert : écrire le fetcher (endpoints du rapport).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : fetcher apple music (token scrape, pagination bornee)`

### Tâche 11 — Fetcher SoundCloud (TDD)

**Fichiers :** `lib/data/import/soundcloud_source_loader.dart`,
`test/data/import/soundcloud_source_loader_test.dart` + fixtures
(`soundcloud_client_js.txt` extraction client_id,
`soundcloud_playlist_v2.json`).

- [ ] Rouge : extraction `client_id` depuis le JS fixture (fonction pure),
      résolution de l'URL (redirect inclus) → API v2 playlist → mapping
      (titre, pseudo, durée), `client_id` introuvable →
      `Err(ImportFailure(fetchFailed))`, 0 piste → `noTracks`.
- [ ] Exécuter : rouge.
- [ ] Vert : écrire le fetcher.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : fetcher soundcloud (client_id scrape)`

### Tâche 12 — Wiring + contrôleur (TDD)

**Fichiers :** `lib/data/import/import_wiring.dart`,
`lib/features/import/import_controller.dart`,
`test/features/import/import_controller_test.dart`,
`test/helpers/app.dart` (override du harnais).

- [ ] Rouge (container, pas de widget) :
  - `start` : URL inconnue → job `failed(unsupportedHost)` ; loader faux
    qui échoue → `failed(fetchFailed)` ; loader faux 0 piste →
    `failed(noTracks)` ; catalogue faux qui tombe (Err partout) + 0
    approbation → `failed(matchingFailed)` (spec 1d) ; sinon
    `awaitingDecision` avec approbations auto + pending ;
  - `decide`/`selectAll`/`selectNone` : n'atteignent que les pending à
    candidat ;
  - `confirm(name)` : **vrai** dépôt Drift mémoire
    (`buildPlaylistWiring` pattern) → playlist créée, toutes les
    approuvées+sélectionnées ajoutées, `completed(playlistId)` ; nom > 100
    → jamais atteint (le champ borne) mais dépôt en Err →
    `failed(finalizeFailed)` avec playlist laissée telle quelle ;
  - un seul job : `start` pendant un job non terminal = no-op ;
  - fermeture/réouverture : le provider non autoDispose conserve le job
    (décision 0).
- [ ] Exécuter : rouge.
- [ ] Vert : écrire `import_wiring.dart` (`buildImportOverrides` registre
      réel sur `http.Client`), `import_controller.dart` (Notifier non
      autoDispose, pipeline complet), brancher l'override dans
      `test/helpers/app.dart` (MockClient 500, même discipline que les
      autres wirings) et dans `main.dart`.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : wiring import et controller Riverpod (job unique en memoire)`

### Tâche 13 — UI : entrée + feuille de saisie + progression (TDD)

**Fichiers :** `lib/features/import/presentation/import_sheet.dart`,
`lib/features/playlists/presentation/playlists_screen.dart` (bouton
d'entrée), `test/features/import/import_sheet_test.dart`.

- [ ] Rouge : widget tests —
  - bouton `Key('playlists-import')` visible sur l'écran Playlists,
    sémantique `button` + libellé « Importer une playlist », ≥ 44 px ;
  - feuille ouverte : champ lien + bouton, `paste_link_first` sur champ
    vide, `unsupported_link` sur hôte inconnu (texte, `Key('import-error')`) ;
  - job `running` : `Key('import-progress')` présent, sémantique live
    annonçant la progression, fermeture puis réouverture = état restauré ;
  - job `failed` : message lisible par code (`import-failure-message`).
  (Faux `PlaylistSourceLoader` injecté via override du contrôleur/loader.)
- [ ] Exécuter : rouge.
- [ ] Vert : écrire la feuille (motifs `GlassModalSheet` + contrôles
      standard du pattern `playlist_name_dialog`, `AppIcon` partout,
      `disableAnimations` respecté, texte jamais tronqué).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : feuille d import (saisie, progression, erreurs lisibles)`

### Tâche 14 — UI : revue, nom, finalisation, ouverture (TDD)

**Fichiers :** idem tâche 13 + `test/features/import/import_review_test.dart`.

- [ ] Rouge :
  - `awaitingDecision` : troncature « X titres récupérés sur Y » si
    `isPartial` (jamais muette), champ nom pré-rempli + `maxLength: 100` ;
  - rows pending : score + motif **en texte** (jamais couleur seule) ;
  - « Tout sélectionner » ne sélectionne que les pistes à candidat ;
    « Tout ignorer » vide la sélection ; bouton confirm désactivé à 0
    sélection, libellé « Importer la sélection (N) » vivant ;
  - défaut = **rien de sélectionné** (refus par défaut, spec 4) ;
  - confirm → `finalizing` → `completed` : bandeau + « Ouvrir la
    playlist » navigue vers le détail (navigation réelle, fake repo) ;
  - échec finalisation : message + playlist existante laissée.
- [ ] Exécuter : rouge.
- [ ] Vert : compléter la feuille.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : revue des pistes douteuses et finalisation locale`

### Tâche 15 — Passée finale : a11y, garde, builds, preuves

- [ ] Sémantique : chaque bouton de la feuille a `button` + libellé
      explicite ; progression en live ; motifs de rejet en texte ;
      cibles ≥ 44 px (vérifié par les widget tests existants du projet,
      pattern `minimumSize: Size(44, 44)`).
- [ ] Grep final : aucune icône hors `AppIcon` dans `lib/features/import/`
      (garde-source v2 de la spec icônes) ; aucun `print`/`debugPrint` de
      debug laissé.
- [ ] `dart format .` → `flutter analyze` (No issues) → `flutter test`
      complet (baseline 795/3 + les nouveaux tests).
- [ ] `flutter build apk --release` puis `flutter build windows --release`
      (séquentiels).
- [ ] Commit si residue : `chore : passe finale import (a11y, garde, builds)`

## Hors périmètre (anti-butts de la spec)

Pas de persistance des jobs (mémoire seule, L-4), pas de cache d'import
(L-6), pas de Magic link ni « SoundCloud Likes », pas de preview audio, pas
de serveur, pas de sync v2 modifiée, pas d'annulation v1 (fermeture = job qui
continue), pas de changement de la barre de titre (D9).
