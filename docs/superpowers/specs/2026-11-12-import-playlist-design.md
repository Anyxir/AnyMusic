# Spec : import de playlist depuis 5 plateformes (port Liner)

- **Date :** 2026-11-12
- **Statut :** draft — en attente de validation (builder-check en cours)
- **Source :** rapport d'analyse inverse `C:\AnyProject\playlist import.md`
  (fonction « Import de playlist » de Liner 0.2.11) + décision utilisateur :
  **les 5 sources Liner** (YouTube, Spotify, Deezer, Apple Music, SoundCloud).

## Intention

L'utilisateur colle un lien de playlist (ou album/piste) YouTube, Spotify,
Deezer, Apple Music ou SoundCloud → AnyMusic récupère la liste des pistes,
les **apparie au catalogue listenfree** (source unique de lecture de
l'app), montre une revue des pistes douteuses, puis crée une **playlist
locale** (Drift) jouable. Style Spotify/Liner : l'import est intégralement
côté client, sans compte ni serveur AnyMusic.

## Buts

1. Détection de source par hôte (5 plateformes), erreur typée si hôte inconnu.
2. Fetcher par source renvoyant un modèle normalisé
   `{title, description, tracks[]}` avec titre, artistes, durée, cover.
3. Moteur de correspondance porté du rapport Liner (F-03/E-08/E-09) appliqué
   au catalogue listenfree : score = titre 45 % + artiste 30 % + bonus durée
   (Δ≤3 s → +30, ≤5 s → +22, ≤8 s → +12, ≤12 s → +2, ≤15 s → −20, >15 s →
   −100, disqualification si Δ > 15 s), **seuil 75/100**, concurrence 4.
4. Revue manuelle si doute : décision **par défaut refus**, boutons
   « Tout sélectionner » (seulement les pistes avec candidat), « Tout
   ignorer », « Importer la sélection (N) ».
5. État du job visible : `running` → (`awaiting_decision`) → `finalizing` →
   `completed` | `failed`, jobs **en mémoire** (comme Liner L-4 : un
   redémarrage efface l'historique — acceptable, l'import est court).
6. Finalisation locale : création de playlist via `PlaylistRepository.create`
   + `addSong` idempotent (jamais de doublon), puis ouverture du détail.
7. TDD intégral : détection, scoring, machine à états, fetchers (avec faux
   transport HTTP), revue, finalisation. `flutter analyze` = No issues,
   `flutter test` vert, `dart format .`, builds APK + Windows OK.

## Non-butts (anti-goals)

- **Pas de persistance des jobs** (Map en mémoire, comme Liner L-4).
- **Pas de cache d'import** (re-import = re-matching, comme Liner L-6).
- **Pas de Magic link** ni d'import « SoundCloud Likes » par pseudo (entrées
  UI voisines du rapport, hors périmètre demandé).
- **Pas de preview audio dans la revue** (Liner a un bouton play ; à ajouter
  plus tard si demandé).
- **Pas de serveur** : ni matching distant, ni `POST /v1/…` — tout est local.
- **Pas de sync v2 modifiée** : la playlist importée est une playlist locale
  ordinaire, elle synchrise par le chemin existant (`updatedAt` bumpé par le
  dépôt à la création/ajout, arbitrage « le plus récent gagne » inchangé).
- **Pas de changement de la barre de titre** (D9).

## Contraintes

- **Architecture** : feature `lib/features/import/` (controller Riverpod +
  présentation), fetchers purs derrière une interface domaine
  `PlaylistSourceLoader` dans `lib/domain/import/`, implémentations réseau
  dans `lib/data/import/` (pattern du projet : domaine pur garanti par
  `test/architecture/domain_is_pure_test.dart` — aucune dépendance réseau
  dans `lib/domain/`).
- **Erreurs typées** (error-handling-typed-results) : `Failure` scellé
  `ImportFailure(reason: unsupported_host | fetch_failed | no_tracks |
  matching_failed | finalize_failed)`, jamais d'exception au-delà de la
  frontière, jamais de contenu inventé.
- **UI verre Liquid Glass** : feuille d'import et dialogue de revue suivent
  les motifs existants (`showPlaylistNameSheet`, `GlassDialog`) ; aucune
  animation ajoutée (respect `disableAnimations`) ; cibles ≥ 44 px ;
  sémantique `button` + libellé explicite ; texte non tronqué.
- **A11y** : la progression est annoncée (sémantique live), les motifs de
  rejet sont du **texte** (jamais une couleur seule), l'icône de l'UI d'import
  passe par `AppIcon` (spec icônes 2026-11-12).
- **Deps** : `youtube_explode_dart` ^3.1.0 (YouTube), `crypto` (TOTP Spotify,
  déjà transitif → promu direct pour `depend_on_referenced_packages`),
  `http` déjà présent. Spotify = pathfinder GraphQL + guest token TOTP
  (rapport E-10/E-11), fallback embed 100 titres ; Apple = token developpeur
  scrapé ; SoundCloud = `client_id` scrapé ; Deezer = API publique. Le
  scraping est **fragile par conception** (rapport L-1) : chaque fetcher
  isole son échec derrière `fetch_failed` avec message explicite
  (« playlist publique ? »), jamais de crash.
- **Sécurité/ToS** : usage personnel, endpoints semi-privés (L-5) — documenté
  dans la spec, pas de credential utilisateur manipulé.

## Approches considérées

| # | Approche | Arbitrage |
|---|---|---|
| 1 | **Port complet 5 sources + matching local** (architecture Liner) | Choisi par l'utilisateur. Effort le plus élevé mais fidélité au rapport et à la demande. |
| 2 | Deezer + YouTube seulement | Écarté (utilisateur a choisi les 5). Reste l'architecture de repli si un fetcher s'avère infranchissable. |
| 3 | Matching côté serveur / intermédiaire | Écarté : pas de serveur AnyMusic, tout le projet est local-first. |

**Décision retenue : approche 1**, avec rule of thumb : **un fetcher qui
échoue ne casse pas les autres** — la table de dispatch isole chaque source.

## Décisions de conception

0. **Annulation — décision utilisateur** : **pas d'annulation en v1**.
   Fermer la feuille pendant `running` laisse le job tourner ; en rouvrant la
   feuille, l'état du job courant est restauré (le contrôleur Riverpod vit au
   niveau de la feature, pas de la feuille). Pas de paramètre `abort` sur les
   fetchers, pas de `PopScope` bloquant. Ajout futur possible : l'interface
   `PlaylistSourceLoader` est conçue pour recevoir un signal d'arrêt plus
   tard sans casser ses appelants.
1. **Pipeline** (porté du rapport §4) :
   `detectSource(url)` → `load(url)` (fetcher) → `matchTracks(tracks)`
   (concurrence 4, seuil 75) → si `pending > 0` : revue → `finalize()`
   (création locale) → `completed`.
1b. **Troncatures de sources — règle « jamais de troncature silencieuse »** :
   un import partiel (embed Spotify 100 titres, pages Deezer/Apple bornées)
   est **signalé à l'utilisateur** : le modèle normalisé porte
   `sourceTotal`/`isPartial` et la feuille affiche « X titres récupérés sur
   Y (limite de la source) » avant la revue. Jamais de perte muette.
1c. **Nom de la playlist finalisée** : titre de la source, **éditable par
   l'utilisateur dans la feuille** avant lancement (champ pré-rempli). Le
   dépôt refuse les noms > 100 caractères (`_maxNameLength`, `invalid_name`) :
   le champ impose `maxLength: 100` côté UI pour qu'aucun import n'échoue au
   dernier étape sur un titre long — l'utilisateur voit et corrige, jamais de
   troncature cachée. Ré-import d'une même source = seconde playlist au même
   nom (comportement existant du dépôt, arbitrage sync v2 inchangé).
1d. **Échec systémique du matching** : chaque `Err` de
   `MusicCatalogRepository.search` devient `pending(catalog_lookup_failed)`
   par piste (revue honnête) ; le job passe en `failed(matching_failed)` **seulement**
   si **aucune** piste n'est approuvée et que la cause dominante est
   `catalog_lookup_failed` (tempête 429 / réseau tombé : inutile de proposer
   une revue de 100 lignes sans aucun candidat).
1e. **Historique des jobs** : job **courant uniquement** (décision 5) — pas
   d'écran d'historique ; après `completed`, le bandeau « Ouvrir la
   playlist » reste visible tant que la feuille est ouverte, puis disparaît
   avec elle. Rouvrir la feuille sans job courant = état vierge.
1f. **Spike YouTube (vérification avant engagement)** : avant le lot
   fetcher YouTube, un spike manuel valide que `youtube_explode_dart` ^3.1.0
   récupère métadonnées de playlist **sans solveur de challenge JS** sur
   Android + Windows (le README avertit que certains clients l'exigent pour
   le téléchargement de flux — les métadonnées ne devraient pas). Si le spike
   échoue : repli documenté sur l'approche 2 (Deezer + YouTube via une autre
   voie) plutôt que d'embarquer un runtime Deno dans l'APK.
2. **Modèles domaine purs** (`lib/domain/import/`):
   - `ImportSource` (enum : youtube, spotify, deezer, appleMusic, soundCloud)
     + `detectImportSource(url)` (normalisation https://, host lowercased,
     règles du rapport §5.1) ;
   - `ImportedTrack` (title, artists[], durationMs?, coverUrl?) ;
   - `MatchCandidate` + `TrackMatch` (status approved|pending, score,
     reason: low_confidence | ambiguous | duration_mismatch |
     no_catalog_candidates | catalog_lookup_failed) ;
   - `ImportJob` (statuts du rapport §4.3).
3. **Recherche candidat** : `MusicCatalogRepository.search("$title $artist")`
   — page 0, au plus N candidats examinés (constante, défaut 10) ; similarité
   titre/artiste = normalisation (minuscules, retrait de `feat.`,
   `remaster`, `live`, tags `[n]` — nettoyage du rapport `CB`) + distance de
   Levenshtein normalisée (implémentation maison pure, testée). L'artiste est
   apparié en inclusion (le rapport gère alias RU/translittération — non
   porté, hors marché FR, documenté).
4. **UI** : entrée sur l'écran Playlists (bouton à côté du FAB de création,
   libellé « Importer une playlist », sémantique `button`) → feuille de lien
   (validation `URL`, erreurs `paste_link_first` / `unsupported_link`, champ
   nom pré-rempli avec le titre de la source et `maxLength: 100` — voir 1c)
   → barre de progression dans la feuille (fermeture possible, voir 0) →
   dialogue de revue si doute → bandeau/état `completed` avec action
   « Ouvrir la playlist ». L'annonce de progression passe par la sémantique
   live de la feuille.
5. **Jobs en mémoire** : `ImportController` (AsyncNotifier/Notifier Riverpod)
   détient le job courant ; un seul import à la fois (file d'attente
   refusée proprement).
6. **Finalisation** : `create(name)` puis `addSong` séquentiel (l'idempotence
   du dépôt dédoublonne) ; échec partiel = `finalize_failed` typé, playlist
   déjà créée laissée telle quelle + message (jamais de suppression
   silencieuse).
7. **Constantes** (portées du rapport §5.12) : seuil 75, concurrence
   matching 4, pages Deezer/Apple max 50, Spotify pages max 60 × 100,
   embed Spotify 100 max, timeout recherche 2 500 ms, bonus durée
   30/22/12/2/−20/−100, disqualification > 15 000 ms.

## Risques identifiés

- **Rupture tierce** (L-1) : Spotify pathfinder/TOTP, token Apple,
  `client_id` SoundCloud changent sans préavis → dégradation en erreur typée
  explicite. Détection = tests de contract sur fixtures enregistrées.
- **Fragilité YouTube** : `youtube_explode_dart` parse du reverse-engineered
  (pas d'API key) ; version pinnée.
- **Effort** : le plus gros morceau du projet. Découpage en lots TDD
  (détection → matching → fetchers un par un → UI → revue → finalisation),
  aucun commit cassé.
- **Durées absentes** : certaines sources ne donnent pas la durée → bonus
  durée neutre (0), jamais de disqualification muette.

## Ce que le builder doit décider

- Le découpage exact des fichiers (fetchers : un fichier par source ?) et
  l'ordre des lots de commits.
- Le dimensionnement des timeouts/retries par fetcher (valeurs par défaut
  raisonnables, bornées).
- La granularité des fixtures de test par source (fixtures enregistrées
  manuellement vs synthétiques).
- Le placement exact du bouton d'entrée sur l'écran Playlists (contexte du
  FAB existant) sans casser les golden/size tests existants.
- L'ordre d'implémentation des fetchers (décision : spike YouTube en premier,
  voir 1f).
