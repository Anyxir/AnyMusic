/// Composition de production des features hors-ligne (Phase D, tâche 7).
///
/// Les tâches 4 (téléchargements) et 5 (playlists) ont livré dépôt et
/// services **hors application** : les providers de la feature lèvent par
/// défaut (placeholders jetables) et n'ont d'existence réelle qu'une fois
/// surchargés ici, au montage. Ce module regroupe ces overrides pour que
/// `main.dart` (production) et les tests de montage lus ce fichier partagent
/// **le même câblage**, seuls l'exécuteur de base et le dossier de stockage
/// étant injectés (fichier + `%LOCALAPPDATA%` en production, mémoire +
/// temporaire en test).
///
/// Discipline (pattern existant de `main.dart`) : `overrideWithValue` sur des
/// instances déjà construites — jamais un provider qui jette silencieusement
/// en production, jamais de `dart:io` ni de réseau dans le domaine ; tout se
/// passe dans la couche composition, qui importe `data/` et `features/`.
library;

import 'dart:io';

import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/data/downloads/listen_free_quality_stream_source.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/data/lyrics/lyrics_repository.dart';
import 'package:anymusic/data/downloads/local_first_stream_resolver.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/domain/repositories/playlist_repository.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/sync/engine/sync_engine.dart';
import 'package:anymusic/sync/sync_feature.dart';
// En Riverpod 3.x, `Override` n'est pas ré-exporté par `flutter_riverpod.dart`
// mais par `misc.dart` (même package, aucune dépendance nouvelle).
import 'package:flutter_riverpod/misc.dart' show Override;

/// Overrides de la feature **téléchargements** (Phase D, tâche 4) :
///
/// 1. `downloadsRepositoryProvider` → [LocalDownloadRepository] : transfert
///    GET via [apiClient] (le client HTTP du montage), dossier réel
///    [storageDirectory] (fichiers + index `downloads.json`), résolution des
///    flux par [networkResolver] (en production, le résolveur réseau ;
///    en test, un faux) et énumération des qualités par
///    [ListenFreeQualityStreamSource] sur le même client — le repli 320 kbps
///    est donc câblable ;
/// 2. `streamResolverProvider` → [LocalFirstStreamResolver] : le **décorateur
///    local-d'abord** posé sur la même instance de dépôt — priorité au
///    fichier local, repli réseau sinon. C'est cette surcharge qui rend la
///    lecture hors-ligne possible : le lecteur ne voit qu'un `StreamResolver`
///    et n'a pas bougé d'une ligne.
///
/// L'ordre des deux overrides est le seul contraint : le dépôt est construit
/// **avant** le résolveur qui le référence (même instance partagée).
List<Override> buildDownloadOverrides({
  required ListenFreeApiClient apiClient,
  required StreamResolver networkResolver,
  required Directory storageDirectory,
}) => buildDownloadWiring(
  apiClient: apiClient,
  networkResolver: networkResolver,
  storageDirectory: storageDirectory,
).overrides;

/// Overrides de la feature **playlists** (Phase D, tâche 5) :
/// `playlistRepositoryProvider` → [DriftPlaylistRepository] sur la base
/// [database] fournie par l'appelant — `main.dart` ouvre un fichier réel
/// (`fileConnection`), les tests une base mémoire (`memoryConnection`),
/// jamais un DAO mocké. La connexion (création, fermeture, pragmas) reste la
/// responsabilité de l'appelant : ce module ne construit que le dépôt.
List<Override> buildPlaylistOverrides({required AppDatabase database}) => [
  playlistRepositoryProvider.overrideWithValue(
    DriftPlaylistRepository(database),
  ),
];

/// Câblage **téléchargements** complet : le dépôt construit une seule fois et
/// les overrides qui le publient. `main()` et les tests partagent ce câblage.
typedef DownloadWiring = ({
  LocalDownloadRepository downloads,
  List<Override> overrides,
});

/// Construit le dépôt de téléchargements puis ses overrides.
DownloadWiring buildDownloadWiring({
  required ListenFreeApiClient apiClient,
  required StreamResolver networkResolver,
  required Directory storageDirectory,
}) {
  final downloads = LocalDownloadRepository(
    resolver: networkResolver,
    qualitySource: ListenFreeQualityStreamSource(apiClient),
    client: apiClient.client,
    directory: storageDirectory,
  );
  final covers = OfflineCovers(storageDirectory, apiClient.client);
  OfflineCovers.current = covers;
  return (
    downloads: downloads,
    overrides: [
      downloadsRepositoryProvider.overrideWithValue(downloads),
      // Pochettes enregistrées avec les morceaux téléchargés.
      offlineCoversProvider.overrideWithValue(covers),
      // Paroles enregistrées avec les morceaux téléchargés.
      offlineLyricsStoreProvider.overrideWithValue(
        OfflineLyricsStore(storageDirectory),
      ),
      // Paroles des morceaux écoutés sans être téléchargés.
      lyricsCacheProvider.overrideWithValue(
        OfflineLyricsStore(
          storageDirectory,
          folder: 'lyrics-cache',
          maxFiles: 500,
        ),
      ),
      streamResolverProvider.overrideWithValue(
        LocalFirstStreamResolver(
          downloads: downloads,
          network: networkResolver,
        ),
      ),
    ],
  );
}

/// Câblage **playlists** complet : dépôt Drift + overrides.
typedef PlaylistWiring = ({
  DriftPlaylistRepository playlists,
  List<Override> overrides,
});

/// Construit le dépôt de playlists puis ses overrides.
PlaylistWiring buildPlaylistWiring({required AppDatabase database}) {
  final playlists = DriftPlaylistRepository(database);
  return (
    playlists: playlists,
    overrides: [playlistRepositoryProvider.overrideWithValue(playlists)],
  );
}

/// Overrides de la **synchronisation LAN** (Phase F, v2 « le plus récent
/// gagne ») : le moteur reçoit le dépôt playlists réel (même instance que
/// celle publiée aux features) — aucune seconde ouverture de base. La
/// bibliothèque de téléchargements ne traverse plus le protocole.
List<Override> buildSyncOverrides({required PlaylistRepository playlistRepo}) {
  return [
    syncEngineProvider.overrideWithValue(
      SyncEngine(playlistRepo: playlistRepo),
    ),
  ];
}
