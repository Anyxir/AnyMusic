# Synchro « priorité au plus récent » — Plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Supprimer la perte de titres de la synchro PC ↔ téléphone en remplaçant le push par diff (qui déduit des suppressions d'une baseline périmée) par un push d'état complet par playlist avec fusion LWW à réception, union si les deux côtés ont changé, tombstones pour les suppressions, protocole v2 et migration Drift 3→4.

**Architecture:** Chaque appareil pousse l'état complet de ses playlists (`updatedAt`/`updatedBy` par playlist, bumps uniquement sur changement de contenu) ; le récepteur fusionne dans une transaction unique contre une baseline « dernier état convenu » versionnée (vidée à l'upgrade) : un seul côté changé gagne, les deux changés → union, sinon pas d'écriture. Les suppressions voyagent par table de tombstones `(name, deletedAt, deletedBy)` avec règle « le contenu concurrent survit ». Les domaines `library`/`favorites` quittent le fil (bibliothèque locale par appareil, favoris = playlist Liked Songs).

**Tech Stack:** Flutter / Dart, Drift (STRICT tables, `onUpgrade`), Riverpod, Dio, `shared_preferences`, tests `package:test` + boucle locale HttpServer.

**Spec:** `docs/superpowers/specs/2026-10-28-sync-priorite-plus-recent-design.md` (le plan argumente depuis ce document — §n renvoient au spec ; le spec voyage avec le plan).

## Global Constraints

- TDD : chaque tâche a un test rouge prouvé puis vert ; aucun commit sans `flutter analyze` sans issue.
- Commits **en français, sans accent** ; messages exacts donnés par tâche.
- `kSyncApiPrefix = '/sync/v1'` **inchangé** (URL ≠ version de protocole) ; `kSyncProtocolVersion` devient **2**.
- Plafond payload 256 KB conservé (`kMaxPayloadBytes`); **aucune dépendance ajoutée**.
- Aucun changement de design/UI : seules les **copies** de l'écran Réglages changent (champs de `SyncSummary` v2).
- Règle d'or : **aucune perte de titre** — union si conflit ; les suppressions ne se déduisent jamais d'une baseline.
- Codegen : `dart run build_runner build --delete-conflicting-outputs` **avant** tout `flutter analyze` dès qu'un `app_database.g.dart` change.
- Interprétation d'exécution (§3.1/§3.3 du spec) : le dépôt écrit `updated_by = ''` (≡ appareil local) ; le **deviceId réel** est substitué **aux frontières** — comparaisons moteur (`resolve(id) = id.isEmpty ? myDeviceId : id`) et construction du message de push. `main.dart` et la composition root restent donc **inchangés** pour l'identifiant ; seul un `clock` injecté (défaut `DateTime.now`) entre dans le dépôt.

## Review Focus

1. **Pair v1 ou payload v1** → refus clair `protocol_version` aux 3 points (corps POST, header GET snapshot, `DeviceInfo.protocolVersion` avant `pairWithDevice`) + mapping client « 400 sans `protocolVersion` ». Testé en tâche 8 (`full_sync_sans_version_refuse_400_protocol_version`, `snapshot_sans_header_refuse_400_protocol_version`, `pair_sans_version_refuse`) et tâche 10 (`pair_refuse_un_appareil_v1`).
2. **Ancienne baseline persistée** → vidée au chargement (sinon le bug 44→29 se rejoue) : test tâche 5 `ancienne_baseline_sans_version_rechargee_comme_vide`.
3. **Suppression concurrente d'une édition** → le contenu survit et adopte le stamp de la tombstone (convergence cycle suivant) : tests tâches 3 et 7 (`tombstone_locale_conserv_si_contenu_change` / `tombstone_rejete_survient_et_adopte_le_stamp`).
4. **Boucle d'auto-élévation des stamps** → un état distant identique ne déclenche **aucune écriture** (les flux `watchAll` ne re-émettent pas) : test tâche 7 `etat_identique_aucune_ecriture_deuxieme_application`.
5. **Édition locale pendant un cycle** → jamais écrite dans la baseline sans avoir été poussée : test tâche 9 `edition_locale_apres_le_snapshot_absente_de_la_baseline`.

---

## Structure des fichiers

| Fichier | Rôle |
|---|---|
| `lib/data/local/tables/playlist_tables.dart` | + colonnes `updated_at`/`updated_by`, + table `PlaylistTombstones` |
| `lib/data/local/app_database.dart` (+ `.g.dart`) | `schemaVersion 4`, `onUpgrade 3→4` semé |
| `lib/domain/models/song.dart` | `Playlist.updatedAt/updatedBy`, classe `PlaylistTombstone` |
| `lib/domain/repositories/playlist_repository.dart` | contrat : `applyRemoteState(planner)`, tombstones, types `RemoteStatePlan`/`RemoteStatePlanner` |
| `lib/data/local/drift_playlist_repository.dart` | bumps de contenu, tombstones dans `remove`, écriture atomique par planner, `clock` injecté, SQL brut porté |
| `lib/sync/config/sync_config.dart` | `SyncBaseline` versionnée (v2), retrait `liked`/`library` |
| `lib/sync/protocol/sync_protocol.dart` | **réécriture** : `SyncPlaylistState` v2, `SyncTombstone`, `SyncStateMessage`, `SyncStateResponse`, `SyncSnapshot` v2 ; suppression de la hiérarchie `SyncOperation`/`FullSync*`/`SyncDomain*` |
| `lib/sync/engine/sync_engine.dart` | **réécriture** : fusion §7 partagée (push reçu / pull), retrait `library`/`favorites`/`downloadRepo` |
| `lib/sync/transport/sync_server.dart` | validation de version, 3 routes domaine supprimées (404), corps d'erreur avec `protocolVersion` |
| `lib/sync/transport/sync_client.dart` | `pushState`/`snapshot` v2, header `x-protocol-version`, mapping 400 → `protocol_version` |
| `lib/sync/lifecycle/sync_scheduler.dart` | push d'état toujours, reconstruction de baseline §9.4, `SyncSummary` v2 |
| `lib/sync/sync_feature.dart` | `pair()` refuse v1 **avant** `pairWithDevice`, serveur reçoit `baselineOf` |
| `lib/sync/sync_types.dart` | retrait `RecordVersion`, commentaire horloge mis à jour (§2) |
| `lib/app/composition.dart` | `SyncEngine` sans `downloadRepo` |
| `lib/features/settings/presentation/settings_screen.dart` | copies v2 + note bibliothèque + `syncErrorMessage('protocol_version')` |
| Tests : `test/sync/*`, `test/data/local/drift_*`, `test/domain/playlist_repository_contract_test.dart`, fakes `implements PlaylistRepository` | réécriture ciblée par tâche |

---

### Task 1: Documentation + schéma Drift v4 (colonnes + tombstones + migration semée)

**Files:**
- Create/Modify: `docs/superpowers/specs/2026-10-28-sync-priorite-plus-recent-design.md` (déjà écrit), `docs/superpowers/plans/2026-10-28-sync-priorite-plus-recent.md` (ce fichier)
- Modify: `lib/data/local/tables/playlist_tables.dart`, `lib/data/local/app_database.dart` (+ régénérer `app_database.g.dart`)
- Test: `test/data/local/drift_migration_test.dart`

**Interfaces:**
- Produces: colonnes `Playlists.updatedAt` (`integer().withDefault(Constant(0))`) et `Playlists.updatedBy` (`text().withDefault(Constant(''))`), table `PlaylistTombstones {name PK, deletedAt, deletedBy}` (STRICT), `schemaVersion => 4`.

- [ ] **Step 1: Commiter la documentation**

```bash
git add docs/superpowers/specs/2026-10-28-sync-priorite-plus-recent-design.md docs/superpowers/plans/2026-10-28-sync-priorite-plus-recent.md
git commit -m "Docs : conception et plan de la synchro priorite au plus recent"
```

- [ ] **Step 2: Écrire le test de migration v3→v4 (rouge)**

Dans `test/data/local/drift_migration_test.dart`, suivre le motif existant des tests v1→v2/v2→v3 (construire une base au schéma v3 puis ouvrir avec `schemaVersion 4`). Test nommé `v3_v4_seme_updated_at_et_cree_playlist_tombstones` :
- les lignes migrées ont `updated_at > 0` (dans une fenêtre autour de l'heure du test) et `updated_by == ''` ;
- `SELECT * FROM playlist_tombstones` s'exécute (table créée) ;
- réouverture de la même base (déjà v4) : `updated_at` **inchangé** (pas de re-seed) — test d'idempotence `v4_reouverture_ne_reseed_pas`.

- [ ] **Step 3: Lancer le test, constater le rouge**

Run: `flutter test test/data/local/drift_migration_test.dart`
Expected: FAIL (colonnes/table inconnues).

- [ ] **Step 4: Implémenter le schéma v4**

- `playlist_tables.dart` : ajouter les deux colonnes avec défauts, et la classe `@DataClassName('PlaylistTombstoneRow') class PlaylistTombstones extends Table` : `name` (PK via `primaryKey => {name}`), `deletedAt`, `deletedBy`, `isStrict => true`.
- `app_database.dart` : `schemaVersion => 4`, `@DriftDatabase(tables: [Playlists, PlaylistEntries, PlaylistTombstones])`, dans `onUpgrade` un bloc `if (from < 4)` : `m.addColumn` ×2, `m.createTable(playlistTombstones)`, puis seed `UPDATE playlists SET updated_at = <now ms>, updated_by = ''` (via `customStatement` avec paramètre). Mettre à jour le commentaire d'en-tête du fichier (historique v4).

- [ ] **Step 5: Régénérer le code Drift puis analyser**

Run: `dart run build_runner build --delete-conflicting-outputs` puis `flutter analyze`
Expected: No issues found.

- [ ] **Step 6: Le test passe**

Run: `flutter test test/data/local/drift_migration_test.dart`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add lib/data/local/tables/playlist_tables.dart lib/data/local/app_database.dart lib/data/local/app_database.g.dart test/data/local/drift_migration_test.dart
git commit -m "Sync v4 : colonnes updatedAt/updatedBy et table playlist_tombstones"
```

---

### Task 2: Domaine `Playlist` horodaté + dépôt : bumps de contenu uniquement

**Files:**
- Modify: `lib/domain/models/song.dart` (classe `Playlist`), `lib/data/local/drift_playlist_repository.dart`
- Test: `test/data/local/drift_playlist_repository_test.dart`, `test/domain/models/song_test.dart`

**Interfaces:**
- Produces: `Playlist({required id, required name, coverUrl, songs, isLikedSongs, updatedAt = 0, updatedBy = ''})` (égalité de valeur **inclut** les deux champs) ; constructeur dépôt `DriftPlaylistRepository(AppDatabase db, {DateTime Function() clock = DateTime.now})`.
- Attention : toute assertion existante comparant une `Playlist` **chargée** à une `Playlist` **construite** doit être adaptée (les colonnes chargées portent un stamp réel) : comparer champs par champs ou construire l'attendu avec `updatedAt: réel`.

- [ ] **Step 1: Tests rouges — égalité et bumps**

Dans `test/domain/models/song_test.dart` : `playlist_egale_ses_stamps` (deux `Playlist` identiques sauf `updatedAt` → `!=`).
Dans `test/data/local/drift_playlist_repository_test.dart` :
- `create_bump_updated_at_avec_horloge_injectee` : dépôt avec `clock: () => DateTime.fromMillisecondsSinceEpoch(1000)` → `create` retourne `updatedAt == 1000`, `updatedBy == ''`.
- `add_song_et_remove_song_bumpent` : après `addSong` avec `clock` à 2000 puis `removeSong` avec clock à 3000 → `updatedAt == 3000` (et `updatedBy` **réinitialisé à** `''` après avoir été forcé à `'remote-x'` manuellement via exécution SQL — preuve que le bump réécrit bien les deux colonnes).
- `rename_ne_bump_pas` : `clock` avance à 4000, `rename` → `updatedAt` toujours 3000.
- `reorder_ne_bump_pas` : idem après `reorder`.

- [ ] **Step 2: Constater le rouge**

Run: `flutter test test/data/local/drift_playlist_repository_test.dart test/domain/models/song_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implémenter**

- `Playlist` : +2 champs optionnels, `==`/`hashCode` portés.
- Dépôt : paramètre `clock` (défaut `DateTime.now`), helper `_nowMs()` ; `create` écrit `updatedAt: Value(_nowMs())` (et `updatedBy` par défaut `''`) ; `addSong`/`removeSong` : à la fin de la mutation, `UPDATE playlists SET updated_at = _nowMs(), updated_by = '' WHERE id = …` ; `rename`/`reorder`/`getOrCreateLikedSongs` (lecture) inchangés — sauf `getOrCreateLikedSongs` qui **crée** → bump comme `create`.
- Porter les colonnes : `_watchAllSql` (+ `p.updated_at AS p_updated_at, p.updated_by AS p_updated_by`), `_rowsToPlaylists`, `_loadPlaylist`.
- Adapter les assertions existantes du fichier de test qui comparent des `Playlist` chargées (voir Interfaces).

- [ ] **Step 4: Vert + analyse**

Run: `flutter analyze` puis `flutter test test/data/local/drift_playlist_repository_test.dart test/domain/models/song_test.dart test/domain/playlist_repository_contract_test.dart`
Expected: No issues found, PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/models/song.dart lib/data/local/drift_playlist_repository.dart test/data/local/drift_playlist_repository_test.dart test/domain/models/song_test.dart
git commit -m "Playlist : horodatages de contenu bumps seulement sur les mutations de contenu"
```

---

### Task 3: Contrat + dépôt : tombstones de playlist

**Files:**
- Modify: `lib/domain/repositories/playlist_repository.dart`, `lib/data/local/drift_playlist_repository.dart`
- Test: `test/domain/playlist_repository_contract_test.dart`, `test/data/local/drift_playlist_repository_test.dart`
- Fix fakes: `test/features/library/library_controller_test.dart` (`FlakyPlaylistRepository`), `test/features/playlists/playlists_ui_test.dart` (`_FailingLoadRepository`) + tout `implements PlaylistRepository` signalé par l'analyseur.

**Interfaces:**
- Produces (domaine, pur — ni drift ni sync) :
```dart
class PlaylistTombstone { const PlaylistTombstone({required this.name, required this.deletedAt, required this.deletedBy}); final String name; final int deletedAt; final int deletedBy == String; }
Future<Result<List<PlaylistTombstone>, Failure>> listTombstones();
Future<Result<int, Failure>> putTombstone(String name, int deletedAt, String deletedBy); // 1 si écrite/remplacée, 0 si la locale plus récente l'emporte
Future<Result<int, Failure>> purgeTombstonesBefore(int cutoffMs); // nb purgées
```
(`deletedBy` est un `String` ; la classe porte `==`/`hashCode` de valeur.)

- [ ] **Step 1: Tests rouges**

`test/domain/playlist_repository_contract_test.dart` (le contrat tourne sur l'implémentation Drift) :
- `remove_ecrit_une_tombstone` : `create('Road')`, `remove(id)` → `listTombstones()` contient `('Road', now, '')` avec `deletedAt` dans une fenêtre autour de l'heure injectée ;
- `remove_inexistant_n_ecrit_pas_de_tombstone` ;
- `put_tombstone_replace_seulement_si_plus_recent` : put(t=1000) puis put(t=500) → la liste porte encore `deletedAt == 1000` (retour 0) ; put(t=2000) → 2000 (retour 1) ;
- `purge_avant_le_coup` : tombstones à t=1000 et t=5000, `purgeTombstonesBefore(3000)` → 1 purgée, la t=5000 reste ;
- `remove_de_liked_songs_ecrit_quand_meme_une_tombstone` — **non** : Skip. Liked Songs n'est pas supprimable par le dépôt (pas de garde dépôt, §5.2 : le **moteur** garantit) → on ne teste pas ce cas ici.

- [ ] **Step 2: Constater le rouge** (compile : méthodes absentes du contrat)

Run: `flutter test test/domain/playlist_repository_contract_test.dart`
Expected: FAIL (analyse/compilation).

- [ ] **Step 3: Implémenter**

- Contrat : les 3 méthodes + classe `PlaylistTombstone` (dans `song.dart`, à côté de `Playlist`).
- Dépôt : table `playlistTombstones` exposée via `_guard` ; `remove(id)` : dans **la même transaction**, sélectionner le nom **avant** suppression, écrire la tombstone `(name, _nowMs(), '')` puis supprimer ; `putTombstone` : `REPLACE` seulement si `deleted_at` strictement inférieur à l'existant (sinon 0) ; `purgeTombstonesBefore` : `DELETE … WHERE deleted_at < cutoff`.
- Mettre à jour les fakes `implements PlaylistRepository` (méthodes `listTombstones` → `Ok(const [])`, `putTombstone`/`purgeTombstonesBefore` → `Ok(0)`, et `applyRemoteState` de la tâche 4 quand elle arrivera — ici seulement les 3 nouvelles).

- [ ] **Step 4: Vert + analyse**

Run: `flutter analyze` puis `flutter test test/domain/playlist_repository_contract_test.dart test/data/local/drift_playlist_repository_test.dart`
Expected: No issues found, PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/repositories/playlist_repository.dart lib/domain/models/song.dart lib/data/local/drift_playlist_repository.dart test/domain/playlist_repository_contract_test.dart test/data/local/drift_playlist_repository_test.dart test/features/library/library_controller_test.dart test/features/playlists/playlists_ui_test.dart
git commit -m "Depot playlists : tombstones locales, liste, purge et remplacement conditionnel"
```

---

### Task 4: Contrat + dépôt : `applyRemoteState` atomique par planner

**Files:**
- Modify: `lib/domain/repositories/playlist_repository.dart`, `lib/data/local/drift_playlist_repository.dart`
- Test: `test/domain/playlist_repository_contract_test.dart`
- Fix fakes: mêmes fichiers que tâche 3 + tout signalé par l'analyseur.

**Interfaces:**
- Produces (domaine) :
```dart
sealed class RemoteStatePlan { const RemoteStatePlan(); }
final class SkipRemoteState extends RemoteStatePlan { const SkipRemoteState(); }
final class WriteRemoteState extends RemoteStatePlan {
  const WriteRemoteState({this.existingId, required this.name, required this.songs,
    required this.updatedAt, required this.updatedBy});
  final String? existingId; // null = création
  final String name; final List<Song> songs;
  final int updatedAt; final String updatedBy;
}
typedef RemoteStatePlanner = RemoteStatePlan Function(List<Playlist> localPlaylists);
Future<Result<Playlist?, Failure>> applyRemoteState(RemoteStatePlanner planner);
```
- Sémantique : **une transaction** — lecture de toutes les playlists locales (valeur domaine complètes, ordre `watchAll`), appel du planner, exécution du plan. `null` retourné = `SkipRemoteState`.

- [ ] **Step 1: Tests rouges**

`test/domain/playlist_repository_contract_test.dart` :
- `skip_ne_ecrit_rien` : plan `SkipRemoteState` → retour `null`, `updatedAt` et contenu inchangés ;
- `write_cree_avec_les_stamps_fournis` : `existingId: null`, `name: 'Neuve'`, 2 titres, `updatedAt: 4242`, `updatedBy: 'device-b'` → playlist créée avec **ces** stamps (pas l'horloge locale) et les titres dans l'ordre donné ;
- `write_remplace_le_nom_les_titres_et_les_stamps` : playlist existante (id connu) → nom nouveau, liste remplacée dans l'ordre, positions denses `0..n-1`, stamps remplacés ;
- `write_avec_meme_contenu_met_a_jour_uniquement_les_stamps` : plan écrivant la même liste ordonnée → les entrées ne sont **pas** réécrites (ids d'entrées SQLite inchangés — lire `playlist_entries.id` avant/après) et les stamps changent ;
- `planner_recoit_les_playlists_fraiches` : appel 1 écrit ; appel 2 dont le planner lit la liste reçoit le résultat de l'appel 1 (preuve que la lecture est dans la transaction).

- [ ] **Step 2: Constater le rouge**

Run: `flutter test test/domain/playlist_repository_contract_test.dart`
Expected: FAIL (compilation).

- [ ] **Step 3: Implémenter**

Dans `_guard` (donc une transaction) : lire `watchAll().first` **sans** passer par le flux distinct — utiliser une requête équivalente (`_rowsToPlaylists` sur `customSelect(_watchAllSql)`) pour éviter les effets de bord de déduplication ; appeler `planner(locales)` ; `SkipRemoteState` → `Ok(null)` ; `WriteRemoteState` avec `existingId` → mettre à jour `name`/stamps, et si la liste ordonnée d'ids diffère : supprimer les entrées de la playlist et réinsérer les `songs` à positions denses (même encodage que `addSong`) ; `existingId == null` → insérer la playlist (normalisation nom, stamps fournis) + les entrées. Les champs `coverUrl` de playlist et les métadonnées **ne sont pas** touchés (§7.3 du spec). Mettre à jour les fakes (`applyRemoteState` → `Ok(null)`).

- [ ] **Step 4: Vert + analyse**

Run: `flutter analyze` puis `flutter test test/domain/playlist_repository_contract_test.dart`
Expected: No issues found, PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/domain/repositories/playlist_repository.dart lib/data/local/drift_playlist_repository.dart test/domain/playlist_repository_contract_test.dart test/features/library/library_controller_test.dart test/features/playlists/playlists_ui_test.dart
git commit -m "Depot playlists : applyRemoteState transactionnel pilote par un planner pur"
```

---

### Task 5: `SyncBaseline` versionnée v2 (invalidation de l'ancienne forme)

**Files:**
- Modify: `lib/sync/config/sync_config.dart`
- Test: `test/sync/sync_config_test.dart`

**Interfaces:**
- Produces : `class SyncBaseline { const SyncBaseline({required this.playlistSongIds}); const SyncBaseline.empty(); static const int kBaselineVersion = 2; final Map<String, Set<String>> playlistSongIds; toJson() => {'version': 2, 'playlists': …}; }` ; `_loadBaseline` retourne `null` si `json['version'] != 2` (ancienne forme **vidée**, §3.2). Champs `likedSongIds`/`librarySongIds` supprimés.
- Consommateurs (tâches 7/9) : `config.baseline`, `config.saveBaseline(SyncBaseline(…))`, `const SyncBaseline.empty()`.

- [ ] **Step 1: Tests rouges**

`test/sync/sync_config_test.dart` :
- `ancienne_baseline_sans_version_rechargee_comme_vide` : écrire dans les prefs `sync_baseline` un JSON **v1** (`{'liked': ['s1'], 'playlists': {'Rock': ['a','b']}, 'library': []}`) → `SyncConfig.load()` → `config.baseline == null` ;
- `baseline_v2_aller_retour` : `saveBaseline(SyncBaseline(playlistSongIds: {'Rock': {'a'}}))` → nouvelle `load()` → `baseline.playlistSongIds['Rock'] == {'a'}` et `baseline` non null ;
- `json_v1_n_est_plus_produit` : `baseline.toJson()` contient `'version' == 2` et **aucune** clé `liked`/`library`.

- [ ] **Step 2: Constater le rouge**

Run: `flutter test test/sync/sync_config_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implémenter** la forme v2 + le garde de version dans `_loadBaseline`.

- [ ] **Step 4: Vert** — Run: `flutter test test/sync/sync_config_test.dart` → PASS (puis `flutter analyze` : No issues).

- [ ] **Step 5: Commit**

```bash
git add lib/sync/config/sync_config.dart test/sync/sync_config_test.dart
git commit -m "Sync : baseline versionnee v2, ancienne forme videe au chargement"
```

---

### Task 6: Protocole v2 (messages d'état + tombstones, refus v1)

**Files:**
- Modify: `lib/sync/protocol/sync_protocol.dart`, `lib/sync/sync_types.dart`
- Test: `test/sync/sync_protocol_test.dart`

**Interfaces:**
- Produces (remplace toute l'ancienne hiérarchie — les classes suivantes **remplacent** `SyncOperation`/`SyncDomainPayload`/`SyncDomainResponse`/`FullSyncPayload`/`FullSyncResponse`/`SyncSnapshot` ancien) :
```dart
const int kSyncProtocolVersion = 2;
const String kSyncProtocolVersionError = 'protocol_version';
class SyncPlaylistState { name, coverUrl?, songs, updatedAt, updatedBy; toJson/fromJson; }
class SyncTombstone { name, deletedAt, deletedBy; toJson/fromJson; }
class SyncStateMessage { int protocolVersion; DeviceId deviceId; TimestampMs timestamp;
  List<SyncPlaylistState> states; List<SyncTombstone> tombstones; toJson/fromJson; }
class SyncStateResponse { int protocolVersion; DeviceId deviceId; TimestampMs timestamp;
  List<SyncError> failures; toJson/fromJson; }
class SyncSnapshot { int protocolVersion; DeviceId deviceId; TimestampMs generatedAt;
  List<SyncPlaylistState> states; List<SyncTombstone> tombstones; toJson/fromJson; }
```
- `DeviceInfo.fromJson` : `protocolVersion: (json['protocolVersion'] as int?) ?? 1` (absent = v1).
- Supprimés : `SyncOperation` et sous-classes, `SyncDomainPayload`, `SyncDomainResponse`, `FullSyncPayload`, `FullSyncResponse`, l'ancien `SyncSnapshot` (`likedSongs`/`playlists`). Supprimé de `sync_types.dart` : `RecordVersion` ; commentaire de `TimestampMs` mis à jour (l'horloge murale **est** l'arbitre, §2).
- Inchangés : `kMaxPayloadBytes`, `kSyncApiPrefix`, `SyncRoutes`, `songToJson/songFromJson/songsFromJson`, `serializeToJson/deserializeFromJson`, `SyncError`, `DeviceId`/`TimestampMs`, `kLikedSongsName`.

- [ ] **Step 1: Tests rouges**

`test/sync/sync_protocol_test.dart` (réécriture) :
- `etat_playlists_aller_retour` : `SyncPlaylistState(name, coverUrl, songs, updatedAt, updatedBy)` → `toJson` → `fromJson` égal (== de valeur, stamps inclus) ;
- `tombstone_aller_retour`, `message_aller_retour` (2 états + 1 tombstone, `protocolVersion == 2`), `snapshot_aller_retour` (states + tombstones) ;
- `reponse_porte_les_failures` : `SyncStateResponse` avec `SyncError(code: 'invalid_name')` aller-retour égal ;
- `ancien_format_ops_rejete` : `SyncStateMessage.fromJson({'library': …})` lève (champs obligatoires absents) — via `deserializeFromJson` → `Err` (porte d'entrée v1 fermée au format) ;
- `version_est_2`.

- [ ] **Step 2: Constater le rouge** — Run: `flutter test test/sync/sync_protocol_test.dart` → FAIL.

- [ ] **Step 3: Implémenter** la forme v2 (validation stricte des champs obligatoires, `songsFromJson` réutilisé pour les titres ; `updatedAt`/`updatedBy` : `as int?`/`as String?` avec défauts `0`/`''` seulement pour tolérer un champ manquant côté… **non** : strict `as int`/`as String` — un corps sans stamps est un corps invalide, `deserializeFromJson` renvoie `Err`). Supprimer l'ancienne hiérarchie ; corriger l'analyseur (les fichiers qui l'utilisaient seront réécrits dans les tâches 7-9 — pour garder la branche vertueuse à chaque commit, **l'ordre des tâches impose** : cette tâche ne compile qu'après les tâches 7-9 ? **Non** — voir Step 3bis).

- [ ] **Step 3bis: Compiler en intermédiaire** : la suppression de l'ancienne hiérarchie casse engine/scheduler/server/client. **Stratégie** : dans cette tâche, ne supprimer que `kSyncProtocolVersion` ancien + `RecordVersion` si non référencé, et **ajouter** les nouveaux types ; la suppression des anciens types est faite **dans les tâches 7, 8 et 9** qui réécrivent leurs fichiers. Le rouge de cette tâche porte sur les nouveaux types ; le nettoyage complet suit.

- [ ] **Step 4: Vert** — Run: `flutter test test/sync/sync_protocol_test.dart` puis `flutter analyze` → PASS / No issues.

- [ ] **Step 5: Commit**

```bash
git add lib/sync/protocol/sync_protocol.dart lib/sync/sync_types.dart test/sync/sync_protocol_test.dart
git commit -m "Protocole sync v2 : etats de playlists, tombstones et version 2"
```

---

### Task 7: Moteur v2 — fusion LWW, renommages, tombstones (cœur)

**Files:**
- Modify: `lib/sync/engine/sync_engine.dart` (réécriture)
- Test: `test/sync/sync_engine_test.dart` (réécriture), `test/sync/sync_test_support.dart`

**Interfaces:**
- Consumes: `SyncPlaylistState`/`SyncTombstone`/`SyncStateMessage`/`SyncStateResponse`/`SyncSnapshot` (tâche 6), `SyncBaseline` (tâche 5), `RemoteStatePlan`/`applyRemoteState`/`listTombstones`/`putTombstone`/`purgeTombstonesBefore` (tâches 3-4).
- Produits:
```dart
class SyncApplySummary {
  const SyncApplySummary({this.statesWritten = 0, this.playlistsCreated = 0,
    this.songsAdded = 0, this.tombstonesApplied = 0,
    this.mergedContents = const {}, this.removedNames = const {}});
  final int statesWritten; final int playlistsCreated; final int songsAdded;
  final int tombstonesApplied;
  final Map<String, Set<String>> mergedContents; // nom final → ids (écritures)
  final Set<String> removedNames;                 // anciens noms à purger de la baseline
  bool get isEmpty;
}
class SyncEngine {
  SyncEngine({required this.playlistRepo}); // downloadRepo RETIRÉ
  Future<Result<SyncSnapshot, Failure>> snapshot({required String deviceId});
  Future<SyncStateResponse> processState(SyncStateMessage message,
      {required SyncBaseline baseline, required String myDeviceId});
  Future<Result<SyncApplySummary, Failure>> applySnapshot(SyncSnapshot snapshot,
      {required SyncBaseline baseline, required String myDeviceId});
}
```
- Logique partagée : `processState` et `applySnapshot` passent par une privée `_apply(states, tombstones, baseline, myDeviceId) → (SyncApplySummary, List<SyncError>)`. Les deux entrées lisent d'abord `playlistRepo.listTombstones()` (garde §7.0), appliquent les **états**, puis les **tombstones**, puis `purgeTombstonesBefore(now - 30 j)`.

**Algorithme (spec §5.3, §7.0-7.4 — le spec fait foi)** : squelette du planner fourni par le moteur, closures capturant `E`, `baseline`, `myDeviceId`, tombstones connues :
1. `E.name` vide après `trim()` → échec `invalid_name` (dans `failures`), skip.
2. Garde §7.0 : tombstone connue `T.name == E.name && T.deletedAt > E.updatedAt` → `SkipRemoteState`.
3. `E.name == kLikedSongsName` : cible = `getOrCreateLikedSongs()` **avant** `applyRemoteState` (création paresseuse), appariement sur `isLikedSongs || name == kLikedSongsName` dans le planner, **jamais** comme candidat de renommage.
4. Non apparié : si `contenu(E) ≠ ∅` → étape 1 baseline (`baseline[c.name] == contenu(E)`, candidat unique), étape 2 égalité (unique, non vide) → `WriteRemoteState(existingId: c.id, name: E.name, …)` ; étape 3 (`any baseline == contenu(E)`) → skip ; sinon création (`existingId: null`).
5. `MERGE(L, E)` avec clé baseline = `L.name` **avant** renommage : table §7.2 (pas d'entrée → les deux changés → union). Union : ordre du côté `updatedAt` max d'abord, **départage** `resolve(updatedBy)` plus grand à égalité ; ids partagés → entité `Song` **locale**. Stamps : côté gagnant / `max` pour l'union et le renommage. Écriture si `name` **ou** liste ordonnée d'ids **ou** `E.updatedAt > L.updatedAt` diffère ; sinon skip strict. `resolve(x) = x.isEmpty ? myDeviceId : x` **pour comparer uniquement** — le plan transporte les stamps tels quels (`''` autorisé).
6. Tombstones reçues (après les états) : stockées via `putTombstone` dans tous les cas ; Liked Songs → ignorée ; `t.deletedAt <= L.updatedAt` → ignorée (égalité stricte : locale survit) ; `baseline[L.name] == null` **ou** `contenu(L) == baseline[L.name]` → `remove(L.id)` (`tombstonesApplied++`, `removedNames += L.name`) ; sinon → `WriteRemoteState` **contenu identique, nom identique**, stamps = `(t.deletedAt, t.deletedBy)` (contenu survit, §7.4-2).
7. `mergedContents` alimenté à chaque `WriteRemoteState` exécuté (nom final + ids) ; créations → `playlistsCreated++` ; `songsAdded` = titres de `E` absents localement avant écriture.

- [ ] **Step 1: Tests rouges (réécriture complète de `sync_engine_test.dart`)**

Nom de chaque test + assertion clé (fakes réels Drift en mémoire via `sync_test_support.dart` — étendre le harnais pour injecter `baseline` et `myDeviceId`) :
- `sans_baseline_les_deux_cotes_ont_change_union_restaure_les_44` (local 44 ids, distant 29 ids ⊂ 44, `updatedAt` distant max → local = 44 dans l'ordre du plus récent ; local 44 ⊄ distant → union = les 44) ;
- `local_inchange_distant_gagne_la_suppression_se_propage` (baseline {a,b}, local {a,b}, distant {b} → local {b}) ;
- `local_change_distant_inchange_local_gagne` (local {a,b,x}, baseline/distant {a,b} → local conservé tel quel, ordre local) ;
- `les_deux_ont_change_union_ordre_plus_premier_et_entite_locale` (local {a,b} stamps 1000, distant {a,c} stamps 2000 → [a,c,b] ; l'entité `a` locale est conservée si ses métadonnées diffèrent) ;
- `etat_identique_aucune_ecriture_deuxieme_application` (appliquer 2× le même état → le 2ᵉ plan est skip : `updatedAt` inchangé **et** `watchAll().first` n'émet pas — compteur de souscription) ;
- `stamps_distant_plus_recents_seulement_adopte` (contenu identique, distant `updatedAt` 200 → local 100 → `updatedAt == 200` ; inverse : distant 50 → reste 100) ;
- `renommage_simple_par_baseline` (baseline['Road'] == contenu(E) ; local 'Road' → nom devient 'Road trip', contenu local gagnant conservé) ;
- `renommage_par_egalite_sans_baseline_candidat_unique` ;
- `renommage_sur_contenu_vide_cree_un_doublon_sans_perte` (E vide + local vide → création, locale intacte) ;
- `etat_inchange_vs_baseline_sans_match_local_ignore` (étape 3 : pas de création) ;
- `renommage_edition_concurrente_duplique_sans_perte` ;
- `liked_songs_distant_s_applique_sur_getOrCreate` (appareil neuf sans Liked Songs → la ligne créée a `isLikedSongs == true`, contenu de E, stamps de E) ;
- `liked_songs_jamais_renommee_par_le_pair` (E non-Liked, contenu == liked local → liked intact, E créée en playlist ordinaire) ;
- `tombstone_supprime_si_local_inchange` ;
- `tombstone_rejete_survit_et_adopte_le_stamp` (local modifié vs baseline → contenu intact, `updatedAt == t.deletedAt`, `updatedBy == t.deletedBy`, tombstone quand meme stockée) ;
- `tombstone_egale_le_stamp_locale_survit` ;
- `tombstone_sur_liked_songs_ignoree` ;
- `etat_plus_ancien_que_la_tombstone_locale_ignore` (§7.0 : aucune création) ;
- `process_state_renvoie_les_failures` (nom invalide → `failures[0].code == 'invalid_name'`, cycle comptable) ;
- `snapshot_porte_tous_les_etats_incluant_liked_songs_et_les_tombstones` ;
- `purge_des_tombstones_de_plus_de_30_jours` (tombstone à 31 j purgée après apply).

- [ ] **Step 2: Constater le rouge** — Run: `flutter test test/sync/sync_engine_test.dart` → FAIL.

- [ ] **Step 3: Implémenter** le moteur v2 (squelette ci-dessus) ; retirer `downloadRepo`, `downloadIds`, `_applyLibraryOperation`, `_applyFavoriteOperation`, `_upsertPlaylist`, `_updatePlaylist`, l'ancien `processDomain`/`processFullSync`/`applySnapshot(ancien)` ; supprimer l'ancienne hiérarchie `FullSyncPayload`/`SyncOperation`/`SyncDomainPayload`/ancien `SyncSnapshot` de `sync_protocol.dart` (tâche 6 Step 3bis : c'est ici qu'elle disparaît) si plus aucun référencement (scheduler/server/client pas encore réécrits → **l'analyseur signalera** ; corriger en avançant ou reporter la suppression à la tâche 9 au besoin, mais elle doit l'être avant la tâche 11).

- [ ] **Step 4: Vert + analyse** — Run: `flutter analyze` puis `flutter test test/sync/sync_engine_test.dart` → PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/sync/engine/sync_engine.dart test/sync/sync_engine_test.dart test/sync/sync_test_support.dart lib/sync/protocol/sync_protocol.dart
git commit -m "Moteur sync v2 : fusion LWW par playlist, renommages detectes et tombstones"
```

---

### Task 8: Transport v2 — refus v1 aux 3 points, routes domaine supprimées

**Files:**
- Modify: `lib/sync/transport/sync_server.dart`, `lib/sync/transport/sync_client.dart`
- Test: `test/sync/sync_transport_test.dart`

**Interfaces:**
- Produits:
  - `SyncServer({engine, deviceInfo, port, address, allowedDevices, onPairRequest, baselineOf})` où `typedef BaselineOf = SyncBaseline Function()` (`syncServerProvider` le passera en tâche 10 ; les tests passent `() => const SyncBaseline.empty()`).
  - Routes : **supprimées** `POST /library|/playlists|/favorites` (→ 404 du `default`), conservées `health`/`device-info`/`pair`/`snapshot`/`full-sync`.
  - `POST /full-sync` : corps **doit** porter `protocolVersion == 2` sinon 400 `{'error','code': 'protocol_version', 'protocolVersion': 2}` ; succès → `SyncStateResponse` (appel `engine.processState(message, baseline: baselineOf(), myDeviceId: deviceInfo.deviceId)`).
  - `GET /snapshot` : header **`x-protocol-version`** doit valoir 2 sinon 400 `protocol_version` ; réponse = `SyncSnapshot.toJson()` (inclut `protocolVersion`).
  - `POST /pair` : corps **doit** porter `protocolVersion == 2` sinon 400 `protocol_version` ; réponse + `'protocolVersion': deviceInfo.protocolVersion`.
  - **Toutes** les réponses d'erreur serveur (`_sendError`) incluent `'protocolVersion': kSyncProtocolVersion` (discrimine « erreur v2 » d'« absence v2 = pair v1 »).
  - Client : `Future<Result<SyncStateResponse, Failure>> pushState(SyncStateMessage message)` (route `full-sync`) ; `snapshot()` → `Result<SyncSnapshot, Failure>` ; **supprimé** `syncDomain` ; header global `'x-protocol-version': '2'` dans `BaseOptions` ; mapping : **statut 400** sur `pushState`/`snapshot` → si le corps (map) ne porte **pas** `protocolVersion` **ou** porte `code == 'protocol_version'` → `Err(SyncTransportFailure('protocol_version'))`, sinon `Err(SyncTransportFailure('http_400'))`.

- [ ] **Step 1: Tests rouges**

`test/sync/sync_transport_test.dart` (boucle locale, motif existant) :
- `routes_domaine_supprimees_404` : POST `/sync/v1/library`, `/playlists`, `/favorites` → 404 ;
- `full_sync_sans_version_refuse_400_protocol_version` : POST corps v1 (`{'library': …}`) → 400, body `code == 'protocol_version'` ;
- `snapshot_sans_header_refuse_400_protocol_version` ;
- `pair_sans_version_refuse_400_protocol_version` ;
- `snapshot_renvoie_la_forme_v2` (200, `protocolVersion == 2`, tableau `states`) ;
- `client_mappe_400_sans_version_en_protocol_version` : client contre un serveur v1 simulé (réponse 400 `{error:'invalid_payload: …'}` sans `protocolVersion`) → `Err.code == 'protocol_version'` ;
- `client_push_state_renvoie_la_reponse_v2` (aller-retour boucle locale : push → `failures` vides, puis `snapshot()` → état poussé présent).
- conserver les tests santé/appairage/device-not-trusted existants encore applicables.

- [ ] **Step 2: Constater le rouge** — Run: `flutter test test/sync/sync_transport_test.dart` → FAIL.

- [ ] **Step 3: Implémenter** (signatures ci-dessus ; le serveur consomme `engine.processState` de la tâche 7).

- [ ] **Step 4: Vert + analyse** — Run: `flutter analyze` puis `flutter test test/sync/sync_transport_test.dart` → PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/sync/transport/sync_server.dart lib/sync/transport/sync_client.dart test/sync/sync_transport_test.dart
git commit -m "Transport sync v2 : refus v1 aux points de negotiation et routes domaine retirees"
```

---

### Task 9: Scheduler v2 — push d'état toujours, baseline reconstruite §9.4

**Files:**
- Modify: `lib/sync/lifecycle/sync_scheduler.dart`
- Test: `test/sync/sync_scheduler_test.dart` (réécriture)

**Interfaces:**
- Consumes: `engine.snapshot/processState/applySnapshot`, `SyncBaseline(playlistSongIds:)`, `client.pushState/snapshot`, `SyncApplySummary.mergedContents/removedNames`.
- Produits:
```dart
class SyncSummary {
  const SyncSummary({this.statesPushed = 0, this.errors = const [],
    this.applied = const SyncApplySummary(), this.finishedAt, this.skipped = false});
  final int statesPushed; final List<SyncError> errors; final SyncApplySummary applied;
  final int? finishedAt; final bool skipped; bool get isClean => errors.isEmpty;
}
```
(`pushedOperations`/`acceptedOperations` supprimés ; le cycle pousse **toujours**, §9-2.)
- `_buildPayload` supprimé (l'ancienne hiérarchie d'ops disparaît **ici** du scheduler : c'est la fin du Step 3bis de la tâche 6).
- Reconstruction de baseline (§9.4) : `final Map<String, Set<String>> next = { for (s in pushMessage.states) s.name: ids(s) }; next.removeWhere((k, _) => applied.removedNames.contains(k)); next.addAll(applied.mergedContents);` — **jamais** de relecture `engine.snapshot()` après le pull (l'ancien `_baselineOf(merged…)` disparaît).

- [ ] **Step 1: Tests rouges (réécriture de `sync_scheduler_test.dart`)**

- `le_cycle_pousse_l_etat_complet_incluant_liked_songs_et_tombstones` (harnais enregistre le message poussé : toutes les playlists **avec Liked Songs**, stamps résolus : `updatedBy` d'une ligne `''` vaut `config.deviceId` dans le message) ;
- `pull_applique_puis_baseline_reconstruite` : pull renvoie un état distant gagnant → baseline = contenu post-fusion pour cette clé, contenu du push pour les autres ;
- `baseline_inchangee_si_push_echoue` / `si_pull_echoue` / `si_le_pair_renvoie_des_failures` ;
- `edition_locale_apres_le_snapshot_absente_de_la_baseline` (**Review Focus 5**) : le fake client, pendant `pushState`, ajoute un titre localement ; cycle réussit → la baseline contient le contenu **du push** (sans le titre) ; le cycle suivant pousse ce titre (`statesPushed` message contient le titre) ;
- `renommage_reclafe_la_cle_de_baseline` (apply renomme → l'ancienne clé absente, nouvelle présente) ;
- `resume_trop_rapproche_skip` et `sans_appairement_erreur_not_paired` (conservés de l'ancien fichier).

- [ ] **Step 2: Constater le rouge** — Run: `flutter test test/sync/sync_scheduler_test.dart` → FAIL.

- [ ] **Step 3: Implémenter** `_run` v2 (snapshot local → `SyncStateMessage` avec stamps résolus → `pushState` → `snapshot` → `applySnapshot` → baseline conditionnelle §9.4 → `setLastSyncAt` → `SyncSummary`). Le pousser toujours (aucun `if (!payload.isEmpty)`).

- [ ] **Step 4: Vert + analyse** — Run: `flutter analyze` puis `flutter test test/sync/sync_scheduler_test.dart` → PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/sync/lifecycle/sync_scheduler.dart test/sync/sync_scheduler_test.dart
git commit -m "Scheduler sync v2 : push par etat toujours, baseline reconstruite sans relecture"
```

---

### Task 10: Câblage feature — pairing refuse v1, contrats UI Réglages

**Files:**
- Modify: `lib/app/composition.dart`, `lib/sync/sync_feature.dart`, `lib/features/settings/presentation/settings_screen.dart`
- Test: `test/sync/sync_status_controller_test.dart`, `test/features/settings/settings_screen_test.dart`, `test/app/composition_test.dart`

**Interfaces:**
- `composition.dart` : `buildSyncOverrides` construit `SyncEngine(playlistRepo: playlistRepo)` (**paramètre `downloadRepo` retiré** — corriger l'appelant signalé par l'analyseur).
- `sync_feature.dart` :
  - `syncServerProvider` : passer `baselineOf: () => config.baseline ?? const SyncBaseline.empty()` ;
  - `pair()` : **après** `getDeviceInfo()` et **avant** `pairWithDevice` : `if (info.protocolVersion != kSyncProtocolVersion) → state = SyncStatusState(errorCode: 'sync_protocol_version')`, retour `'sync_protocol_version'`, aucune écriture de config.
- `settings_screen.dart` :
  - copie `_SummaryView` : `'${summary.statesPushed} playlist(s) envoyée(s) au pair ; ${applied.playlistsCreated} playlist(s), ${applied.songsAdded} morceau(x) et ${applied.tombstonesApplied} suppression(s) reçus.'` (garder `Key('sync-summary')`, garder la liste `summary.errors` existante) ;
  - note `sync-library-note` (l.587-591) : la propagation des suppressions de téléchargement n'est **plus vraie** → nouvelle copie : `'Les fichiers audio ne sont jamais copiés entre appareils (échange limité à 256 Ko) et chaque appareil garde sa propre bibliothèque de téléchargements.'` ;
  - `syncErrorMessage` : + cas `'protocol_version'` → `'Version du protocole incompatible : mettez à jour AnyMusic sur l'autre appareil.'`.

- [ ] **Step 1: Tests rouges**
  - `sync_status_controller_test` : `pair_refuse_un_appareil_v1` (fake client → `DeviceInfo(protocolVersion: 1)` → retour `'sync_protocol_version'`, `config.pairedDeviceIp == null`) ;
  - `settings_screen_test` : le résumé affiche la nouvelle copie v2 ; la note bibliothèque porte la nouvelle phrase ; `syncErrorMessage('protocol_version')` non vide et sans « error » brut.
- Run: `flutter test test/sync/sync_status_controller_test.dart test/features/settings/settings_screen_test.dart` → FAIL.

- [ ] **Step 2: Implémenter** (signatures ci-dessus).

- [ ] **Step 3: Vert + analyse complète** — Run: `flutter analyze` puis `flutter test test/sync test/features/settings test/app/composition_test.dart` → PASS. Corriger au passage **tous** les fakes `implements PlaylistRepository` et références résiduelles (`FullSyncPayload`, `SyncOperation`, `RecordVersion`, `downloadIds`, `acceptedOperations`) signalés par l'analyseur ; **suppression finale** des anciens types du protocole si tâche 6 Step 3bis l'a différée.

- [ ] **Step 4: Commit**

```bash
git add lib/app/composition.dart lib/sync/sync_feature.dart lib/features/settings/presentation/settings_screen.dart test/sync/sync_status_controller_test.dart test/features/settings/settings_screen_test.dart
git commit -m "Cblage sync v2 : pairing refuse v1, contrats UI reglages mis a jour"
```

---

### Task 11: Porte finale — format, analyse, suite complète

**Files:** tous (correctifs uniquement).

- [ ] **Step 1: Codegen puis format**

Run: `dart run build_runner build --delete-conflicting-outputs` puis `dart format .`
Expected: 0 source change à formater (sinon, reformater et inclure).

- [ ] **Step 2: Analyse**

Run: `flutter analyze`
Expected: No issues found.

- [ ] **Step 3: Suite complète**

Run: `flutter test`
Expected: tous verts (0 skip nouveau ; les 3 skips existants tolérés).

- [ ] **Step 4: Correctifs si nécessaire + commit**

```bash
git add -A
git commit -m "Sync v2 : passe finale format, analyse et suite de tests"
```

---

### Task 12: Builds Windows + Android

- [ ] **Step 1: Build Windows**

Run: `flutter build windows --release`
Expected: BUILD SUCCESSFUL.

- [ ] **Step 2: Build Android**

Run: `flutter build apk --release`
Expected: BUILD SUCCESSFUL (artefact sous `build/app/outputs/flutter-apk/`).

- [ ] **Step 3: Rapport final**

Résumé des artefacts produits + état de la branche (`git log --oneline` des commits du plan) au partenaire.
