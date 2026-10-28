# Conception : synchro « le plus récent gagne », zéro perte de titres

Date : 2026-10-28. Statut : validé par l'utilisateur (décisions §2) ;
relecture interne en trois passes (v1 → v2 → v3). Ce texte intègre les
correctifs des trois passes : baseline invalidée, renommage sur contenu vide,
tombstone vs contenu concurrent, lecture dans la transaction, reconstruction
de baseline, priorité des règles d'horodatage, négociation v1 client ET
serveur, portée réelle du chantier.

## 1. Problème

La synchro PC ↔ téléphone fait perdre des titres : 44 titres sur le PC, 29
après synchro ; des titres parfois supprimés.

Cause racine (analysée) :

1. **Le push calcule un diff contre une `SyncBaseline` périmée** et en déduit
   des `DeleteOperation` ; le récepteur les applique à l'aveugle.
2. **La baseline n'est écrite que si `peerErrors.isEmpty`** et le récepteur ne
   met jamais la sienne à jour.
3. **L'identité d'une playlist est son nom normalisé** : renommer =
   supprimer + créer.

## 2. Décisions utilisateur (non négociables)

| Question | Décision |
|---|---|
| Conflit playlist | **Le plus récent gagne** (horloge murale, ms) |
| Égalité de timestamp | **Départage** : `deviceId` plus grand gagne |
| Architecture | **Push par état complet + fusion au récepteur** (le diff-op quitte le chemin playlist/favoris) |
|Suppressions de playlist | **Suivies** via tombstones `(name, deletedAt, deletedBy)` |
| Quel geste fait gagner | **Contenu seulement** (ajout/retrait/création). Réordonnance/renommage ne déclenchent **jamais** la victoire |
| Éditions simultanées | **Union des titres** si les deux côtés ont changé le contenu ; sinon le côté changé gagne |
| Bibliothèque / téléchargements | **Plus de synchro** : chaque appareil garde la sienne |

Note de cohérence : `sync_types.dart` documentait « les timestamps ne servent
pas à résoudre les conflits ». La décision utilisateur **contredit ce
commentaire** : l'horloge murale devient l'arbitre ; le commentaire est mis à
jour. Avec des horloges non synchronisées, l'appareil à l'horloge rapide gagne
les conflits — assumé.

Hors périmètre :

- Pas d'`id` UUID (identité = nom, §5), pas d'horodatage par titre.
- Pas de porte-feuille multi-gestionnaires.
- **Pochette** : aucun geste de mutation de `coverUrl` n'existe dans le
  dépôt (aucune méthode) → `coverUrl` **voyage dans le message d'état mais
  n'est jamais écrit à l'application** (comportement strictement inchangé,
  aucun arbitrage à définir).
- Diff de palettes : hors périmètre.

## 3. Modèle de données (schéma Drift v3 → v4)

### 3.1 Colonnes et tables

- `playlists.updated_at` : `INTEGER NOT NULL DEFAULT 0` (ms, horloge murale).
- `playlists.updated_by` : `TEXT NOT NULL DEFAULT ''` (`deviceId` du dernier
  changement de contenu ; **`''` ≡ appareil local** — sémantique assumée du
  domaine, voir §3.3).
- Nouvelle table **`playlist_tombstones`** (STRICT) :
  `(name TEXT NOT NULL PRIMARY KEY, deleted_at INTEGER NOT NULL,
  deleted_by TEXT NOT NULL)` — création dans `onUpgrade` quand `from < 4`.
- Migration `onUpgrade(3→4)` : `ALTER TABLE` des deux colonnes (défauts ci-
  dessus, valides sur STRICT) puis `UPDATE playlists SET updated_at = <now
  ms>, updated_by = ''`. **La migration ne dépend d'aucun deviceId** (seed
  `''` ≡ local) → **aucun réordonnancement de `main()`** nécessaire (la base
  s'ouvre avant le chargement de `SyncConfig`).
- `_watchAllSql` (SQL brut) **et** `_rowsToPlaylists` / `_loadPlaylist` :
  porter les deux colonnes.
- Domaine `Playlist` : `updatedAt`/`updatedBy` **optionnels, défauts `0` /
  `''`** → les tests existants qui construisent des `Playlist` **ne bougent
  pas** ; `_sameContent` délègue à `Playlist.==` (rien à y écrire). Effet
  connu et bénin : le seed de migration change l'égalité → une émission
  parasite de `watchAll` au premier lancement v2 (rebuild unique, sans boucle
  — les stamps ne croissent ensuite que par événements réels).

### 3.2 Invalidation de la baseline à l'upgrade (clé de la récupération)

`SyncBaseline` gagne un champ `version: 2` ; un JSON sans version (ancienne
forme, lu par `_loadBaseline` qui l'ignore aujourd'hui) → **baseline vidée au
chargement**, côté local, sans dépendance entre couches.

Sans baseline au premier cycle, les deux côtés paraissent « changés » →
**union** (§7.2) → les 44 vs 29 referont l'union et les titres encore portés
par l'un des deux sont restaurés (§8).

**Hypothèse de §8 explicite** : la récupération suppose que (a) les deux
appareils ont rechargé leur config v2 (baseline vidée) et (b) aucune route
n'accepte encore du v1 (§4) — donc aucun cycle « mixte » v1/v2 possible.

### 3.3 Quand `updated_at` est incrémenté (règle « contenu seulement »)

| Gestes | Bump ? |
|---|---|
| Création, `addSong`, `removeSong` | **Oui** (`updated_by` = deviceId local) |
| Renommage, réordonnancement | Non |

Le dépôt reçoit **horloge et deviceId injectés** (constructor, défaut
`DateTime.now()` ; même injection pour les bumps de contenu et l'écriture des
tombstones — une seule règle, testable). La composition root fournit les deux.
Contrat : les méthodes de contenu bumpent (les sites d'appel UI ne changent
pas) ; la méthode d'application d'état distant (§7.3) écrit les stamps **de
l'état distant**, jamais l'heure locale.

## 4. Protocole v2

- `kSyncProtocolVersion` : 1 → 2. `kSyncApiPrefix` **reste `'/sync/v1'`**
  (préfixe d'URL ≠ version de protocole — choix explicite, aucun churn de
  routes inutile).
- **Refus v1 — trois points de négociation** :
  1. **`/pair`** : la réponse porte le `protocolVersion` du pair ; un champ
     absent vaut 1. `pair()` dans `sync_feature.dart` **valide avant
     `pairWithDevice`** → échec `protocol_version` (aujourd'hui le résultat
     du pairing best-effort est ignoré et un pair v1 serait appairé).
  2. **POST d'état** : le serveur refuse un corps sans `protocolVersion: 2`
     avec l'échec typé `protocol_version` (message : mettre à jour l'autre
     appareil).
  3. **GET snapshot** : le serveur exige/renvoie `protocolVersion: 2`.
  - Côté client face à un pair **v1 qui répond 400 sans champ version**
    (son `fromJson` plante sur le corps v2) : le client **mappe tout 400
    sans `protocolVersion` en échec `protocol_version`** (erreur claire, pas
    `full_sync_failed: 400` générique).
- **Messages** :
  - Push : `SyncStateMessage { protocolVersion, deviceId, timestamp,
    states: SyncPlaylistState[], tombstones: SyncTombstone[] }` ;
    `SyncPlaylistState { name, coverUrl, songs[], updatedAt, updatedBy }` ;
    `SyncTombstone { name, deletedAt, deletedBy }`.
  - Réponse : `SyncStateResponse { protocolVersion, deviceId, timestamp,
    failures: [{code, message}] }` — **succès de cycle = transport OK +
    `failures` vide** (condition d'écriture de baseline, §9).
  - Pull : `GET .../snapshot` → `SyncSnapshotV2 { protocolVersion, deviceId,
    states[], tombstones[] }`.
- Les domaines `library` et `favorites` **disparaissent du fil** : les 3
  routes `POST /library`, `/playlists`, `/favorites` sont **supprimées
  (404)** — aucune porte d'entrée v1 dans le moteur v2 ; l'ancienne
  hiérarchie `FullSyncPayload`/`SyncDomainPayload`/`SyncOperation` n'est plus
  produite ni consommée. Portée : `sync_protocol.dart` (réécriture majeure),
  `sync_client.syncDomain`, routes serveur, `engine.processDomain/processFullSync`,
  comptage `pushedOperations`, `engine.downloadIds` + `downloadRepo` dans le
  moteur (retrait).
- Liked Songs = playlist ordinaire pour le protocole, garde-fous §5.2 ;
  téléchargements hors fil ; plafond 256 KB conservé (loin d'atteindre).
- Évolution future si le plafond tape : n'envoyer que les playlists modifiées
  (approche 3). Hors cycle.

## 5. Identité, Liked Songs, renommage

### 5.1 Identité

Nom **`trim()` non vide, sensible à la casse** (code actuel : « Road » ≠
« road »). Aucun changement de normalisation.

### 5.2 Liked Songs

- Appariement fixe sur le nom `kLikedSongsName` ; **jamais cible ni candidat
  de détection de renommage** (§5.3) ; tombstone sur ce nom → **ignoré**.
- **Appareil sans Liked Songs locale** (création paresseuse au premier
  favori) : un état distant `Liked Songs` va **toujours** par
  `getOrCreateLikedSongs()` — jamais par le chemin création générique (qui
  produirait une seconde ligne homonyme non-marquée et briserait l'identité).
- Les garde-fous sont **à porter par le moteur** : le dépôt (`rename`,
  `remove`) n'en a aucun aujourd'hui ; l'invariant n'existe que dans
  l'UI feature. Le moteur refuse aussi toute tombstone/renommage venant du
  pair sur ce nom.
- Elle entre dans la baseline sous sa clé « Liked Songs ».

### 5.3 Détection de renommage (état distant `E` sans correspondance de nom)

Uniquement si `contenu(E) ≠ ∅` (sinon → étape 4 directement) ; **une seule
règle s'applique, dans l'ordre** :

1. **Match baseline** : une locale non apparjée `L` unique avec
   `contenu(E) == B[L.name]` → renommer `L` en `E.name`.
2. **Match égalité** : une locale non apparjée **unique** `L` avec
   `contenu(E) == contenu(L) ≠ ∅` → renommer `L` en `E.name`.
3. **Rien à faire** : une clé de baseline `k` quelconque vérifie
   `B[k] == contenu(E)` → l'état distant est **inchangé** depuis la dernière
   synchro → **ignorer `E`** (pas de création).
4. Sinon → **création** de `E.name` (jamais de suppression déduite).

Plusieurs candidats aux étapes 1-2 → on descend dans la suite (jamais de
choix au hasard).

**Clé de baseline utilisée par `L` : son nom AVANT adoption du renommage** —
la détection et la fusion §7.2 lisent `B[ancienNom]` ; relire `B[E.name]`
après adoption perdrait la détection (duplication).

Cas résiduels **acceptés et documentés** : renommage + édition concurrente →
pas de match → duplication de contenu, zéro perte (on refuse le matching
« sous-ensemble » : il pourrait vider la mauvaise playlist). Deux créations
homonymes indépendantes → union au premier contact (irréversible, sans
perte).

## 6. Contenu : définition

**`contenu(P)` = ensemble des `song.id`** — l'ordre en est **exclu** (un
réordonnancement n'est jamais un changement) ; les métadonnées d'un morceau
déjà présent (même id, titre différent) ne sont ni détectées ni arbitrées
(identique au diff actuel qui ne compare que des ids). L'**ordre** des titres
suit le côté gagnant (§7.2).

## 7. Fusion au récepteur (cœur)

Ordre d'application : **états d'abord, tombstones ensuite**. Une seule
implémentation partagée par les deux entrées (`processFullSync` côté serveur,
`applySnapshot` côté client).

### 7.0 Garde-fou d'entrée

Tombstone locale `T` avec `T.name == E.name` et `T.deletedAt > E.updatedAt`
→ **ignorer `E`** (pas de création d'un état plus ancien que la suppression).

### 7.1 Appariement

`E.name` → locale de même nom ; sinon §5.3 ; Liked Songs selon §5.2.

### 7.2 Merge du contenu `MERGE(L, E)` — `L` éventuellement renommée en `E.name`

- **Détection** : `localChanged = contenu(L) != B[L.name]` (clé au nom
  **avant** renommage), `remoteChanged = contenu(E) != B[L.name]` ;
  **pas d'entrée de baseline → les deux considérés changés → union** (§3.2).
- Table :

| localChanged | remoteChanged | Contenu résultant |
|---|---|---|
| non | non | inchangé |
| oui | non | **local gagne** |
| non | oui | **distant gagne** |
| oui | oui | **union** |

- **Union, ordre** : ordre du côté au `updatedAt` maximal d'abord (départage
  `deviceId` si égal), puis les titres absents de l'autre côté dans leur ordre
  relatif. Id partagé → entité `Song` **locale** conservée (métadonnées :
  pas un champ de conflit, §6).
- **Horodatage résultant** : côté gagnant → ses stamps ; union →
  `max(updatedAt)` + `updatedBy` correspondant ; renommage adopté →
  `max(updatedAt)` des deux, nom de `E`.
- **Titre absent localement** : le payload porte les `Song` complets ;
  échec d'insertion → échec typé dans `failures` (jamais de perte
  silencieuse).
- **Règle d'écriture (priorité unique, corrige la contradiction v2)** : on
  écrit **si le nom, la liste ordonnée des ids, OU les stamps diffèrent** ;
  à contenu et nom identiques on **adopte malgré tout `max(updatedAt)`** s'il
  est supérieur (les stamps restent véridiques pour l'arbitrage des
  tombstones §7.4). Pas de boucle : les stamps ne croissent que par de vrais
  événements (bump de contenu, adoption d'une tombstone §7.4) ; un état
  identique à st identiques → **aucune écriture**, flux non re-déclenchés.

### 7.3 Atomicité : décision ET écriture dans UNE transaction

La **lecture de `L`, la décision de merge et l'écriture** se font dans la
même transaction Drift (relecture de `L` à l'intérieur). Une édition locale
survenue avant la transaction est alors vue par le merge (union ou victoire
locale — jamais écrasée silencieusement), jamais perdue par une écriture
calculée sur un état périmé.

Nouvelle méthode transactionnelle du contrat `PlaylistRepository`
(`applyRemoteState`-style) : nom + liste ordonnée de titres + stamps, en une
transaction ; sert créations (stamps = ceux de `E`, pas l'heure locale),
renommages, remplacements. `coverUrl` non écrit (§2).

### 7.4 Tombstones

- **Émission** : supprimer une playlist localement → dans **la même
  transaction** que la suppression, lire le nom et écrire
  `(name, now, deviceId)` (couture interne au dépôt ; horloge/deviceId
  injectés §3.3). Contrat `remove(id)` inchangé pour les appelants.
- **Stockage** : toute tombstone reçue est stockée (`REPLACE` si
  `deleted_at` plus grand) pour être re-poussée.
- **Application** (après les états), locale `L` de ce nom :
  1. `deletedAt <= L.updatedAt` → **ignorer** (locale au moins aussi
     récente). **À égalité stricte, la locale survit** — pas de départage
     `deviceId` sur tombstones (l'ambiguïté ne supprime jamais = direction
     zéro-perte assumée, complément de §2).
  2. `contenu(L) != B[L.name]` (local **changé** depuis la dernière synchro ;
     pas d'entrée → **inchangé** pour les tombstones, contrairement à §7.2 —
     défenseur : la suppression doit pouvoir se propager au premier cycle
     post-upgrade quand aucune baseline n'existe) → **le contenu survit**
     (suppression concurrente d'une édition = édition gagne, arbitrage
     zéro-perte de §2) : **ne pas supprimer**, et **adopter
     `updatedAt = max(updatedAt, deletedAt)`, `updatedBy = deletedBy`** →
     l'état re-poussé porte ce stamp **plus grand** que la tombstone → au
     cycle suivant, le device supprimeur l'accepte (§7.0 : `>` strict) et
     **re-crée la playlist avec le contenu complet → convergence sans perte
     au cycle suivant**.
  3. Sinon → **supprimer** `L` (suppression normale propagée).
- **Course renommage ↔ suppression** (sans perte, convergente) : tombstone
  sur l'ancien nom alors que la locale a changé de nom → nom différent →
  aucun effet ; l'état renommé est recréé côté émetteur une fois,
  convergence au cycle suivant. Jamais de perte dans ce sens.
- **GC** : purge des tombstones de plus de **30 jours** à chaque cycle
  réussi ; seules les retenues sont re-poussées.
- **Unlike concurrent** (effet secondaire assumé de l'union) : un retrait de
  favori concurrent d'un ajout côté pair est ressuscité par l'union —
  arbitrage voulu « zéro perte ».

## 8. Cas post-upgrade : récupération 44 → 29

1. Migration v3→v4 sème des stamps « frais » (§3.1) ; baseline vidée (§3.2) ;
   table de tombstones neuve (aucune suppression héritée).
2. Premier cycle : appariement par nom, **pas de baseline → union** → les 44
   (et tout titre encore présent ailleurs) reparaissent des deux côtés ;
   écriture minimale si déjà identiques.
3. Baseline écrite en fin de cycle réussi → cycles suivants normaux (§7.2).
4. Hypothèses : les deux côtés en v2, aucun chemin v1 (§3.2).

## 9. Cycle scheduler v2

1. **Snapshot local** (avant toute écriture) : états de toutes les playlists
   (Liked Songs comprise) + tombstones du dépôt.
2. **Push** : POST `SyncStateMessage` → réponse v2. **Toujours pousser** à
   chaque cycle (aucune condition de vacuité : quelques Ko pour 44 titres ;
   état et tombstones vides sont un message valide).
3. **Pull** : GET snapshot v2 → appliquer les états (§7) puis les tombstones
   (§7.4).
4. **Succès = push OK (transport + `failures` vides) ET pull OK** → alors
   seulement, **réécrire la baseline en reconstruction complète** :
   - la nouvelle baseline est **rebâtie de zéro à chaque écriture** (jamais
     filtrée depuis l'ancienne — corrige la clé fantôme qui rendrait §5.3-3
     un « ignorer » permanent) ;
   - `B_new[name] = contenu après fusion` pour les identités touchées par le
     pull (calculé **en mémoire**, jamais par relecture du dépôt — corrige la
     race édition-locale-dans-le-cycle) ;
   - `B_new[name] = contenu du snapshot de push` pour les identités non
     touchées (une édition locale post-snapshot reste détectée au cycle
     suivant) ;
   - clés re-nommées d'après les renommages adoptés ; identités créées
     post-snapshot → absentes de `B_new` → traitées « changées » au cycle
     suivant (direction sûre).
5. **Échec → baseline inchangée.** Pas de relecture de `shared_prefs` en
   cours de cycle ; écriture fin de cycle seulement (un crash tronquant
   l'écriture pousse vers plus d'union → sûr dans le sens zéro-perte).

## 10. Portée d'implémentation (arbre réel)

- **`lib/sync/protocol/sync_protocol.dart`** : réécriture majeure (messages
  v2, suppression de la hiérarchie ops/domaines ; nouveaux codes
  `protocol_version`).
- **`lib/sync/engine/sync_engine.dart`** : fusion partagée §7 ; retrait
  `library`/`favorites` + `downloadIds`/`downloadRepo` ; **nouvelles
  dépendances** : baseline (injetée depuis `SyncConfig` via la composition
  root) et tombstones (dépôt playlists).
- **`lib/sync/lifecycle/sync_scheduler.dart`** : snapshot d'états remplace
  `_buildPayload` ; baseline fin de cycle §9.4 ; `SyncSummary` v2.
- **`lib/sync/config/sync_config.dart`** : `SyncBaseline.version = 2`,
  vidage de l'ancienne forme, retrait `likedSongIds`/`librarySongIds`.
- **`lib/sync/transport/sync_server.dart` + `sync_client.dart`** : corps v2,
  3 points de négociation (§4), **suppression des 3 routes domaine (404)**,
  mapping client 400-sans-version → `protocol_version`.
- **`lib/sync/sync_feature.dart`** : `pair()` valide `protocolVersion`
  **avant** `pairWithDevice` ; `SyncStatusController`/`SyncStatusState` sur
  `SyncSummary` v2.
- **`lib/features/settings/presentation/settings_screen.dart`** : lit
  `summary.acceptedOperations` / `applied.likedSongsAdded|playlistsCreated|
  songsAdded` / `summary.errors` (champs v1) → contrat v2 (**compteurs
  réinventés** : états fusionnés, tombstones appliquées, échecs typés) ;
  `syncErrorMessage` absorbe `protocol_version` et les codes `failures`.
- **`lib/data/local/`** : `playlist_tables.dart`, `app_database.dart` (+ `.g.dart`
  via build_runner), `drift_playlist_repository.dart` (SQL brut, mapping,
  méthodes transactionnelles, injections horloge/deviceId, tombstones dans
  `remove`, garde Liked Songs hors compétence — le moteur garantit §5.2).
- **`lib/domain/`** : `Playlist` (+2 champs optionnels), `PlaylistRepository`
  (contrat d'application d'état).
- **`lib/app/composition.dart`** : câblage deviceId/horloge → dépôt,
  baseline → moteur. **`lib/main.dart` inchangé** (migration sans deviceId,
  §3.1).
- **UI feature** : les écrans ne changent pas (les tombstones sont gérées par
  le dépôt dans `remove`).
- **Tests** : toute la suite `test/sync/**` réécrite (protocole changé) ;
  tests de migration 3→v4 ; tests de fusion (table §7.2), renommage (§5.3),
  tombstones (§7.4 dont la règle 2), Liked Songs (§5.2), refus v1 (§4 aux 3
  points + routes 404), règle d'écriture §7.2 (pas de boucle de stamps) ;
  tests data existants inchangés sur `Playlist` (défauts §3.1).
- Porte utilisateur inchangée : synchro manuelle + périodique, même chemin.

## 11. Critères d'acceptation (tests)

1. Push = état complet, **jamais** d'opération de suppression déduite d'une
   baseline périmée ; baseline v1 vidée au chargement (§3.2).
2. Réordonnance locale ne fait rien perdre (l'ordre n'est pas un changement).
3. Ajouts concurrents des deux côtés → **union**, rien ne disparaît.
4. Retrait unilatéral → propagé.
5. Baseline inconnue (post-upgrade) → union restaurée des 44 vs 29 (§8).
6. **Suppression vs contenu concurrent** : tombstone + local modifié depuis la
   baseline → contenu survit, stamps adoptés, convergence au cycle suivant
   (§7.4-2) ; tombstone + local inchangé → supprimé ; à égalité → locale
   survivit ; Liked Songs jamais touché ; GC 30 j.
7. Renommage simple → appliqué, ni doublon ni perte ; renommage sur contenu
   vide → création ; renommage + édition → duplication acceptée ; état
   distant inchangé vs baseline → ignoré ; clé de baseline au nom avant
   renommage.
8. Écriture stricte : état identique + st identiques → aucun write ; st plus
   récentes → adoption sans boucle (§7.2).
9. Liked Songs : règle commune, `getOrCreateLikedSongs` côté récepteur neuf,
   jamais supprimable ni renommée par le pair.
10. Aucune opération `library`/`favorites` sur le fil ; les 3 routes domaine
    répondent 404 ; `POST`/`GET` sans `protocolVersion: 2` → échec
    `protocol_version` ; un pair v1 ne peut pas être appairé (validation
    avant `pairWithDevice`) ; 400 sans version côté client mappé en
    `protocol_version`.
11. Migration 3→v4 semée (heure, `updated_by = ''`) et idempotente.
12. `flutter analyze` sans issue, `flutter test` vert, `dart format` propre ;
    builds Windows + Android.
