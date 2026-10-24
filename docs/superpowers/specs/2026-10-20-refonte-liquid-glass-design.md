# Refonte Liquid Glass, métadonnées, bibliothèque locale et téléchargements

- **Date** : 2026-10-20
- **Branche** : `refonte-liquid-glass` (depuis `phase-d`, HEAD `85cd169`)
- **Statut** : décisions du commanditaire consignées ci-dessous, exécution autonome autorisée jusqu'aux builds.
- **Autorisation de build** : Windows release + APK Android signé avec la clé debug (installable, pas pour distribution) — accord explicite du 2026-10-20.

## 1. Intention

Faire d'AnyMusic une application musicale cohérente et finie :

1. une **identité Liquid Glass** sombre/dorée appliquée à toute l'app (chrome, surfaces, overlays) ;
2. le **logo AnyMusic** partout (icônes d'app, splash, en-têtes, états vides) ;
3. des **métadonnées riches pour chaque morceau** (artistes cliquables, pochette, album, année, durée) ;
4. une **bibliothèque locale réelle** (titres aimés + téléchargés), l'onglet Accueil vide disparaît ;
5. la **feature de téléchargement terminée** : bouton sur chaque morceau, progression, annulation, file playlist/album, téléchargement automatique des favoris, stockage privé à l'app.

### Critères de succès

- L'app démarre sur **Playlists** ; il n'existe plus d'onglet Accueil.
- Chaque morceau affiche sa pochette (repli visuel honnête), ses artistes, son album, son année et sa durée quand la source les fournit.
- Un clic sur un artiste ouvre ses autres morceaux.
- Un morceau peut être téléchargé depuis Recherche, Playlists, Liked Songs, Bibliothèque, Artiste et Lecteur.
- La progression est réelle (octets reçus / total), l'annulation ne laisse aucun fichier partiel, une playlist entière se télécharge en file.
- Un réglage « télécharger automatiquement les favoris » fonctionne, désactivé par défaut.
- Les fichiers restent dans l'espace privé de l'application (aucun MediaStore, aucun dossier public).
- `flutter analyze` → `No issues found!` ; suite de tests verte ; builds Windows release et APK produits et vérifiés.

## 2. Décisions du commanditaire (2026-10-20)

| Sujet | Décision |
| --- | --- |
| Onglet Accueil | Supprimé. |
| Bibliothèque | Devient une vraie vue locale : **titres aimés + téléchargés**. Téléchargements reste la gestion (espace, suppression). |
| Écran de départ | **Playlists** (`/` redirige vers `/playlists`). |
| Profondeur du verre | **Chrome + surfaces** : GlassScaffold/AppBar/TabBar, cartes de section, mini-lecteur, sheets/dialogs/toasts. Les lignes de listes restent opaques et lisibles. |
| Logo | Icône Windows + Android, splash, en-têtes, états vides. |
| Métadonnées | Artistes + pochette + album + année + durée, partout. |
| Tags fichier | **Affichage UI uniquement** ; aucun ré-encodage ni tagging natif. |
| Téléchargements | Bouton par morceau, progression % + annulation, file playlist/album, auto-téléchargement des favoris. |
| Stockage | Les fichiers **restent dans l'app** (espace privé), jamais dans le stockage public. |
| Artistes | Clic sur un artiste → ses autres morceaux. Pas d'écran Album. |
| Livraison | Branche dédiée + Windows release + APK debug-signé. |

## 3. Navigation et routes

Cinq branches `StatefulShellRoute.indexedStack`, dans cet ordre :

| Index | Branche | Route | Rôle |
| --- | --- | --- | --- |
| 0 | Recherche | `/search` | Catalogue distant |
| 1 | Bibliothèque | `/library` | Aimés + téléchargés |
| 2 | Playlists | `/playlists` | Départ, playlists + Liked Songs |
| 3 | Téléchargements | `/downloads` | Gestion, file, espace |
| 4 | Réglages | `/settings` | Sync LAN, téléchargements, à propos |

Routes de haut niveau (hors coquille, avec leur propre GlassScaffold) :

- `/player` — lecteur complet ;
- `/playlist/:id` — détail d'une playlist ;
- `/artist/:id` — fiche artiste et ses morceaux.

`/` redirige vers `/playlists`. Toute route inconnue garde `NotFoundScreen`, dont le retour pointe vers `/playlists`.

**Chrome de branche** : la coquille porte le seul `GlassAppBar` (logo + titre de la branche) et la navigation. Les écrans de branche ne portent ni `Scaffold` ni `AppBar` ; les écrans de haut niveau portent leur propre `GlassScaffold` avec retour.

**Adaptation** :

- largeur < 600 px → `GlassTabBar.bottom` + mini-lecteur au-dessus ;
- largeur ≥ 600 px → rail vertical en verre (5 destinations, cible ≥ 44 px), mini-lecteur en bas de la zone de contenu, pas de barre basse.

## 4. Système Liquid Glass

- Dépendance unique : `liquid_glass_widgets` (API publique seulement).
- `main()` : `await LiquidGlassWidgets.initialize()`, puis `LiquidGlassWidgets.wrap(...)` avec :
  - `adaptiveQuality: true`, `respectSystemAccessibility: true` ;
  - `brightnessResolver: Theme.maybeBrightnessOf` ;
  - `GlassThemeData` sombre/doré (flou 14, épaisseur 28, qualité standard, glow or).
- `MaterialApp.builder` fournit un `Material(type: transparency)` (exigence du package sous MaterialApp).
- **Fond unique** : `AnymusicBackground` — dégradé charbon → noir, deux halos dorés radiaux, filigrane du logo à faible opacité. Aucun flou plein écran.
- `GlassScaffold(background: AnymusicBackground(), ...)` sur la coquille et chaque route de haut niveau.
- Le verre est réservé au chrome et aux surfaces de section. Interdits : verre dans verre (`GlassButton` dans `GlassCard/GlassGroupedSection`), verre pour les lignes de listes, `BackdropFilter` plein écran.
- Les contrôles interactifs dans une carte/section utilisent des widgets non réfractifs (`Text`, `Icon`, `IconButton`, `TextButton`, `InkWell`).
- Overlays :
  - dialogues de confirmation → `GlassDialog` ;
  - saisie de nom et ajout à une playlist → `GlassModalSheet` avec champs/boutons **opaques** (pas de `GlassTextField` dans une surface de verre) ;
  - retours transitoires (téléchargement terminé/annulé) → `GlassToast` ;
  - menus contextuels → `GlassMenu`/`GlassPullDownButton` uniquement hors des listes denses.
- Le mini-lecteur est un `GlassContainer` avec pochette, titre, artistes, progression, lecture/pause ; boutons standards (pas de verre imbriqué).
- Reduced motion : le package le respecte ; nos transitions propres s'annulent sous `MediaQuery.disableAnimationsOf`.
- Le rouge d'erreur reste distinct de l'or ; chaque état porte texte + icône (jamais la couleur seule).

## 5. Métadonnées

### Domaine

`Song` gagne :

- `String? year` — année de sortie ;
- `List<String> artistIds` — identifiants alignés par index sur `artists` (liste vide si la source ne les fournit pas).

Égalité, hash et tests couvrent les deux champs. Aucun import Flutter/HTTP/Drift.

`SongDto` extrait `year` (déjà lu) et `artistIds` depuis `artists.primary[].id`. Les variantes en chaîne (`primaryArtists`, `singers`) donnent une liste vide : un nom sans identifiant n'est pas cliquable, jamais inventé.

`DownloadedTrack` gagne `year` et `artistIds`, persistés dans `downloads.json` et relus avec le même repli que les autres champs.

### Affichage

Composants partagés :

- `SongCover` — `Image.network` redimensionnée (`cacheWidth`), décodage paresseux, `errorBuilder` → pochette de repli (logo/note sur dégradé), `loadingBuilder` discret ; exclue de la sémantique (décorative) ou libellée « Pochette de X » selon le contexte.
- `SongMetadataLine` — « Artistes · Album · Année · Durée », chaque segment omis s'il est inconnu, séparateur `·`, texte secondaire.
- `ArtistLinks` — chaque artiste avec identifiant est une cible `button` de 44 px minimum (« Voir les morceaux de X ») qui pousse `/artist/:id` ; sans identifiant, texte simple. Plusieurs artistes → plusieurs cibles dans un `Wrap`.
- `SongTile` — ligne opaque commune : pochette 56, titre, `ArtistLinks` + album/année/durée, durée, bouton de téléchargement, action secondaire optionnelle. Cible de lecture ≥ 44 px, sémantique « Lire X de Y ». Clés de test existantes préservées autant que possible.

Partout : Recherche, Playlists, détail de playlist, Bibliothèque, Téléchargements, fiche Artiste, Lecteur complet, Mini-lecteur. Les pochettes de playlist utilisent `coverUrl` sinon la pochette du premier morceau ; Liked Songs sans morceau → cœur doré sur dégradé.

## 6. Téléchargements

### Contrat

`DownloadRepository.download` accepte :

- `DownloadCancelToken? cancelToken` (pur Dart) ;
- `void Function(DownloadProgress)? onProgress` (`receivedBytes`, `totalBytes`, `fraction`).

Échec d'annulation : `DownloadFailureReason.cancelled` → code stable `download_cancelled`.

### Implémentation

- Un seul GET streamé ; écriture `.part` ; progression à chaque chunk ; vérification d'annulation entre chunks ; timeout inchangé.
- Annulation ou échec → `.part` supprimé, fichier final et index intacts.
- Publication atomique inchangée (renommage puis index).
- Aucun fichier partiel après annulation.

### Contrôleur

- `SongDownloadStatus` gagne `queued` ; `downloading` porte `progress`, `receivedBytes`, `totalBytes`.
- `cancelDownload(id)` annule le transfert en cours et remet l'état à `idle`.
- `downloadAll(List<Song>)` : file séquentielle, ignore les morceaux déjà téléchargés, publie `done/total`, un seul transfert à la fois. `cancelQueue()` annule le transfert courant et vide la file.
- Une seule opération par identifiant à la fois.
- Mises à jour de progression limitées (au changement de pourcent ou tous les ~256 Ko) pour éviter les rebuilds en rafale.

### UI

- `DownloadButton` : idle → « Télécharger » ; downloading → barre + « 42 % » + annuler (44 px) ; queued → « En attente » ; downloaded → « Téléchargé » + retirer ; failed → message + réessayer.
- File : bouton « Télécharger la playlist » dans le détail d'une playlist (y compris Liked Songs), « Télécharger les morceaux » dans la fiche Artiste, indicateur de file + annulation dans Téléchargements.
- Téléchargements : espace utilisé, liste avec pochette/métadonnées, retrait, échec global.

### Auto-téléchargement des favoris

- Préférence persistée `autoDownloadLikes`, **désactivée par défaut**, exposée dans Réglages → Téléchargements.
- Un écouteur monté à la racine observe Liked Songs ; à la première émission il prend un instantané sans rien télécharger, puis télécharge uniquement les morceaux **ajoutés** ensuite. Désactiver la préférence arrête le comportement, sans supprimer les fichiers existants.
- Aucune dépendance de playlists vers downloads : l'écouteur est le point de couplage.

### Stockage privé

- `productionStorageDirectory()` devient asynchrone et utilise `path_provider` → `getApplicationSupportDirectory()` + sous-dossier `AnyMusic`.
- Android : `/data/user/0/<package>/files/AnyMusic` — invisible du gestionnaire de fichiers et des autres apps, aucune permission de stockage.
- Windows : dossier de support de l'application (`%APPDATA%`), fichiers + `downloads.json` + base SQLite au même endroit.
- Réglages et écran Téléchargements disent explicitement que les fichiers restent privés à l'app.

## 7. Bibliothèque

Nouvelle feature `features/library` :

- `LibraryState` : morceaux aimés, morceaux téléchargés, chargement, échec.
- `LibraryNotifier` **dérive** son état de `playlistsControllerProvider` (playlist Liked Songs) et `downloadsControllerProvider` (disque) — aucun stockage dupliqué.
- `DownloadedTrack` → `Song` pour la lecture (le résolveur local-d'abord retrouve le fichier par id).
- Écran : deux sections « Titres aimés » et « Téléchargés », compteurs réels, `SongTile`, lecture avec file de section, téléchargement/retrait, ajout à une playlist.
- États : chargement, vide (logo + texte), erreur avec nouvelle tentative. Aucun contenu inventé.
- Chargement initial : `downloads.load()` et création de Liked Songs si absente.

## 8. Fiche Artiste

- Route `/artist/:id`, `FutureProvider.family` sur `MusicCatalogRepository.artist(id)` (provider existant du catalogue).
- En-tête : photo (repli logo), nom, biographie si fournie.
- Liste des morceaux avec pochette, métadonnées, lecture (`setQueue`), téléchargement, file « Télécharger les morceaux ».
- Aucun écran Album.

## 9. Logo, icônes, splash

- Asset `assets/images/logo.png` (copie du logo fourni, 1254×1254, coins transparents).
- `AppLogo` : image redimensionnée, `semanticLabel: 'AnyMusic'`, tailles 32/36/64/96 (agrandies le 2026-10-24 avec le nouveau logo), clip arrondi.
- Icônes générées par `tool/generate_app_icons.ps1` (System.Drawing, déterministe) :
  - Android legacy `mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` (48/72/96/144/192) ;
  - icône adaptative Android (`mipmap-anydpi-v26/ic_launcher.xml`, fond `#101114`, foreground 66 %) ;
  - Windows `windows/runner/resources/app_icon.ico` multi-tailles (16→256, PNG encapsulés) ;
  - `android/.../drawable-nodpi/launch_logo.png` (288 px).
- Splash Android : fond `#101114`, logo centré (`drawable/launch_background.xml`, `values-v31` pour Android 12+).
- Splash Windows/in-app : `SplashGate` affiche le logo + « AnyMusic » pendant le premier démarrage (≈ 600 ms, fondu annulé sous reduced motion), puis l'app. Aucun faux chargement : le splash ne ment pas sur un travail inexistant, il couvre l'initialisation réelle (shaders, stockage, base).
- En-têtes : logo + titre de branche dans `GlassAppBar`.
- États vides : logo discret au-dessus du titre via `StateView` (paramètre `artwork` optionnel).

## 10. Accessibilité et performance

- Cibles ≥ 44 px (densité standard sous Windows), rôles et libellés explicites, pas de couleur seule.
- `Semantics` sur pochette (décorative ou nommée), liens artistes, boutons de téléchargement, progression (`value` annoncée).
- Ordre de lecture naturel ; pas de piège de focus.
- Contraste : or #D9B36C et texte #F4F5F7 sur fonds composites ; erreurs rouges #FF5252.
- `Image.network` : `cacheWidth` adapté à la taille affichée ; pas d'image plein écran décodée pour une vignette.
- `const` et `select` Riverpod sur les états par morceau ; pas de rebuild global à chaque chunk.
- Listes en `ListView.builder`/slivers ; pas de verre par ligne.
- Vérification 360 / 800 / 1440 px, reduced motion, texte long sans ellipsis sur les libellés de navigation.

## 11. Tests

- Tous les tests existants restent verts après mise à jour légitime (Home supprimé, Scaffold → GlassScaffold, navigation 5 branches, routeur).
- Nouveaux tests :
  - mapping `year`/`artistIds` (DTO, mapper, Song) ;
  - `DownloadedTrack` étendu + index JSON ;
  - progression et annulation du dépôt (MockClient streamé) sans fichier partiel ;
  - contrôleur : progression, annulation, file, auto-téléchargement (écouteur) ;
  - `LibraryNotifier` dérivé (aimés + téléchargés) ;
  - fiche Artiste (chargement, erreur, morceaux, navigation) ;
  - `ArtistLinks` (cibles 44 px, sémantique, navigation) ;
  - `SongCover` repli sans réseau ;
  - routeur : départ `/playlists`, `/` redirigé, 5 branches, 404 → playlists, routes `/artist/:id` et `/playlist/:id` ;
  - splash/logo asset présent ;
  - responsive 360/800/1440 avec rail vs tab bar, sans débordement.
- Harnais de test : `LiquidGlassWidgets.wrap` avec qualité `minimal` pour éviter les shaders en test ; aucune requête réseau réelle.
- Tests vivants : inchangés, gate `LIVE_TESTS`.

## 12. Hors périmètre

- Écrans Album, recherche par album, radio/recommandations.
- Écriture de tags dans les fichiers.
- Téléchargement vers le stockage public / MediaStore.
- Signature release Android avec un keystore de production.
- Refonte de la synchronisation LAN (elle continue de fonctionner ; seules les métadonnées ajoutées sont locales).
- Localisation multi-langue.

## 13. Risques et parades

| Risque | Parade |
| --- | --- |
| Les shaders du package ne rendent pas dans les tests widget | Harnais en `GlassQuality.minimal` ; test de fumée dédié ; repli documenté. |
| Coût GPU du verre sur les listes | Verre réservé au chrome ; lignes opaques ; `adaptiveQuality` ; mesure en profil. |
| API du package différente de la doc du skill | Vérifier les signatures dans la source du package avant usage ; compiler tôt (tâche 1). |
| `path_provider` indisponible en test | `main()` seul l'appelle ; les tests injectent un dossier temporaire. |
| Android 12+ ignore `windowBackground` | Ajouter `values-v31/styles.xml` avec `windowSplashScreen*`. |
| Churn de tests | Tâche de balayage dédiée + exécution complète avant build. |
| Gros logo dans l'APK | Un seul asset (1,7 Mo) ; icônes générées séparément. |
