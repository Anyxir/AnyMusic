# Audit technique et juridique — ListenFree (AnyMusic, Phase 0)

- **Date des vérifications** : 2026-10-17
- **Environnement** : Windows 11 (build 10.0.26300), Flutter 3.47.6 stable, Dart 3.13.5
- **Méthode** : requêtes HTTP limitées et non agressives (une salve unique par endpoint, GET uniquement), lecture du site et de ses assets publics, lecture des spécifications OpenAPI publiques.
- **Pièces jointes** : `docs/audit/backend-swagger-openapi.json` (schéma officiel du backend), `docs/audit/voxgig-listenfree_0.1.0.json` (schéma du SDK non officiel Voxgig).

> Aucun test n'est déclaré réussi sans exécution réelle. Les codes, en-têtes et extraits de corps ci-dessous sont la sortie observée.

---

## 1. Sources consultées

| Source | URL | Résultat |
|---|---|---|
| Site officiel | https://listenfree.in/ | SPA React/Vite (HTML 200, contenu rendu côté client) |
| Doc API officielle du backend | https://backend.listenfree.in/docs | Accessible — interface Scalar « Music API Documentation » |
| Schéma OpenAPI du backend | https://backend.listenfree.in/swagger | Accessible — OpenAPI 3.1.0, 15 opérations, archivé |
| Robots | https://listenfree.in/robots.txt | `User-agent: * / Allow: /` + sitemap |
| Conditions d'utilisation | https://listenfree.in/terms (contenu extrait du bundle JS) | Accessible — « Effective date: Feb 20, 2025 » |
| Politique de confidentialité | https://listenfree.in/privacy (contenu extrait du bundle JS) | Accessible |
| Pages légales connexes | `/cookie-policy`, `/dmca`, `/disclaimer`, `/about`, `/faq` | Présentes dans le bundle |
| SDK non officiel Voxgig | https://www.voxgig.uk/voxgig-sdk/listenfree-sdk et https://github.com/voxgig-sdk/listenfree-sdk | Accessible — MIT, généré depuis un schéma OpenAPI |
| Registre tiers | https://www.freepublicapis.com/listenfree-api | Accessible — métadonnées du SDK Voxgig |
| Bundle JS du site officiel | https://listenfree.in/assets/index-1-7HGASC.js (1 171 851 octets) | Analyse des endpoints réellement utilisés par le produit |

**Absence de documentation officielle d'API complémentaire** : aucun dépôt GitHub officiel ListenFree, aucune page « developers », aucun schéma OpenAPI publié sur `listenfree.in` lui-même, aucun document de quotas, ni politique de cache, ni règles de redistribution.

---

## 2. Cartographie réelle des services

Le produit ListenFree n'utilise pas une mais **plusieurs bases** (constat dans le bundle officiel) :

```
As = https://backend.listenfree.in/api          ← base documentée dans /docs
Ds = https://backend2.listenfree.in/api         ← base non documentée
ks = https://music-api.albatross0071.workers.dev/api   ← worker Cloudflare tiers
os = https://music-api2.albatross0071.workers.dev/api  ← worker Cloudflare tiers
T5 = https://listenfreelyrics.abdulazeezmd060.workers.dev/api  (paroles)
     https://lrclib.net                                        (paroles)
     https://auth.listenfree.in/v1                             (Appwrite — comptes)
     https://cloud.appwrite.io/v1, 2 bases Supabase            (données utilisateur)
     https://c.saavncdn.com/…                                  (CDN de pochettes)
```

Mécanisme de repli observé côté site officiel : le client construit une **liste d'URL dans l'ordre** (`backend2 → music-api2 → backend → music-api` pour la recherche typée, ordre différent pour la recherche globale), les essaie séquentiellement avec un timeout de 1 s, **passe à la base suivante** en cas de réponse non-2xx, et attend `1 s × (indice+1)` avant de réessayer en cas de 429. C'est ce que nous reproduirons (sans jamais boucler après une erreur définitive).

---

## 3. Endpoints — vérifiés le 2026-10-17

### 3.1 Confirmés et fonctionnels (réponses réelles observées)

Base utilisable : **`https://backend2.listenfree.in/api`** (identique sur les deux workers). **Aucune authentification, aucune clé, aucun en-tête secret n'a été envoyé** pour ces appels.

| # | Méthode + chemin | Paramètres | Réponse observée |
|---|---|---|---|
| 1 | `GET /api/search` | `query*` (recherche globale) | `200 {"success":true,"data":{topQuery,songs,albums,artists,playlists…}}` |
| 2 | `GET /api/search/songs` | `query*`, `limit`, `page` | `200 {"success":true,"data":{"total":87,"start":0,"results":[…]}}` |
| 3 | `GET /api/search/artists` | `query*`, `limit`, `page` | `200 {"success":true,"data":{"total":2439,"start":-1,"results":[…]}}` |
| 4 | `GET /api/songs` | `ids` (liste) ou `link` | `200 {"success":true,"data":[{…}]}` |
| 5 | `GET /api/songs/{id}` | `id*` | `200 {"success":true,"data":[{…métadonnées + downloadUrl…}]}` |
| 6 | `GET /api/songs/{id}/suggestions` | `limit` | `200 {"success":true,"data":[…]}` |
| 7 | `GET /api/albums` | `id` ou `link` | `200 {"success":true,"data":{id,name,year,songs,…}}` |
| 8 | `GET /api/artists/{id}` | `id*`, `page`, `songCount`, `albumCount`, `sortBy`, `sortOrder` | `200 {data:{name,bio,topSongs,topAlbums,similarArtists,…}}` |
| 9 | `GET /api/artists/{id}/songs` | `id*`, `page`, `sortBy`, `sortOrder` | `200 {"success":true,"data":{"total":87,"songs":[…]}}` |
| 10 | `GET /api/playlists` | `id` ou `link`, `page`, `limit` | `200 {"success":true,"data":{…}}` (playlist publique existante) |

Exemple réel expurgé (`GET /api/search/songs?query=adele&limit=1` → 200) :

```json
{"success":true,"data":{"total":87,"start":0,"results":[{
  "id":"WQhKX4KX","name":"Skyfall","type":"song","year":"2012",
  "duration":286,"language":"english","url":"https://www.jiosaavn.com/song/skyfall/…",
  "album":{"id":"17551313","name":"Skyfall","url":"…"},
  "artists":{"primary":[{"id":"610905","name":"Adele",…}]},
  "image":[{"quality":"500x500","url":"https://c.saavncdn.com/…"}],
  "downloadUrl":[…]
}]}}
```

**Origine du catalogue confirmée** : les champs `url` pointent vers `www.jiosaavn.com`, les images vers `c.saavncdn.com`, les fichiers audio vers `aac.saavncdn.com`. ListenFree est un **agrégateur non officiel de JioSaavn** (cela correspond à ce que ses propres CGU appellent « unofficial APIs »).

### 3.2 Documentés mais non fonctionnels actuellement

Base **`https://backend.listenfree.in/api`** (celle décrite par `/docs`) : **tous** les endpoints testés ont répondu :

```
500 {"success":false,"message":"upstream request failed with status 403"}
```

Testés : `/api/search`, `/api/search/songs`, `/api/songs/{id}`, `/api/albums`, `/api/artists/{id}` (2026-10-17). Erreur côté ListenFree vers son propre amont (403), indépendante de notre client. **Conséquence : l'API « officielle et documentée » est aujourd'hui hors service.**

### 3.3 Non confirmés / non testés

| Endpoint | Statut |
|---|---|
| `GET /api/search/albums`, `GET /api/search/playlists` | Documentés dans le schéma, **non testés** (non nécessaires à la V1) |
| `GET /api/artists`, `GET /api/artists/{id}/albums` | Documentés, non testés |
| Création/modification/suppression de playlists côté ListenFree | **Aucune opération d'écriture documentée** sur la base backend (le schéma Voxgig prétend des `POST/PUT/DELETE /playlists` avec JWT, **non vérifiés et non retrouvés** dans le schéma officiel du backend) |
| `/offline/downloads` (schéma Voxgig) | **Absent du schéma officiel du backend** — non confirmé |
| `/listening-rooms`, `/songs/{id}/video` (schéma Voxgig) | Absents du schéma officiel du backend — non confirmés |
| Schéma Voxgig (`servers: https://listenfree.in/api`) | **Réfuté** : `GET https://listenfree.in/api/search?q=…` renvoie le **HTML du site** (200 text/html), pas de l'API. La base déclarée par Voxgig n'existe pas en l'état. |

**Conclusion sur les endpoints** : seuls les **10 endpoints en lecture** de la section 3.1 peuvent être considérés comme confirmés. Les écritures distantes (playlists ListenFree), l'offline et les rooms ne le sont pas et resteront hors périmètre.

### 3.4 Authentification, quotas, limites

- **Aucune clé API** requise pour les endpoints confirmés (vérifié : appels réussis sans aucun en-tête d'authentification).
- **Aucun en-tête de quota** (`ratelimit`, `x-ratelimit-*`, `retry-after`) observé sur les réponses.
- **Quotas serveur non documentés**. Le site officiel applique une limite **côté client** pour les suggestions : message « Rate limit exceeded, try after 5 mins », 3 tentatives / 5 min, et 10 min si non connecté. À respecter ailleurs : sobriété identique.
- **CORS** : aucun `access-control-allow-origin` renvoyé par `backend2` → l'API n'est pas pensée pour le web direct ; sans conséquence pour Flutter (Windows/Android), à garder en tête si une cible web était ajoutée.
- **Authentification produit** : `auth.listenfree.in/v1` (Appwrite) + Supabase pour comptes, favoris synchronisés, rooms. **Hors périmètre AnyMusic** (bibliothèque locale).

---

## 4. Formats audio et mécanisme de lecture (vérifié réellement)

Test exécuté sur un morceau réel : `GET /api/songs/WQhKX4KX` (Adele — Skyfall) sur `backend2` :

```
downloadUrl = [
  {"quality":"12kbps", "url":"https://aac.saavncdn.com/632/2c55…_12.mp4"},
  {"quality":"48kbps", "url":"…_48.mp4"},
  {"quality":"96kbps", "url":"…_96.mp4"},
  {"quality":"160kbps","url":"…_160.mp4"},
  {"quality":"320kbps","url":"…_320.mp4"}
]
```

Requête réelle d'extraction du flux :

```
GET https://aac.saavncdn.com/632/2c55…_320.mp4
Range: bytes=0-1023
→ 206 Partial Content
  content-type:   audio/mp4
  content-length: 1024
  content-range:  bytes 0-1023/11149065
  accept-ranges:  bytes
  etag:           "0x8DA76AD64E9970C"
  server:         Windows-Azure-Blob/1.0 Microsoft-HTTPAPI/2.0
```

**Caractéristiques confirmées**

| Critère | Constat |
|---|---|
| Mécanisme | URL directe retournée en JSON dans `downloadUrl[i].url`, sans en-tête particulier |
| Conteneur/codec | **MP4 / AAC** (`audio/mp4`, extension `.mp4`) — pas du MP3 malgré l'extension |
| MIME | `audio/mp4` |
| Bitrates | 12 / 48 / 96 / 160 / 320 kbps |
| Durée | champ `duration` en secondes (286 s dans le test) |
| Range / reprise | **Supporté** (206 + `accept-ranges: bytes`) → seeking fiable |
| Hébergeur | Azure Blob (`aac.saavncdn.com`), CDN JioSaavn |
| Expiration | **Non observée** : aucune signature ni paramètre de temps dans l'URL ; expiration possible mais non démontrée → à re-considérer si lecture échoue plus tard |
| Compatibilité Windows/Android | MP4/AAC nativement pris en charge par ExoPlayer (Android) et par les lecteurs basés sur Media Foundation/FFmpeg (Windows) — à confirmer par un test de lecture réel en Phase C |
| Pochettes | `c.saavncdn.com`, images JPEG en plusieurs tailles (50/150/500) |

**Non vérifié tant que non exécuté** : décodage réel par le moteur audio retenu, comportement réseau interrompu, expiration d'URL à long terme, comportement du CDN sous charge.

---

## 5. Conditions d'utilisation et droits

### 5.1 Ce que disent les CGU de ListenFree (effective Feb 20, 2025)

- Le service « aggregates music content from various third-party sources and APIs » ; ListenFree **n'héberge pas** le contenu et reconnaît utiliser des **API non officielles**.
- **Usage acceptable — points restrictifs** (interdits) : « Use automated systems (bots, scrapers) to access our Services in a manner that could harm or overload our systems » ; « Reproduce, distribute, or publicly perform copyrighted content without proper authorization from the rights holders ».
- Les utilisateurs sont responsables du respect du droit d'auteur : « Users are responsible for ensuring their use of content complies with applicable copyright laws. »
- Les CGU couvrent « website, applications, and services » mais **ne créent aucun droit explicite pour les clients tiers**, ni pour l'accès programmatique, ni pour le cache, ni pour la redistribution.
- Aucune politique d'API, aucun mécanisme de clé, aucun quota publié.

### 5.2 Ce qui n'est **pas** établi (incertitudes explicites)

| Question | Réponse honnête |
|---|---|
| Client tierce autorisé ? | **Non documenté.** Aucune autorisation écrite, aucune interdiction explicite des applications tierces. |
| Utilisation Windows/Android autorisée ? | **Non documenté.** |
| Lecture des flux dans une interface indépendante ? | **Non documenté.** |
| Conservation locale de favoris/métadonnées ? | **Non documenté**, mais il s'agit de données que l'utilisateur consulte ; faible risque. |
| Cache de pochettes/catalogue ? | **Non documenté.** |
| Téléchargement permanent ? | Les CGU évoquent un offline « where available » côté ListenFree, **sans droit accordé à des tiers** → **considéré comme non autorisé**. |
| Distribution publique / usage commercial ? | **Non documenté** ; ListenFree précise lui-même « No Commercial Exploitation ». |
| Stockage d'une clé API ? | **Sans objet** : aucune clé n'est requise ni délivrée. |
| Contact fournisseur | `support@listenfree.in` (canal DMCA/légal : réponse annoncée sous 24 h) |

### 5.3 Risque droit d'auteur (au-delà des CGU ListenFree)

Le catalogue est du contenu commercial JioSaavn, servi par un proxy non officiel. Les **titulaires de droits**, pas ListenFree, sont les titulaires des morceaux. Aucun élément de l'audit ne démontre une licence permettant la retransmission dans une application tierce. ListenFree lui-même déclare comprendre que « the use of unofficial APIs may violate terms of service of the respective platforms ».

---

## 6. Tests exécutés et résultats exacts

| # | Test | Résultat |
|---|---|---|
| T1 | `GET https://listenfree.in/api/search?q=adele&limit=1` | **200 text/html** (SPA) — endpoint inexistant |
| T2 | `GET https://backend.listenfree.in/api/search` (sans `query`) | **400** `{"success":false,"error":{…ZodError,"path":["query"],"message":"Required"}}` → validation Zod, paramètre `query` |
| T3 | `GET https://backend.listenfree.in/api/search/songs?query=adele&limit=1` | **500** `upstream request failed with status 403` |
| T4 | `GET https://backend.listenfree.in/api/search?query=adele` | **500** idem |
| T5 | `GET https://backend.listenfree.in/api/songs/3IoDK8qI` | **500** idem |
| T6 | `GET https://backend.listenfree.in/api/artists/5Bo0G4o0`, `/api/albums?id=123` | **500** idem |
| T7 | `GET https://backend.listenfree.in/docs` | **200**, page Scalar, spec chargée depuis `/swagger` |
| T8 | `GET https://backend.listenfree.in/swagger` | **200**, OpenAPI 3.1.0 (archivé) |
| T9 | `GET …/api/search/songs?query=adele&limit=1` sur `backend2` et les 2 workers | **200**, mêmes données (Skyfall, `WQhKX4KX`) |
| T10 | `GET /api/songs/WQhKX4KX` sur `backend2` | **200**, métadonnées complètes + `downloadUrl` |
| T11 | `GET /api/songs/WQhKX4KX/suggestions?limit=2` | **200** |
| T12 | `GET /api/artists/610905/songs?page=1` | **200** |
| T13 | `GET /api/artists/610905` | **200** |
| T14 | `GET /api/albums?id=17551313` (backend2 + worker) | **200** |
| T15 | `GET /api/search/artists?query=adele&limit=2` | **200** |
| T16 | `GET /api/songs?ids=WQhKX4KX` | **200** |
| T17 | `GET /api/playlists?id=1` | **200** |
| T18 | Extraction audio `…_320.mp4` avec `Range: bytes=0-1023` | **206**, `audio/mp4`, `accept-ranges: bytes`, total 11 149 065 octets |
| T19 | `GET https://listenfree.in/robots.txt` | **200** |
| T20 | Lecture du bundle JS (1,17 Mo) : endpoints, fallback, CGU | **200** |

Aucune requête agressive n'a été lancée : 1 appel par endpoint, GET uniquement, pas de parcours d'IDs, pas d'essai d'authentification, pas de test de quota.

---

## 7. Risques et limitations

1. **Risque juridique principal** — droits d'auteur : aucune licence démontrée pour retransmettre le catalogue JioSaavn dans une application tierce. ListenFree n'a pas le pouvoir d'autoriser ce que les titulaires de droits n'ont pas autorisé.
2. **Absence d'engagement contractuel** : pas de CGU d'API, pas de quota, pas de SLA, pas de stabilité de schéma. Le schéma peut changer sans préavis.
3. **Base documentée hors service** : l'intégration repose sur `backend2`/workers, non documentés, susceptibles de disparaître (ce sont des workers Cloudflare de développeurs tiers).
4. **Différence de schéma** : le schéma Voxgig (et sa base `listenfree.in/api`) **ne correspond pas à la réalité** ; il ne doit pas servir de contrat de données. Seul le schéma réel observé compte.
5. **Faille de la chaîne** : la stabilité dépend de JioSaavn (amont) et de l'absence de blocage (déjà 403 observé sur une des bases).
6. **CORS absent** (sans objet pour Windows/Android, bloquant pour du web).
7. **Cache/download** : non autorisés explicitement → limités à ce dont la lecture a strictement besoin.

---

## 8. Décision argumentée

### **Intégration PARTIELLE et conditionnelle**

**Ce qui est retenu (techniquement prouvé, juridiquement à faible surcroît de risque)**

- Recherche, métadonnées, pochettes, suggestions, navigation artiste/album : **endpoints réellement testés, sans clé, en lecture seule**.
- Lecture audio en **flux direct** (`downloadUrl`, MP4/AAC, Range supporté) : lecture sans ré-hébergement, sans téléchargement permanent, sans re-transcodage.
- Données locales (favoris, playlists, historique) : **100 % locales**, aucune donnée envoyée à l'extérieur.
- Isolation stricte du fournisseur derrière une interface `domain/` : si ListenFree disparaît ou si l'usage est refusé, seule la couche `data/remote` change.

**Ce qui est écarté**

- Toute écriture distante (playlists/rooms ListenFree) : non documentée, non confirmée.
- Téléchargement permanent hors cache de lecture : non autorisé explicitement.
- Reuse du schéma Voxgig comme contrat : réfuté par l'expérience.
- Clé secrète : aucune n'existe, aucune intégrée.
- Fonctionnalités vidéo : hors périmètre produit (règle AnyMusic §8).

**Ce qui reste suspendu à une décision humaine / fournisseur**

- Une **distribution publique** de l'application (store, site) expose le risque droit d'auteur décrit en §5.3 au-delà du cadre personnel. Une confirmation écrite de ListenFree (`support@listenfree.in`) serait requise avant toute diffusion, faute de quoi la diffusion reste **à la charge de l'utilisateur**.
- En l'absence de réponse, l'intégration reste utilisable pour un usage **personnel/non distribué**, avec attribution de la source et mention des incertitudes dans l'écran Paramètres.

**Conséquence pour la suite** : rien n'interdit de construire les fondations, le design system, la navigation et les modules locaux. L'intégration réseau réelle (Phase C) doit se faire **après** validation de cette décision, en commençant par une preuve de lecture unique (search → métadonnées → lecture) avant toute construction par-dessus.
