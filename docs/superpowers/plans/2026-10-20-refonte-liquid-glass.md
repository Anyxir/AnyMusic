# Plan d'implémentation — refonte Liquid Glass

> **Spec de référence** : `docs/superpowers/specs/2026-10-20-refonte-liquid-glass-design.md`
> **Branche** : `refonte-liquid-glass`
> **Exécution** : subagent-driven, une tâche à la fois, revue après chaque tâche, builds à la fin.

## Contraintes globales (toutes les tâches)

- **TDD** : tout comportement nouveau ou modifié a un test qui échoue d'abord (ou une preuve équivalente documentée), puis passe.
- **Domaine pur** : `lib/domain/` n'importe jamais `flutter`, `http`, Drift, `media_kit`.
- **Analyse** : `dart format lib test` puis `flutter analyze` doit afficher `No issues found!` avant chaque commit.
- **Tests** : `flutter test` complet vert avant chaque commit (sauf test vivant sans `LIVE_TESTS`, qui doit être *skipped*).
- **Git** : staging fichier par fichier, jamais `git add -A`. Un commit par tâche, message en français, préfixe conventionnel.
- **Secrets / builds** : aucun livrable distribué, aucun keystore ; les builds de fin sont autorisés (Windows release + APK debug-signé).
- **UI** : français, Fredoka (remplace Quicksand, vague 2026-10-24), jetons `AnymusicTokens`, aucune valeur de style en dur hors `lib/core/theme/`.
- **Liquid Glass** : API publique de `liquid_glass_widgets` uniquement ; vérifier les signatures dans la source du package (`%LOCALAPPDATA%\Pub\Cache\hosted\pub.dev\liquid_glass_widgets-*`) avant usage.
- **Architecture** : features descendantes, un Notifier par feature, `Result`/`Failure` aux frontières, pas d'exception au-delà d'une frontière.

---

## Tâche 1 — Fondations Liquid Glass, dépendances et harnais de test

**But** : installer le package, l'initialiser, fournir le thème de verre, le fond, et prouver qu'il rend en test widget.

**Fichiers**
- Modifier : `pubspec.yaml`, `pubspec.lock`, `test/player/just_audio_gating_test.dart`, `lib/main.dart`, `test/helpers/app.dart`.
- Créer : `lib/core/theme/glass_theme.dart`, `lib/shared/widgets/anymusic_background.dart`, `test/core/theme/glass_theme_test.dart`.

**Étapes**
1. `flutter pub add liquid_glass_widgets:^1.14.0 path_provider:^2.1.5` ; vérifier la résolution.
2. Lire la source du package : signatures exactes de `LiquidGlassWidgets.initialize/wrap`, `GlassThemeData`, `GlassScaffold`, `GlassAppBar`, `GlassTabBar`, `GlassCard`, `GlassContainer`, `GlassDialog`, `GlassModalSheet`, `GlassToast`, `GlassQuality`. Consigner les écarts avec le skill dans un commentaire de `glass_theme.dart` si nécessaire.
3. Ajouter les deux dépendances à l'allowlist runtime de `test/player/just_audio_gating_test.dart` (aucune autre).
4. `glass_theme.dart` : builder `buildAnymusicGlassTheme()` à partir des primitives de `AppColors` (or, charbon), flou/épaisseur/qualité standard, glow doré. Aucun `Color(0x…)` hors `lib/core/theme/`.
5. `AnymusicBackground` : dégradé charbon → noir, deux halos dorés radiaux, filigrane logo très discret (asset ajouté en tâche 2 ; prévoir un repli sans image tant que l'asset n'existe pas).
6. `main.dart` : `WidgetsFlutterBinding.ensureInitialized()`, `await LiquidGlassWidgets.initialize()`, `LiquidGlassWidgets.wrap(...)` autour de `ProviderScope`, `MaterialApp.builder` → `Material(type: MaterialType.transparency, child: child!)`.
7. Harnais : `test/helpers/app.dart` enveloppe l'app dans `LiquidGlassWidgets.wrap` avec `GlassQuality.minimal` et le vrai thème ; ajouter `pumpGlass(tester, widget)` pour les tests de composants.
8. Test de fumée : `GlassScaffold` + `GlassCard` + `AnymusicBackground` se montent sans exception ; le thème expose l'or attendu ; le test de garde des dépendances passe.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test test/core/theme test/app test/player/just_audio_gating_test.dart`.

**Acceptance**
- Package initialisé avant `runApp`.
- Aucun shader requis en test (`minimal`).
- `flutter analyze` propre, sous-suite verte.
- L'app existante se monte toujours (shell inchangé).

**Commit** : `feat(ui): fondations liquid glass, theme de verre et fond d'ecran`

---

## Tâche 2 — Logo, icônes Windows/Android et splash

**But** : identité visuelle complète, sans dépendance d'icônes.

**Fichiers**
- Créer : `assets/images/logo.png` (copie du logo racine), `tool/generate_app_icons.ps1`, `lib/shared/widgets/app_logo.dart`, `lib/app/splash_gate.dart`, `android/app/src/main/res/drawable-nodpi/launch_logo.png`, `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml`, `android/app/src/main/res/values/colors.xml`, `android/app/src/main/res/values-v31/styles.xml`.
- Modifier : `pubspec.yaml` (asset), `lib/main.dart` (SplashGate), `android/app/src/main/res/drawable/launch_background.xml`, `windows/runner/resources/app_icon.ico` (binaire généré), icônes `mipmap-*`, `test/widget_test.dart`/nouveau test logo.

**Étapes**
1. Copier `logo.png` → `assets/images/logo.png` ; vérifier coins transparents.
2. Écrire `tool/generate_app_icons.ps1` (System.Drawing) : recadrage carré, fond `#101114` si nécessaire, redimensionnements Android 48/72/96/144/192, foreground adaptatif 432 (logo à 66 %), `launch_logo.png` 288, ICO Windows multi-tailles 16/24/32/48/64/128/256 encapsulant des PNG. Le script doit être idempotent et échouer clairement si le logo manque.
3. Exécuter le script ; vérifier les dimensions des PNG et le répertoire de l'ICO (signature `00 00 01 00`, nombre d'entrées).
4. `AppLogo` : `Image.asset`, `cacheWidth` selon la taille, `semanticLabel: 'AnyMusic'`, clip arrondi, repli si l'asset est absent.
5. `SplashGate` : logo + « AnyMusic », durée ≈ 600 ms, fondu annulé sous `MediaQuery.disableAnimationsOf` ; monté uniquement en production (`main.dart`), pas dans le harnais de test.
6. Android : `launch_background.xml` fond `#101114` + bitmap centré ; `values-v31/styles.xml` (`windowSplashScreenBackground`, `windowSplashScreenAnimatedIcon`) ; `colors.xml`.
7. Tests : asset présent, `AppLogo` porte la sémantique, `SplashGate` disparaît après le délai (horloge factice) et respecte reduced motion.

**Commandes**
Exécuter le script, `dart format`, `flutter analyze`, `flutter test test/shared test/app`.

**Acceptance**
- Icône Windows visible dans l'explorateur (ICO valide), icônes Android aux 5 densités + adaptative.
- Splash Android configuré (y compris API 31+).
- Aucun asset manquant dans `pubspec.yaml`.
- Tests verts.

**Commit** : `feat(brand): logo, icones windows/android et splash`

---

## Tâche 3 — Métadonnées de domaine : année et identifiants d'artistes

**But** : porter `year` et `artistIds` de la source jusqu'au disque, sans casser les 388 tests.

**Fichiers**
- Modifier : `lib/domain/models/song.dart`, `lib/data/remote/dto/song_dtos.dart`, `lib/data/remote/mappers.dart`, `lib/domain/repositories/download_repository.dart` (`DownloadedTrack`), `lib/data/downloads/local_download_repository.dart` (index), `test/domain/models/song_test.dart`, `test/data/remote/mappers_test.dart`, `test/data/downloads/local_download_repository_test.dart`, `test/features/downloads/downloads_controller_test.dart` si constructeurs.
- Créer : tests DTO dédiés si absents.

**Étapes**
1. Tests rouges : `Song(year: '2024', artistIds: ['a1'])` → égalité/hash ; mapper depuis `artists.primary[].id` et `year` ; variante chaîne → `artistIds` vide.
2. `Song` : `String? year`, `List<String> artistIds = const []` (aligné par index sur `artists`), égalité/hash, helper `artistIdAt(int)`.
3. `SongDto` : extraire `artistIds` de `artists.primary[].id` (tolérant, jamais inventé) ; conserver `year`.
4. Mapper : transmettre les deux champs.
5. `DownloadedTrack` : `year`, `artistIds`, `copyWith`, égalité/hash ; `toJson`/`fromJson` avec repli sûr.
6. Index `downloads.json` : écrire/lire les nouveaux champs ; les anciens index restent lisibles (champs absents → `null`/`[]`).
7. Vérifier qu'aucun fichier de `lib/domain/` n'importe Flutter/HTTP/Drift.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test test/domain test/data/remote test/data/downloads test/architecture`.

**Acceptance**
- Les nouveaux champs traversent DTO → Song → DownloadedTrack → JSON → relecture.
- Un index ancien reste lisible.
- Garde domaine verte.

**Commit** : `feat(metadata): annee et identifiants artistes du dto au stockage local`

---

## Tâche 4 — Téléchargements : progression, annulation, file, préférence et stockage privé

**But** : terminer le moteur et le contrôleur, avant l'UI.

**Fichiers**
- Modifier : `lib/core/errors/failures.dart`, `lib/domain/repositories/download_repository.dart`, `lib/data/downloads/local_download_repository.dart`, `lib/features/downloads/downloads_controller.dart`, `lib/app/composition.dart`, `lib/main.dart`, `test/data/downloads/local_download_repository_test.dart`, `test/features/downloads/downloads_controller_test.dart`, fakes de test concernés.
- Créer : `lib/features/downloads/download_preferences.dart`, `lib/features/downloads/lifecycle/auto_download_listener.dart`, `test/features/downloads/download_preferences_test.dart`, `test/features/downloads/auto_download_listener_test.dart`.

**Étapes**
1. Tests rouges : progression croissante, annulation en cours de flux → `DownloadFailureReason.cancelled`, `.part` supprimé, fichier final absent ; file séquentielle ; préférence par défaut `false` ; écouteur qui ignore l'instantané initial.
2. Domaine : `DownloadProgress`, `DownloadCancelToken`, `DownloadFailureReason.cancelled`, signature `download(..., cancelToken, onProgress)`.
3. Implémentation : GET streamé, écriture par chunks, callback de progression, vérification d'annulation entre chunks, nettoyage `.part`, timeout existant conservé.
4. Contrôleur : `queued`, progression par morceau (throttle ~1 % ou 256 Ko), `cancelDownload`, `downloadAll`, `cancelQueue`, un seul transfert à la fois, échecs typés.
5. `DownloadPreferences` : `SharedPreferences`, clé stable, Notifier, défaut `false`.
6. `AutoDownloadListener` : observe Liked Songs, premier état = baseline, ensuite télécharge les ajouts si la préférence est active ; monté dans `main.dart` sous `ProviderScope`.
7. `productionStorageDirectory()` asynchrone via `getApplicationSupportDirectory()` + `AnyMusic` ; `main()` await ; tests de composition continuent d'injecter un dossier temporaire.
8. Mettre à jour tous les fakes `implements DownloadRepository`.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test test/data/downloads test/features/downloads test/app/composition_test.dart`.

**Acceptance**
- Progression réelle et annulation propre prouvées par test.
- Aucune écriture publique/MediaStore ; chemin Android app-privé.
- File et auto-téléchargement testés.
- Suite complète verte (les tests UI existants ne dépendent pas encore du nouveau bouton).

**Commit** : `feat(downloads): progression, annulation, file et stockage prive`

---

## Tâche 5 — Kit UI morceau : pochette, métadonnées, artistes, tuile, bouton

**But** : un seul jeu de composants pour toutes les listes.

**Fichiers**
- Créer : `lib/shared/widgets/song_cover.dart`, `lib/shared/widgets/song_metadata_line.dart`, `lib/shared/widgets/artist_links.dart`, `lib/shared/widgets/song_tile.dart`.
- Modifier : `lib/features/downloads/presentation/download_button.dart`, `lib/shared/widgets/state_view.dart` (paramètre `artwork`), `lib/core/theme/app_tokens.dart` (tailles pochette), tests `test/shared/**`.

**Étapes**
1. Tests rouges : `SongCover` sans réseau → repli ; `ArtistLinks` cible ≥ 44 px, sémantique « Voir les morceaux de X », navigation ; `SongMetadataLine` omet les segments inconnus et formate la durée ; `SongTile` clés/sémantique ; `DownloadButton` quatre/cinq états dont progression et annulation.
2. `SongCover` : `Image.network` avec `cacheWidth`, `errorBuilder`, `loadingBuilder`, `ExcludeSemantics` ou label selon `semanticLabel`.
3. `SongMetadataLine` : artistes (via `ArtistLinks`), album, année, durée ; `Wrap` sans débordement à 360 px.
4. `ArtistLinks` : `Wrap` de cibles 44 px, `context.pushNamed('artist', pathParameters: {'id': id})` si id connu, texte simple sinon.
5. `SongTile` : ligne opaque, pochette 56, titre, métadonnées, durée, trailing, `onTap` lecture, cible ≥ 44 px, pas de verre.
6. `DownloadButton` : états idle/downloading(+%)/queued/downloaded/failed, bouton annuler 44 px, messages texte + icône, pas de couleur seule.
7. `StateView` : `artwork` optionnel au-dessus du titre ; aucun changement de comportement par défaut.
8. Matrice 360/800/1440, reduced motion.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test test/shared test/features/downloads`.

**Acceptance**
- Composants réutilisables, sans dépendance aux écrans.
- Aucun débordement aux trois largeurs.
- Sémantique et cibles vérifiées.

**Commit** : `feat(ui): composants morceau, pochette, liens artistes et telechargement`

---

## Tâche 6 — Coquille, navigation et mini-lecteur

**But** : supprimer Accueil, passer à 5 branches, démarrer sur Playlists, appliquer le chrome en verre.

**Fichiers**
- Modifier : `lib/app/router.dart`, `lib/app/shell/app_shell.dart`, `lib/app/not_found_screen.dart`, `lib/features/player/presentation/mini_player.dart`, `test/app/router_test.dart`, `test/app/responsive_test.dart`, `test/widget_test.dart`, `test/features/player/mini_player_test.dart`, `test/helpers/app.dart`.
- Supprimer : `lib/features/home/` (après retrait des imports/tests).
- Créer : `lib/app/shell/app_navigation.dart` (destinations + rail large) si utile.

**Étapes**
1. Tests rouges : départ `/playlists`, `/` redirige, 5 destinations, plus de `HomeScreen`, 404 → `/playlists`, branche conservée.
2. Routeur : 5 branches (search, library, playlists, downloads, settings), `initialLocation: '/playlists'`, redirect `/`, `NotFoundScreen` mis à jour. Routes de haut niveau existantes conservées (`/player`, `/playlist/:id`) ; `/artist/:id` ajouté en tâche 9.
3. `AppShell` : `GlassScaffold` avec `AnymusicBackground`, `GlassAppBar` (logo + titre de branche), `body = shell` ; largeur < 600 → `GlassTabBar.bottom` + mini-lecteur au-dessus ; ≥ 600 → rail en verre (`GlassContainer` + `GlassListTile`, pas de verre imbriqué) + mini-lecteur en bas de contenu.
4. Les écrans de branche perdent `Scaffold`/`AppBar` (search/playlists/downloads/settings/library) ; ils rendent leur contenu. Les écrans de haut niveau gardent leur propre `GlassScaffold`.
5. Détail de playlist : navigation `pushNamed('/playlist/:id')` (route de haut niveau) au lieu de `Navigator.push` local ; retour vers playlists.
6. Mini-lecteur : `GlassContainer`, pochette `SongCover`, titre, artistes, progression, lecture/pause ; ouverture `/player`.
7. Conserver les clés `nav-*`, `shell-content`, `mini-player-*` ; tests responsive mis à jour (rail ≥ 600, tab bar < 600).
8. Reduced motion respecté ; aucune animation ajoutée au-delà des transitions du package.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test test/app test/widget_test.dart test/features/player/mini_player_test.dart`.

**Acceptance**
- 5 branches, départ Playlists, aucun Accueil.
- Rail vs tab bar selon la largeur, cibles ≥ 44 px.
- Mini-lecteur persistant, navigation détail playlist fonctionnelle.

**Commit** : `feat(nav): coquille liquid glass, cinq branches et demarrage sur playlists`

---

## Tâche 7 — Recherche, Playlists et détail de playlist

**But** : métadonnées, pochettes, artistes cliquables et téléchargement dans les écrans de catalogue.

**Fichiers**
- Modifier : `lib/features/search/search_view.dart`, `lib/features/playlists/presentation/playlists_screen.dart`, `lib/features/playlists/presentation/playlist_detail_screen.dart`, `lib/features/playlists/presentation/playlist_name_dialog.dart`, `lib/features/playlists/presentation/add_to_playlist_sheet.dart`, `lib/features/player/presentation/add_from_player_sheet.dart` si présent, `test/features/search/**`, `test/features/playlists/**`.

**Étapes**
1. Tests rouges : résultat de recherche avec pochette/artistes/album/année/durée ; clic artiste → `/artist/:id` (route peut être un stub de test) ; bouton télécharger présent ; détail playlist avec métadonnées + téléchargement + file.
2. Recherche : `SongTile`, champ de recherche en surface glass (pas de verre imbriqué avec les résultats), états `StateView` avec logo, ajout à une playlist conservé, bouton téléchargement.
3. Playlists : cartes avec pochette (premier morceau / `coverUrl`), compteurs réels, création/renommage en `GlassModalSheet` avec champ opaque, suppression en `GlassDialog`, états vides avec logo.
4. Détail : `GlassScaffold` de haut niveau, en-tête pochette + nom + compteur + « Télécharger la playlist » (file), lecture, `SongTile`, actions monter/descendre/retirer (44 px), ajout depuis le lecteur.
5. Liked Songs : couverture cœur si vide, nom affiché, téléchargement en file.
6. Aucun contenu inventé ; erreurs typées en bandeau.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test test/features/search test/features/playlists`.

**Acceptance**
- Chaque morceau affiche ses métadonnées et sa pochette.
- Les artistes mènent à leur fiche (route câblée en tâche 9).
- Téléchargement individuel et file playlist disponibles.
- Overlays en verre, sans verre imbriqué.

**Commit** : `feat(ui): recherche et playlists en liquid glass avec metadonnees et telechargement`

---

## Tâche 8 — Bibliothèque, Téléchargements et Réglages

**But** : bibliothèque locale réelle, gestion des téléchargements, réglage d'auto-téléchargement.

**Fichiers**
- Créer : `lib/features/library/library_controller.dart`, `lib/features/library/presentation/library_screen.dart` (remplace le squelette), `test/features/library/**`.
- Modifier : `lib/features/downloads/presentation/downloads_screen.dart`, `lib/features/settings/presentation/settings_screen.dart`, `lib/app/composition.dart` si nouveau provider, tests correspondants.

**Étapes**
1. Tests rouges : `LibraryNotifier` dérive aimés + téléchargés ; conversion `DownloadedTrack` → `Song` ; écran à deux sections, états vide/erreur ; téléchargements avec progression/file/annulation ; réglage auto-download persisté.
2. `LibraryNotifier` : `ref.watch` sur Liked Songs + downloads, état immuable, `load()` initial (downloads + création Liked Songs).
3. `LibraryScreen` : deux sections, `SongTile`, lecture avec file de section, téléchargement/retrait, ajout à une playlist, logo dans l'état vide, bandeau d'échec.
4. `DownloadsScreen` : `GlassScaffold`, espace utilisé, file (done/total + annuler), lignes avec pochette/métadonnées, retrait, mention « fichiers privés à l'application ».
5. `SettingsScreen` : panneaux en verre, panneau « Téléchargements » avec switch auto-download et note de stockage privé ; sync LAN conservée.
6. Toasts de fin/annulation via `GlassToast`.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test test/features/library test/features/downloads test/features/settings`.

**Acceptance**
- Bibliothèque = aimés + téléchargés, données réelles.
- File et annulation visibles et fonctionnelles.
- Auto-download activable/désactivable, désactivé par défaut.
- Sync LAN non régressée.

**Commit** : `feat(library): bibliotheque locale, gestion des telechargements et reglages`

---

## Tâche 9 — Lecteur complet et fiche Artiste

**But** : pochette, métadonnées, artistes cliquables, téléchargement ; route artiste et ses morceaux.

**Fichiers**
- Créer : `lib/features/artist/artist_controller.dart`, `lib/features/artist/presentation/artist_screen.dart`, tests `test/features/artist/**`.
- Modifier : `lib/features/player/presentation/player_screen.dart`, `lib/app/router.dart` (route `/artist/:id`), `test/features/player/**`.

**Étapes**
1. Tests rouges : lecteur affiche pochette, album, année, durée, artistes cliquables, bouton téléchargement ; fiche artiste (chargement/erreur/succès, morceaux, lecture, file de téléchargement) ; navigation depuis le lecteur et une tuile.
2. `ArtistController` : `FutureProvider.family<ArtistDetail, String>` sur `MusicCatalogRepository.artist(id)` ; provider du catalogue réutilisé.
3. `ArtistScreen` : `GlassScaffold`, retour, image (repli logo), nom, bio, liste `SongTile`, lecture `setQueue`, « Télécharger les morceaux ».
4. Lecteur : `SongCover` grand format, `ArtistLinks`, album/année/durée, bouton téléchargement, commandes existantes intactes, reduced motion.
5. Route `/artist/:id` de haut niveau ; retour contextuel.
6. Vérifier les cibles 44 px et la sémantique.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test test/features/player test/features/artist test/app`.

**Acceptance**
- Lecteur enrichi sans régression (seek, repeat, shuffle, like).
- Fiche artiste réelle avec lecture et téléchargement.
- Navigation artiste depuis toutes les tuiles.

**Commit** : `feat(artist): fiche artiste, lecture et lecteur enrichi`

---

## Tâche 10 — Balayage des tests, accessibilité et responsive

**But** : remettre toute la suite au vert, couvrir les coutures, verrouiller l'accessibilité.

**Fichiers**
- Modifier : tout test cassé par les tâches 1–9 (`test/app/**`, `test/widget_test.dart`, `test/features/**`, `test/shared/**`).
- Créer : `test/app/accessibility_matrix_test.dart` ou équivalent, `test/app/navigation_five_branches_test.dart` si utile.

**Étapes**
1. `flutter test` complet ; corriger chaque échec légitime (pas de skip ajouté).
2. Matrice 360/800/1440 : aucune overflow, rail vs tab bar, mini-lecteur, lecteur, fiche artiste, bibliothèque, téléchargements.
3. Reduced motion : splash/transitions ; pas d'animation résiduelle.
4. Sémantique : recherche des libellés artistes/téléchargement/progression ; cibles ≥ 44 px (mesure par `tester.getSize`).
5. Vérifier que les tests vivants restent `skipped` sans `LIVE_TESTS`.
6. Nettoyer les imports morts, les clés obsolètes, les commentaires qui mentent.

**Commandes**
`dart format lib test` → `flutter analyze` → `flutter test`.

**Acceptance**
- `flutter analyze` → `No issues found!`.
- `flutter test` → tous verts, seuls les tests LIVE skippés.
- Aucune régression de sémantique/cible.

**Commit** : `test(ui): matrice responsive, accessibilite et suite complete verte`

---

## Tâche 11 — Revue finale, documentation et builds

**But** : revue transverse, docs, builds vérifiés.

**Fichiers**
- Créer : `docs/refonte-liquid-glass/README.md` (ou `docs/phase-g/`), notes de conception/limites.
- Modifier : `README.md` si présent, `docs/phase-f/SYNC_LAN.md` seulement si le stockage change une limite.

**Étapes**
1. Revue transverse : dépendances, architecture, absence de verre imbriqué, chemins privés, erreurs typées, tests.
2. Documentation : navigation, métadonnées, téléchargements (stockage privé, annulation, file, auto-favoris), icônes/splash, limites (pas de tags, pas d'écran album).
3. `dart format --set-exit-if-changed lib test` ; `flutter analyze` ; `flutter test`.
4. `flutter build windows --release` ; vérifier `build\windows\x64\runner\Release\anymusic.exe` et lancement 8 s sans crash.
5. `flutter build apk --release` (clé debug) ; vérifier `build\app\outputs\flutter-apk\app-release.apk`, manifeste (`INTERNET`, cleartext, label), taille.
6. Ne rien pousser ; ne pas distribuer.

**Acceptance**
- Revue sans bloquant.
- Docs à jour.
- Les deux builds existent et sont vérifiés.
- Arbre propre après commits.

**Commit** : `docs: refonte liquid glass, metadonnees et telechargements`

---

## Ordre et dépendances

```
T1 → T2 → T3 → T4 → T5 → T6 → T7 → T8 → T9 → T10 → T11
```

T3 et T4 peuvent être menées dans cet ordre strict (T4 consomme les types de T3). T7/T8/T9 partagent le kit de T5 mais touchent des fichiers disjoints ; elles restent séquentielles pour que chaque revue soit stable.
