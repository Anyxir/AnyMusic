# Synchronisation LAN (Phase F)

Synchronisation **locale** entre deux instances d'AnyMusic (Windows ↔ Android,
ou deux postes du même réseau). Aucun serveur externe, aucun compte : les
données passent directement d'un appareil à l'autre sur le port **28899**.

## Ce qui est synchronisé

| Donnée | Identité | Sens |
| --- | --- | --- |
| Favoris (« Liked Songs ») | `id` du morceau côté source | ajout / retrait |
| Playlists utilisateur | **nom normalisé** (les ids Drift sont locaux) | création / ajout / retrait de morceaux / suppression |
| Bibliothèque de téléchargements | `id` du morceau côté source | **suppressions uniquement** |

Les **fichiers audio ne traversent pas le réseau**. Les payloads sont bornés à
256 Ko : un ajout distant de téléchargement est refusé explicitement
(`sync_protocol_library_transfer_out_of_scope`) plutôt qu'accepté à tort. Un
morceau supprimé sur un appareil est retiré de la bibliothèque de l'autre ; un
morceau ajouté reste local à l'appareil qui l'a téléchargé.

Un renommage de playlist est vu comme une suppression + une création (v0) : le
nom est l'identité. Liked Songs est protégé et ne peut être ni créé ni supprimé
via les opérations de playlist.

## Déroulement d'un passage

1. **Push** — le planificateur compare l'état local à la dernière référence
   (`SyncBaseline`) et envoie les différences en opérations :
   `POST /sync/v1/full-sync`.
2. **Pull** — il lit l'état du pair :
   `GET /sync/v1/snapshot`.
3. **Fusion locale (union)** — favoris et morceaux ajoutés, playlists créées si
   absentes, ordre local conservé, morceaux distants ajoutés à la fin.
4. **Référence** — la nouvelle référence n'est enregistrée que si le pair n'a
   signalé aucune erreur ; sinon les opérations seront rejouées.

Il n'y a **pas de résolution de conflits** : la sémantique est l'union des
ajouts et la propagation des suppressions. Une opération reçue deux fois est
idempotente (morceau déjà présent, playlist déjà absente, etc.).

Déclencheurs :

- bouton **« Synchroniser maintenant »** (jamais amorti) ;
- retour au premier plan (`resumed`) ;
- passage en arrière-plan (`paused`) si l'option « Synchroniser en
  arrière-plan » est active — best-effort, l'OS peut suspendre l'app.

Les passages automatiques sont amortis à **20 s** (`kSyncAutoInterval`). Une
seule synchronisation s'exécute à la fois : la porte FIFO `SyncGate` sérialise
les appels.

## Appairage

1. Activer la synchronisation sur les deux appareils (ouvre le port 28899).
2. Sur l'appareil A, lire son adresse dans **Réglages → Cet appareil**.
3. Sur l'appareil B, saisir cette adresse dans **Appareil associé**, puis
   **Associer**.

Le handshake lit `GET /sync/v1/device-info` (identité du pair), enregistre
l'identifiant dans la configuration, puis annonce l'appareil appelant via
`POST /sync/v1/pair` afin que l'hôte l'ajoute à sa liste de confiance. La liste
est partagée avec le serveur : un appareil appairé en cours de session est
accepté sans redémarrage.

Liste de confiance vide = mode premier appairage (tout appareil est accepté).
Dès qu'un appareil est appairé, le serveur restreint les routes de données aux
identifiants connus ; les autres reçoivent `403 device_not_trusted`.

## Sécurité — hypothèses explicites

- Le canal est **HTTP en clair** (Android : `usesCleartextTraffic`), sans
  chiffrement ni authentification forte : l'appareil est identifié par un UUID
  auto-déclaré (`x-device-id`). **À utiliser sur un réseau de confiance.**
- L'appairage est TOFU : le premier appareil qui demande l'association est
  accepté. Il n'y a pas de code PIN ni de confirmation sur l'hôte.
- Aucune donnée ne quitte le réseau local ; l'application ne contacte pas de
  service de synchronisation.

## Protocole

| Méthode | Route | Rôle |
| --- | --- | --- |
| GET | `/sync/v1/health` | disponibilité (sans auth) |
| GET | `/sync/v1/device-info` | identité du pair (handshake) |
| POST | `/sync/v1/pair` | demande d'appairage |
| GET | `/sync/v1/snapshot` | favoris + playlists du pair |
| POST | `/sync/v1/full-sync` | opérations des trois domaines |
| POST | `/sync/v1/{library,playlists,favorites}` | opérations d'un domaine (usage avancé) |

Types d'opération : `create`, `update` (patch `addSongs` / `removeSongs`),
`delete`. Chaque opération porte une `version` (`deviceId`, `counter`,
`timestamp`). Les payloads sont validés à la réception ; au-delà de
`kMaxPayloadBytes` (256 Ko) le serveur répond `413` et n'applique rien.

Timeouts client : connexion 2 s, réception 10 s (le pair écrit dans SQLite
avant de répondre). Pas de retry automatique : un échec est remonté à
l'utilisateur avec un code stable (`sync_transport_timeout`,
`sync_transport_connection_error`, `sync_not_paired`, `sync_disabled`, …).

## Dépannage

| Symptôme | Cause probable |
| --- | --- |
| « Serveur indisponible : le port 28899 est peut-être déjà utilisé » | autre instance d'AnyMusic ou autre logiciel sur le port |
| « Appareil injoignable » | appareil éteint, réseau différent, pare-feu Windows, sync non activée |
| « Appareil non autorisé » | appairage refusé des deux côtés ; dissocier puis réassocier |
| La synchronisation ne fait rien | aucune modification depuis le dernier passage, ou passage automatique amorti (< 20 s) |

Sous Windows, le pare-feu demande l'autorisation d'écoute au premier lancement.
Sous Android, l'application doit être au premier plan pour recevoir les
requêtes (pas de service de premier plan) ; la synchronisation poussée depuis
l'autre appareil fonctionne tant que l'écran est actif.

## Tests

- `test/sync/sync_protocol_test.dart` — aller-retours JSON, entrées invalides,
  borne 256 Ko.
- `test/sync/sync_gate_test.dart` — FIFO, exception isolée, porte fermée.
- `test/sync/sync_engine_test.dart` — playlists par nom, favoris, idempotence,
  bibliothèque en suppression seule, fusion d'instantané.
- `test/sync/sync_transport_test.dart` — serveur HTTP réel en boucle locale :
  health, device-info, snapshot, push, 413, 403, appairage.
- `test/sync/sync_scheduler_test.dart` — deux « appareils » réels (Drift
  mémoire) reliés par HTTP : push, pull, suppressions, référence, pannes.
- `test/features/settings/settings_screen_test.dart` — activation, adresse
  invalide sans réseau, appairage/désappairage, cibles d'action.
