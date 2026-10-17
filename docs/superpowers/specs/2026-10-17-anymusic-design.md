# AnyMusic — Spécification de conception

- **Date** : 2026-10-17
- **Statut** : approuvée par le commanditaire (conception validée, option audio A : `just_audio`, repli `media_kit`)
- **Audit de référence** : `docs/LISTENFREE_AUDIT.md` (Phase 0, vérifications du 2026-10-17)
- **Usage retenu** : application **personnelle locale**, non distribuée publiquement

---

## 1. Objectif

Construire **AnyMusic**, application musicale Flutter pour **Windows et Android**, avec une identité **Liquid Glass sombre et dorée**, une bibliothèque locale (favoris, playlists, historique), une recherche et une lecture audio **réellement fonctionnelles**.

Le projet n'est ni une maquette ni un prototype : chaque bouton essentiel doit être opérationnel, et aucune intégration réseau simulée ne doit être présentée comme réelle.

## 2. Portée

### 2.1 Dans la portée

- Recherche de musique et navigation (artiste/album/fiche morceau) sur les endpoints **vérifiés** de l'audit.
- Lecture audio réelle en flux direct (MP4/AAC, lecture seule).
- Lecteur complet, mini-lecteur persistant, file d'attente, répétition, aléatoire.
- Favoris, playlists **locales**, historique d'écoute — persistés localement, disponibles sans réseau.
- Accueil, bibliothèque, paramètres, gestion des états chargement/vide/erreur.
- Tests unitaires, widget et intégration ciblés ; vérifications distinctes Windows et Android.

### 2.2 Hors portée (exclu explicitement)

- Vidéo et prévisualisation vidéo (toute fonctionnalité `/video`, « shorts », rooms).
- Écritures distantes : playlists/rooms ListenFree, `/offline/downloads` (non confirmées par l'audit).
- Téléchargement permanent d'audio ; tout cache limité à ce dont la lecture a strictement besoin.
- Compte utilisateur, synchronisation cloud, backend distant, télémétrie.
- Production d'APK/EXE ou toute compilation de distribution **sans accord explicite** du commanditaire.
- Toute distribution publique de l'application (suspendue, voir §11).

## 3. Contraintes (issues de l'audit et du commanditaire)

| # | Contrainte | Conséquence de conception |
|---|---|---|
| C1 | Lecture seule, aucun téléchargement permanent, aucune écriture distante | `data/remote` n'expose que des opérations GET ; aucune méthode d'écriture réseau n'est écrite |
| C2 | Aucune requête agressive | Un seul appel par opération, timeout 8 s, pas de retry en boucle, backoff 1 s×n uniquement sur 429, annulation des recherches obsolètes |
| C3 | Fournisseur derrière une abstraction | `domain/` ne connaît ni HTTP ni ListenFree ; toute la connaissance du fournisseur vit dans `data/remote` |
| C4 | Compatibilité audio **non acquise** | Preuve de lecture réelle MP4/AAC obligatoire sur Windows **et** Android avant de construire les fonctionnalités audio par-dessus (voir §9) |
| C5 | Risque juridique documenté, aucune affirmation d'autorisation | Source et incertitudes affichées dans Paramètres ; mentions dans le README ; distribution suspendue |
| C6 | Aucun secret en dur | Aucune clé n'est requise (audit §3.4) ; aucun code secret n'est introduit |
| C7 | Aucun livrable compilé sans accord | Les vérifications s'arrêtent avant `build` de distribution |

## 4. Architecture

### 4.1 Découpage

```
lib/
  main.dart
  app/                 # bootstrap, root widget, thème appliqué, routing
  core/                # config, erreurs typées, journalisation, thème/tokens, utilitaires, clock
  domain/              # modèles immuables, contrats de repositories, cas d'usage (aucune dépendance Flutter ni HTTP)
  data/
    remote/            # client ListenFree, DTO, mapping DTO→domaine, politiques de fallback/annulation
    local/             # Drift/SQLite (favoris, playlists, historique), préférences
    repositories/      # implémentations des contrats du domaine (seule couche qui relie remote et local)
  features/
    home/ search/ player/ library/ favorites/ playlists/ history/ settings/
  shared/widgets/      # composants réutilisables (cartes, états vides/erreur, glass surfaces)
```

### 4.2 DAG de dépendances (strictement descendant)

`features/* → domain ← data/repositories` ; `data/repositories → data/remote + data/local` ; `tout → core`.  
`domain/` **n'importe** ni `package:http`, ni Drift, ni Flutter. Toute violation est une erreur d'architecture (test d'import prévu, §10).

### 4.3 Gestion d'état

- **Riverpod 3.x** (`flutter_riverpod` 3.4.3) : un Notifier/AsyncNotifier par feature, état immutable à égalité de valeur.
- `ref.watch` pour l'affichage, `ref.read(notifier)` dans les callbacks, `ref.listen` pour les effets.
- Aucun `StateProvider` legacy, aucun `get_it`/`package:provider`.

### 4.4 Navigation

- **GoRouter** (18.1.0) unique, monté via `MaterialApp.router`.
- Shell à branches préservées (`StatefulShellRoute.indexedStack`) pour : Accueil, Recherche, Bibliothèque, Paramètres.
- Mini-lecteur ancré au-dessus de la barre de navigation du shell.
- `errorBuilder` 404, transitions respectant la réduction des animations.

## 5. Modèle de domaine (extraits)

```dart
class Song { id, title, artists(List<String>), albumName?, durationSeconds?, coverUrl?, sourceUrl? }
class MediaStream { url, qualityLabel, container, bitrateKbps? }   // container = 'mp4'
enum PlaybackStatus { idle, loading, playing, paused, completed, failed }
class PlayerState { current?, queue, index, status, position, duration?, volume, shuffle, repeatMode, error? }
class Favorite / Playlist / PlaylistEntry / HistoryEntry  // locaux, clés stables
```

Tous les modèles sont **immuables** et sans méthode réseau. Chaque modèle de lecture porte l'information `hasPlayableStream` : **aucune action de lecture n'est affichée active sans flux exploitable** (audit §4).

### 5.1 Contrats de repositories

```dart
abstract interface class MusicCatalogRepository {
  Future<Result<SearchPage, CatalogFailure>> search(String query, {int page});
  Future<Result<SongDetail, CatalogFailure>> song(String id);
  Future<Result<List<Song>, CatalogFailure>> suggestions(String id, {int limit});
  Future<Result<ArtistDetail, CatalogFailure>> artist(String id);
  Future<Result<List<Song>, CatalogFailure>> artistSongs(String id, {int page});
  Future<Result<AlbumDetail, CatalogFailure>> album(String id);
}
abstract interface class StreamResolver { Future<Result<MediaStream, StreamFailure>> resolve(Song song); }
abstract interface class LibraryRepository { /* favoris, playlists, historique : locaux, streamables */ }
```

Chaque retour est un `Result<T, F>` scellé (jamais un `throw` au-delà de la frontière) ; les `Failure` portent un **code stable + paramètres typés**, jamais une chaîne localisée.

## 6. Couche remote (`data/remote`)

### 6.1 Client

- `package:http` (1.6.0) avec `Client` injecté → testable par `MockClient`.
- **Bases candidates** (ordre de repli, constaté sur le site officiel) : `backend2.listenfree.in/api` → `music-api2…workers.dev/api` → `backend.listenfree.in/api` → `music-api…workers.dev/api`.
- Politique : première réponse 2xx gagne ; **429** → attente `1 s × (n+1)` puis base suivante ; autre erreur → base suivante ; échec de toutes → `Failure.network/…` **sans nouvelle boucle**.
- Timeout 8 s par tentative ; toutes les recherches obsolètes sont **annulées** (`CancelToken` par saisie).
- Mode dégradé : si toutes les bases échouent, l'écran passe en état d'erreur explicite, jamais en contenu inventé.

### 6.2 DTO et mapping

- Un DTO par réponse réelle observée (audit §3.1), tolérant aux champs absents (`nullable`), strict sur `id`, `name` et `downloadUrl`.
- Mapping DTO→domaine **testé** : champs inconnus ignorés, champs manquants → `null`, `downloadUrl[]` → `List<MediaStream>` avec `container='mp4'` déduit du type MIME constaté (`audio/mp4`), qualité lue du libellé (`"320kbps"` → 320).
- **Aucune écriture** : le client n'expose que des GET.

### 6.3 Erreurs traitées explicitement

`noConnection`, `timeout`, `httpError(status)`, `invalidJson`, `incompleteData`, `streamExpired`, `unsupportedCodec`, `playbackInterruption`, `searchCancelled`, `rateLimited`. Reprises bornées (une seule séquence de repli, puis échec).

## 7. Couche locale (`data/local`)

- **Drift 2.35.2 + `drift_flutter` 0.3.1** (SQLite réel, WAL géré par le plugin).
- Tables : `favorites`, `playlists`, `playlist_entries` (avec `position`), `history_entries` (avec `played_at`, `play_count`), `song_cache` (métadonnées seulement).
- Index sur les clés métier ; une transaction par mutation ; `watch` scopé pour les listes.
- **Rétention historique** : 200 entrées les plus récentes, dédoublonnées par morceau sur une fenêtre de 24 h ; purge à l'écriture, bouton « Effacer l'historique ».
- Aucune donnée locale n'est envoyée sur le réseau. Aucun cache de pochettes au-delà d'une image mémoire/disque bornée (`cacheWidth` imposé).

## 8. Lecteur audio

### 8.1 Moteur (option A approuvée)

- **`just_audio` 0.10.6** comme abstraction unique.
- Windows : `just_audio_windows` 0.2.3 (**WinRT MediaPlayer**, MP4/AAC via Media Foundation, contrôles média système).
- Android : implémentation native ExoPlayer de `just_audio`, + `audio_service` 0.18.19 pour notification/écran verrouillé et `audio_session` 0.2.4 pour interruptions.
- **Repli documenté** : `media_kit` 1.2.6 + `media_kit_libs_audio` 1.0.7 (libmpv) si la preuve de lecture échoue sur l'une des plateformes.

### 8.2 Comportements

État unique `PlayerState` piloté par un `PlayerNotifier` : lecture/pause, précédent/suivant, position (seek), volume là où la plateforme le permet, file d'attente, `repeatMode` (off/all/one), `shuffle`, et gestion des erreurs `failed` avec message lisible.  
Mini-lecteur : pochette, titre/artiste, play/pause, ouverture du lecteur complet, barre de progression fine — **sans duplication** des autres contrôles.  
Transitions d'état (idle→loading→playing→paused→completed→failed) **couvertes par tests**.

### 8.3 Portes d'entrée obligatoires (condition C4)

1. **Preuve Windows** : lecture réelle d'un MP4/AAC distant (`aac.saavncdn.com`, Range) → position progresse, pause/seek fonctionnels, aucun décodage en échec.  
2. **Preuve Android** : même scénario sur émulateur/appareil.  
3. Les deux preuves sont exécutées **avant** toute construction par-dessus le lecteur (file d'attente, mini-lecteur, intégration UI complète). Résultats consignés dans le rapport de phase ; en échec → bascule documentée sur `media_kit`.

## 9. Design system Liquid Glass sombre et doré

- Tokens à deux niveaux (primitifs nommés par valeur mesurée, slots sémantiques par rôle) exposés via `ThemeExtension` ; **toutes** les couleurs/valeurs vivent dans `lib/core/theme/`.
- Palette : fonds `#000000`/charbon, surfaces translucides fumées, accent **or doux**, secondaire **champagne**, texte blanc cassé/gris clair, **erreur distincte de l'or** (rouge accessible, contraste ≥ 4,5:1).
- Surfaces glass : translucidité + blur **borné** (arrière-plan seulement, jamais toute la fenêtre), reflets fins, dégradés sombres, ombres douces ; repli sans flou lorsque `disableAnimations`/performances l'exigent.
- Typographie embarquée (pas de `google_fonts`), échelle cohérente, espacements réguliers.
- Windows : densité confortable à la souris (≥ 44 px de cible, survols) ; Android : zones tactiles ≥ 44 px, SafeArea, clavier et rotations gérés.
- Reduced motion honoré partout (`disableAnimations` de `MediaQuery`).

## 10. Tests

| Niveau | Contenu | Exécution |
|---|---|---|
| Unitaires | DTO→domaine (happy/absent/corrompu), `Result`/`Failure`, fallback de bases, politique d'annulation, transitions du lecteur, file d'attente, favoris/playlists/historique, rétention | Toujours |
| Repositories | Contre `MockClient` (réponses simulées réalistes issues de l'audit) ; aucun mock de DAO, Drift testé sur base mémoire réelle | Toujours |
| Widgets | Navigation/shell, recherche (états chargement/vide/erreur/réseau coupé), favoris, playlists, mini-lecteur, lecteur complet, thème sombre doré, largeurs 360/800/1440 px | Toujours |
| Architecture | Test d'imports : `domain/` sans `package:http`/Drift/Flutter | Toujours |
| Fournisseur | Recherche réelle + résolution de flux contre l'API | **Désactivables** (`--dart-define=LIVE_TESTS=true`), marqués **non exécutés** (jamais « réussis ») quand l'accès manque |
| Intégration | Lancement → recherche → lecture → favori persistant → relance | Quand l'environnement le permet |

Aucun test ne sera déclaré réussi sans sortie exécutée et consignée.

## 11. Sécurité, légal, respect du fournisseur

- Aucune clé/secrets en code ; aucun en-tête secret journalisé ; les logs n'incluent jamais de token.
- **Paramètres → Source musicale** : origine (ListenFree/JioSaavn via API non officielle), date de vérification, lien vers les CGU, **avertissement explicite** : aucune autorisation de redistribution n'est établie, l'intégration n'est présentée comme ni autorisée ni officielle.
- Distribution publique : **suspendue** tant que les autorisations nécessaires ne sont pas clarifiées auprès de `support@listenfree.in`.
- Aucun contournement de protection, aucune limitation de fournisseur violée.

## 12. Critères de terminé

- Architecture documentée (ce document + `docs/LISTENFREE_AUDIT.md`).
- Endpoints utilisés = uniquement ceux confirmés à l'audit ; tout nouvel endpoint est vérifié avant usage.
- Recherche réelle et lecture réelle démontrées (preuves Windows **et** Android).
- Favoris/playlists persistés après redémarrage (test).
- États chargement/vide/erreur sur les fonctions principales (tests widget).
- Windows et Android vérifiés séparément, résultats consignés.
- Aucune fonction vidéo, aucun secret intégré, aucun bouton essentiel factice, aucun livrable compilé sans accord.
