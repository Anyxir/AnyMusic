# AnyMusic — Architecture

- **Date** : 2026-10-17 (mise à jour Phase C : 2026-10-18)
- **Références** : spécification approuvée `docs/superpowers/specs/2026-10-17-anymusic-design.md`, audit `docs/LISTENFREE_AUDIT.md`, plan Phase A+B `docs/superpowers/plans/2026-10-17-phase-a-b-fondations-design-system.md`
- **Contexte légal** : source ListenFree/JioSaavn via API non officielle, **aucune autorisation** de redistribution établie, usage personnel/local, distribution publique suspendue (détails dans `README.md` et l'audit §5).

## 1. Objectif

AnyMusic est une application musicale Flutter pour **Windows et Android** : recherche, lecture audio réelle en flux direct (MP4/AAC), bibliothèque locale (favoris, playlists, historique). Ce document décrit la structure **cible** du code et les règles qui la protègent. À la date de cette mise à jour (2026-10-18), les **Phases A, B et C sont livrées** : `lib/` contient le shell de navigation réel (`main.dart` avec `MaterialApp.router`, `app/router.dart`, `app/shell/app_shell.dart`), les fondations typées `core/` (erreurs `Result`/`Failure`, thème et tokens), `domain/` (modèles `Song`/`MediaStream`, contrats de repositories), `shared/` (`GlassSurface`, `StateView`), la **couche `data/remote`** (client ListenFree, DTO tolérants, mapping DTO→domaine), **`data/repositories`** (implémentations catalogue et résolution de flux) et la **feature Recherche réellement branchée** sur l'API confirmée. `lib/data/local/` (Drift) et le **lecteur audio** ne sont pas encore câblés (Phase D) : aucun `Player` n'est créé par l'application, la preuve d'écoute a été exécutée hors-application (`integration_test/`). Favoris, playlists et lecteur complet restent absents (Phase D). Le schéma ci-dessous est le contrat des phases A à E ; les sections 4 à 6 décrivent l'état réellement livré en Phase C.

## 2. Structure en couches

```
lib/
  main.dart                 # point d'entrée : ProviderScope + MaterialApp.router + thème
  app/                      # bootstrap, widget racine, routing GoRouter, shell de navigation
  core/                     # config, erreurs typées (Result/Failure), journalisation,
                            # thème et tokens (lib/core/theme/), utilitaires, horloge injectée
  domain/                   # modèles immuables, contrats de repositories, cas d'usage
                            # AUCUNE dépendance Flutter, HTTP ni Drift
  data/
    remote/                 # client ListenFree (GET uniquement), DTO, mapping DTO→domaine,
                            # politiques de repli de bases et d'annulation des recherches
    local/                  # Drift/SQLite (favoris, playlists, historique), préférences
    repositories/           # implémentations des contrats du domaine
                            # seule couche qui relie remote et local
  features/
    home/ search/ player/ library/ favorites/ playlists/ history/ settings/
                            # un ViewModel (Notifier) par feature, écrans Riverpod
  shared/widgets/           # composants réutilisables : GlassSurface, StateView
                            # (chargement/vide/erreur), cartes, états vides
```

Chaque feature est un dossier ; les fondations transversales vivent dans `core/`. Aucune couche ne « remonte » : les dépendances ne vont que vers le bas.

## 3. DAG de dépendances (strictement descendant)

Forme canonique (spec §4.2) :

```
features/* → domain ← data/repositories
data/repositories → data/remote + data/local
tout → core
```

Règles :

1. **`domain/` n'importe ni `package:http`, ni `package:drift/`, ni `package:flutter/`.** Il ne connaît ni HTTP, ni ListenFree, ni SQLite, ni les widgets. Toute la connaissance du fournisseur vit dans `data/remote`. Violation = erreur d'architecture, refusée par `test/architecture/domain_is_pure_test.dart`.
2. **Lecture seule réseau** : `data/remote` n'expose que des opérations GET. Aucun contrat du domaine ne déclare `post`/`put`/`delete`/`patch` (test de contrat sur `MusicCatalogRepository`).
3. **`core/` ne dépend d'aucune couche applicative** (ni features, ni data, ni domain) — il est la base de toutes les autres.
4. **`app/` orchestre** : le routing connaît les features, jamais l'inverse ; les features s'appellent entre elles uniquement par leurs routes.
5. **`shared/widgets`** dépend de `core/` (tokens de thème) mais pas de `data/`.
6. Les valeurs brutes (couleurs, durées, rayons, espacements) n'existent que dans `lib/core/theme/` ; le reste du code lit `AnymusicTokens.of(context)`.

Le fournisseur est isolé derrière les contrats du domaine : si ListenFree disparaît ou si l'usage est refusé, seule la couche `data/remote` change.

## 4. Couche remote livrée (Phase C — état réel)

Toute la connaissance du fournisseur vit dans `data/remote` ; `domain/` n'a **pas changé** en Phase C (garde d'imports verte).

- **`lib/data/remote/listenfree_api_client.dart` — `ListenFreeApiClient`** : `package:http` avec `Client` injecté ; `getJson(pathAndQuery) → Result<String, Failure>` (corps JSON brut en `Ok`). Les **4 bases** dans l'ordre exact de l'audit (`backend2.listenfree.in/api` → `music-api2…workers.dev/api` → `backend.listenfree.in/api` → `music-api…workers.dev/api`), **première réponse 2xx gagne** ; timeout **8 s** par tentative ; **429** → backoff borné `1 s × (n+1)` (une fois ; le header `Retry-After` du serveur est ignoré) puis base suivante ; autre statut → base suivante ; corps non-JSON (cas réel du HTML servi en 2xx) → `invalid_json` puis base suivante ; `SocketException` → `no_connection` (panne globale, on sort) ; **une seule séquence bornée à 4 itérations**, puis le `Failure` le plus spécifique. Aucun verbe d'écriture : uniquement `client.get(...)` (test de source + test de contrat).
- **DTO et mapping** (`lib/data/remote/dto/`, `lib/data/remote/mappers.dart`) : DTO tolérants aux champs absents, stricts sur `id`/`name` ; mapping testé contre les exemples réels de l'audit : `downloadUrl[] → List<MediaStream>` avec `container == 'mp4'` et qualité lue dans le libellé (`"320kbps"` → 320) ; **résolution différée** : le mapping catalogue n'attache jamais `resolvedStream` (le faire relève de `StreamResolver`, opération séparée) ; structure corrompue → `FormatException` convertie en `invalid_json`/`incomplete_data` par le repository.
- **`lib/data/repositories/music_catalog_repository_impl.dart` — `ListenFreeMusicCatalogRepository`** : les 6 opérations du contrat Phase A (`search`, `song`, `suggestions`, `artist`, `artistSongs`, `album`), sur **uniquement des endpoints confirmés** (`/search/songs`, `/songs/{id}`, `/songs/{id}/suggestions`, `/artists/{id}`, `/artists/{id}/songs`, `/albums`) ; codes propagés : `http_###`, `not_found`, `rate_limited`, `no_connection`, `invalid_json`, `incomplete_data` — chacun porté par un test.
- **`lib/data/repositories/stream_resolver_impl.dart` — `ListenFreeStreamResolver`** : `resolve(song)` fait **une seule** requête (`/songs/{id}`), filtre les entrées sans `url` ou non-`.mp4`, trie par bitrate décroissant et retourne le meilleur ; liste vide → `stream_missing`. Aucune action de lecture n'est affichée active sans flux exploitable.

## 5. Feature Recherche livrée (Phase C — état réel)

- **`lib/features/search/search_controller.dart` — `SearchController`** (`AsyncNotifier<SearchResults>`, écrit à la main sans codegen) : `query()` avec **debounce réel de 250 ms** ; protection anti-course à double barrière — **compteur de génération** (la réponse d'une génération antérieure est ignorée à sa résolution) **et** `SearchCancelToken` annulé à la saisie suivante (le contrat `search` reste inchangé ; le jetet n'est exposé qu'aux tests).
- **Provider surchargeable** : `searchRepositoryProvider` (`Provider<MusicCatalogRepository>`) jette `UnimplementedError` par défaut ; la **composition de production vit dans `main.dart`** — un `http.Client` unique, fermé avec le scope, surchargé vers `ListenFreeMusicCatalogRepository` adossé à `ListenFreeApiClient`. Les tests surchargent le même provider par un faux : aucun réseau réel dans les tests de feature.
- **`lib/features/search/search_view.dart`** : `AsyncValue.when` → `StateView` chargement/vide/erreur + liste ; erreurs affichées par code (`no_connection` etc.), jamais de contenu inventé ; le placeholder de la branche Recherche délègue à `SearchView` (`features/search/presentation/search_screen.dart`), clés de shell conservées.
- **Tests vivants fournisseur** : `test/live/live_provider_test.dart`, gate `bool.fromEnvironment('LIVE_TESTS')` — **sans le drapeau : 3 `skip` avec leur raison et 0 requête** (les corps ne s'exécutent pas) ; avec le drapeau : 3 PASS en exactement 3 requêtes (consigné `docs/phase-c/LIVE_TESTS.md`). Jamais rapportés « réussis » à vide.

## 6. Moteur audio — preuve et statut (Phase C — état réel)

- **Preuve d'écoute exécutée hors-application**, dans `integration_test/` : `playback_proof_test.dart` et `playback_local_control_test.dart` (registres historiques du moteur approuvé `just_audio`, devenus **non exécutables** après son retrait — verdicts inchangés) et `playback_proof_media_kit_test.dart` (repli, exécutable). Tous gate `LIVE_TESTS` (skip avec raison hors drapeau).
- **Verdict C4 Windows (spec §8.3), consigné verbatim `docs/phase-c/PLAYBACK_PROOF.md`** : le moteur approuvé `just_audio 0.10.6` + `just_audio_windows 0.2.3` (WinRT MediaPlayer) échoue sur cette machine (flux `ready`, durée 286 s lue, position figée à 0, échec silencieux — identique depuis un fichier local de 11 149 065 octets et avec la sortie matérielle Realtek comme défaut) ; le **repli documenté `media_kit 1.2.6` + `media_kit_libs_audio 1.0.7`** (accord explicite du commanditaire) réussit **remote et local** : position qui progresse (1,17 s → 12,19 s), pause figée, reprise, seek à 30,05 s, 0 erreur. **C4 Windows satisfaite via le repli documenté.**
- **Décision de câblage (Phase D) appliquée** : `just_audio`/`just_audio_windows` **retirés** de `pubspec.yaml` (défaillants sur cette machine, aucun n'a passé la moindre preuve) ; **`media_kit 1.2.6` + `media_kit_libs_audio 1.0.7` sont le moteur audio unique**. Garde `test/player/just_audio_gating_test.dart` retendue par un test nommé qui échoue si l'une des deux clés `just_audio` réapparaît.
- **Preuve Android : non exécutée — reportée par décision explicite du commanditaire** (2026-10-17). C4 Android reste à prouver sur cette plateforme.
- **Câblage application (Phase D, tâche 2)** : `lib/main.dart` appelle `MediaKit.ensureInitialized()` (idempotent) via le provider de composition ; le moteur est exposé par le contrat domaine `PlaybackEngine` (`lib/domain/repositories/playback_engine.dart`, sans import `media_kit`) et l'adaptateur `lib/data/audio/media_kit_playback_engine.dart`. Aucune lecture n'est déclenchée hors d'un geste utilisateur ; les preuves d'intégration restent gate `LIVE_TESTS`.

## 7. Gestion d'état — Riverpod

- **Riverpod 3.x** (`flutter_riverpod` 3.4.3) : un `Notifier`/`AsyncNotifier` par feature, sur un état immutable à égalité de valeur.
- `ref.watch` pour l'affichage, `ref.read(notifier)` dans les callbacks, `ref.listen` pour les effets de bord.
- `ProviderScope` en racine de `main.dart` ; les tests remplacent les providers par des overrides.
- Interdits : `StateProvider` legacy, `get_it`, `package:provider`.
- Une seule source de vérité par donnée : les repositories sont le seul chemin d'écriture (locale) ; l'UI ne fabrique jamais son propre état métier.

## 8. Navigation — GoRouter (shell)

- **GoRouter** (18.1.0) unique, monté via `MaterialApp.router`.
- `StatefulShellRoute.indexedStack` avec quatre branches : **Accueil, Recherche, Bibliothèque, Paramètres** — l'état de chaque branche est préservé au changement d'onglet.
- Emplacement réservé au **mini-lecteur** au-dessus de la barre de navigation du shell (`bottomSlot`) : rempli en Phase D, vide et sans faux contrôles avant.
- `errorBuilder` : page 404 lisible avec retour vers l'accueil (deep-links morts inclus).
- Transitions respectant la réduction des animations (`disableAnimations`).
- Choix de la barre de navigation par **largeur disponible** (NavigationBar < 600 px, NavigationRail ≥ 600 px), jamais par vérification de plateforme ; SafeArea, clavier (`viewInsetsOf`) et rotations gérés.

## 9. Erreurs et résultats typés

- `Result<T, F>` scellé (`Ok`/`Err`) : aucun `throw` au-delà d'une frontière de couche.
- `Failure` scellé portant un **code stable** (`no_connection`, `timeout`, `http_###`, `stream_expired`, …) et des paramètres typés — jamais de chaîne localisée dans le domaine.
- L'UI construit ses messages à partir des codes ; toute erreur réseau passe par `StateView.error`.

## 10. Stratégie de tests

Le tableau ci-dessous est le **contrat visé pour l'ensemble des phases** (spec §10) ; la liste qui suit dit ce que la suite contient **réellement au 2026-10-18**, à la fin de la Phase C (re-vérifié : `flutter analyze` → `No issues found!` ; `flutter test` → `00:07 +103 ~3: All tests passed!`, les 3 sauts étant le fichier vivant, avec sa raison).

| Niveau | Contenu (contrat des phases A à E) | Exécution |
|---|---|---|
| Unitaires | DTO→domaine, `Result`/`Failure`, repli de bases, annulation des recherches, transitions du lecteur, favoris/playlists/historique, rétention | Toujours |
| Repositories | Contre `MockClient` (`package:http/testing`) avec réponses réalistes issues de l'audit ; Drift testé sur base mémoire réelle, **jamais de mock de DAO** | Toujours |
| Widgets | Shell/navigation, états chargement/vide/erreur, thème sombre doré (contraste, erreur ≠ or), largeurs 360/800/1440 px, sémantique et cibles ≥ 44 px | Toujours |
| Architecture | Garde d'imports : `lib/domain/` sans `package:http`, Drift ni Flutter ; contrats sans écriture réseau | Toujours |
| Fournisseur | Recherche réelle et résolution de flux contre l'API | Désactivables (`--dart-define=LIVE_TESTS=true`) ; marquées **non exécutées** (jamais « réussies ») quand l'accès manque |
| Intégration | Lancement → recherche → lecture → favori persistant → relance | Quand l'environnement le permet |

**État réel de la suite au 2026-10-18 (fin de Phase C) :**

- **Unitaires** : `Result`/`Failure`, modèles `Song`/`MediaStream`, **DTO→domaine contre les exemples réels de l'audit** (happy/absents/corrompu/champs inconnus), **client** (première 2xx gagne, ordre des bases, HTML 200 → `invalid_json`, 429 borné ≤ 4 appels, `Retry-After` ignoré, timeout, `no_connection`). Pas encore : lecteur, bibliothèque (Phase D).
- **Repositories** : `ListenFreeMusicCatalogRepository` (6 opérations du contrat, codes d'erreur, contrat sans écriture) et `ListenFreeStreamResolver` (meilleur bitrate mp4, `stream_missing`, non-mp4 rejeté) contre `MockClient` avec les formes réelles ; Drift toujours non testé (`data/local` absent, Phase D).
- **Widgets** : shell et navigation (4 branches, deep links, 404, cibles ≥ 44 px sémantiques), largeurs **360/800/1440 px** avec affordance contrainte par la largeur, **texte long vérifié en chaîne complète** sans troncature, clavier (`viewInsetsOf`), états `StateView`, thème (contraste WCAG calculé, erreur ≠ or, OLED, tokens), **recherche** (chargement → résultats, vide, erreur avec retry, réseau coupé sans contenu inventé, debounce, réponse périmée ignorée).
- **Architecture** : garde d'imports de `lib/domain/` (sans HTTP/Drift/Flutter) + contrat `MusicCatalogRepository` sans écriture réseau et opérations présentes.
- **Fournisseur** : 3 tests vivants gate `LIVE_TESTS` — **3 `skip` avec raison et 0 requête** sans drapeau ; **3 PASS en exactement 3 requêtes** avec le drapeau (consigné `docs/phase-c/LIVE_TESTS.md`). Aucun déclaré réussi sans sortie exécutée.
- **Intégration** : preuves d'écoute Windows exécutées et consignées (`docs/phase-c/PLAYBACK_PROOF.md`) — moteur approuvé `just_audio` FAILED (documenté), repli `media_kit` **PASSED remote + local** ; hors drapeau, les harnais se déclarent `skip`. **Preuve Android : non exécutée (reportée par décision du commanditaire).**

Aucun test n'est déclaré réussi sans sortie exécutée et consignée.

## 11. Ordre des phases

| Phase | Contenu | Porte de sortie |
|---|---|---|
| **A — Fondations** | Projet Flutter Windows+Android, `Result<T,F>` et taxonomie `Failure`, modèles de domaine (`Song`, `MediaStream`) et contrats de repositories, garde d'imports de `domain/` | `flutter analyze` et `flutter test` verts |
| **B — Design system** | Tokens Liquid Glass sombre/doré (`ThemeExtension`), composants partagés (`GlassSurface`, `StateView`), shell GoRouter à 4 branches, adaptation par contraintes de taille | tests de thème, widgets et navigation verts |
| **C — Intégration + preuve d'écoute** | Client réseau `data/remote` (GET, DTO→domaine, repli de bases, annulation), résolution des flux, **preuve de lecture réelle MP4/AAC sur Windows ET Android** | les deux preuves exécutées avant toute construction audio par-dessus ; échec → repli documenté sur `media_kit` |
| **D — Application** | Lecteur audio (`just_audio`, file d'attente, mini-lecteur), base Drift locale (favoris, playlists, historique), écrans complets, Paramètres avec mention de la source | fonctionnalités démontrées par tests, persistances vérifiées après redémarrage |
| **E — Fiabilisation** | États vide/erreur partout, vérifications séparées Windows et Android, suite complète, critères de terminé de la spec §12 | rapports de phase consignés, aucun livrable compilé sans accord |

La Phase C est une **condition** (contrainte C4 de la spec) : la compatibilité audio MP4/AAC n'est pas acquise tant qu'elle n'a pas été prouvée sur les deux plateformes.

**État de la Phase C au 2026-10-18 : livrée sur Windows** — client, DTO, repositories, feature Recherche branchée, preuve d'écoute Windows **réussie via le repli documenté `media_kit`** (échec tracé du moteur approuvé `just_audio`, décision du commanditaire) ; **preuve Android non exécutée — reportée par décision du commanditaire** (reste à prouver avant de construire par-dessus le lecteur sur cette plateforme). Rapport complet : `docs/phase-c/PHASE_C_REPORT.md`.

## 12. Contraintes transversales

- **Réseau sobre** : un seul appel par opération, timeout 8 s par tentative, une seule séquence de repli des bases, attente `1 s × (n+1)` uniquement sur 429, jamais de boucle après échec, annulation des recherches obsolètes.
- **Aucun secret en dur** : aucune clé n'est requise (audit §3.4) ; aucun token journalisé.
- **Local d'abord** : favoris/playlists/historique 100 % locaux ; aucune donnée locale envoyée sur le réseau ; aucun téléchargement permanent d'audio.
- **Accessibilité** : cibles ≥ 44 px, contraste texte ≥ 4,5:1, couleur d'erreur distincte de l'or, reduced motion → animations à 0 ms.
- **Aucun bouton factice** : aucun contrôle de lecture n'est affiché actif sans flux exploitable (`hasPlayableStream`), aucun état vide ne promet une fonctionnalité absente.
- **Aucune compilation de distribution** (APK/EXE/`flutter build`) sans accord explicite du commanditaire ; la distribution publique reste suspendue.
