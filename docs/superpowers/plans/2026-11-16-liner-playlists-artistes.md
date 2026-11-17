# Refonte UI/UX Liner desktop (grille playlists, artistes, fond anime) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Grille de cartes playlists sur le desktop (Titres aimés + playlists + section Artistes aimés), fiche artiste refaite avec cœur « artiste aimé », arrière-plan teinté par la couleur dominante de la pochette de la page, animations réelles (survol, stagger, transitions axis-X + Hero) — jusqu'au build Windows release.

**Architecture:** `LinerPageBackground` (widget décoratif sans couleur littérale) est monté à la racine du `builder` de `MaterialApp.router` et repris en `background:` des `GlassScaffold` opaques ; sa source suit la route courante via `linerRouteCoverUrlProvider`. La couleur dominante sort de `cover_palette.dart` (extraction maison, aucun nouveau package), cache en mémoire par URL. Les artistes aimés vivent dans un contrat domaine `LikedArtistsRepository` persisté en `SharedPreferences` JSON. Les transitions axis-X + Hero sont gatées par `linerDesktopModeProvider` dans le routeur partagé.

**Tech Stack:** Flutter/Dart, Riverpod 3 (Notifier/Provider), GoRouter 18.1, liquid_glass_widgets 1.14, shared_preferences, http.

**Spec:** `docs/superpowers/specs/2026-11-16-liner-playlists-artistes-design.md`

## Global Constraints

- TDD strict : test d'abord, rouge avant vert ; `flutter analyze` sans issue et `flutter test` vert AVANT chaque commit.
- Commits en français sans accent ; `git add <fichier>` puis `git commit -m "..."` en commandes séparées, fichier par fichier ; aucun commit cassé.
- PowerShell 5.1 : pas de `&&` ; `Select-Object -Last/-First` pour tronquer ; une seule commande `flutter` à la fois.
- Tokens : `context.linerTokens` seule source de couleur/typo/espacement ; aucun littéral couleur dans `lib/` hors `liner_tokens.dart` (et `app_colors.dart` déjà existant). Les durées/curves épinglées par la spec (400 ms, 40 ms, 12 px, `Curves.easeOutCubic`) sont des littéraux autorisés.
- Cibles ≥ 44 px (`minimumSize: Size(44, 44)` + `VisualDensity.standard`) ; `Semantics(button)` ou widget sémantique natif sur chaque action.
- Jamais de contenu inventé : pas d'auditeurs mensuels, pas de badge ✓, pas d'indicateur « E », pas de bouton partage ; compteurs et noms viennent uniquement du dépôt.
- Animations : `MediaQuery.disableAnimationsOf(context)` → durée `Duration.zero` et aucune translation ; sinon jetons (`durationDefault` 150 ms, `durationSlow` 300 ms) ou durées épinglées par la spec.
- Aucun nouveau package : extraction de couleur maison ; `palette_generator` écarté (absent du `pubspec.lock`).
- Une seule commande flutter à la fois (sinon ~22 tests deviennent flaky).
- Requête utilisateur : travailler jusqu'au build, sans question intermédiaire. Méthode d'exécution choisie : **Native** (session courante).
- Avant toute tâche d'UI (Tasks 5, 6, 7) : charger les skills `liquid-glass-widgets` et `flutter-performance` via l'outil `skill`.

## File Structure

- `lib/core/backdrop/cover_palette.dart` (créé) — extraction : `dominantColorFromRgba`, `paletteFromImageBytes`, `CoverPaletteExtractor` + `HttpCoverPaletteExtractor`, `CoverPaletteCache`, providers `coverPaletteExtractorProvider` / `coverPaletteCacheProvider` / `coverColorProvider`.
- `lib/shared/widgets/liner_page_background.dart` (créé) — `LinerPageBackground({coverUrl})` : neutre (`AnymusicBackground`) ou dégradé teinté animé.
- `lib/app/liner_background_source.dart` (créé) — `linerRouteCoverUrlProvider` (localisation → URL de pochette).
- `lib/domain/repositories/liked_artists_repository.dart` (créé) — `LikedArtist`, contrat `LikedArtistsRepository`.
- `lib/data/persistence/liked_artists_repository.dart` (créé) — `SharedPreferencesLikedArtistsRepository` (clé `artists.liked`, JSON).
- `lib/features/artist/liked_artists_controller.dart` (créé) — `likedArtistsRepositoryProvider`, `LikedArtistsNotifier`, `likedArtistsControllerProvider`.
- `lib/features/playlists/presentation/playlists_grid.dart` (créé) — `PlaylistsGrid`, cartes, section Artistes, hover, stagger.
- `lib/features/playlists/presentation/playlists_screen.dart` (modifié) — `_body` bascule liste/grille sur `linerDesktopModeProvider`.
- `lib/features/playlists/presentation/add_to_playlist_sheet.dart` (modifié) — `showAddSongsToPlaylistSheet(context, songs:)`.
- `lib/features/playlists/presentation/playlist_detail_screen.dart` (modifié) — `background:`, Hero en-tête, `_EditablePlaylistName` (double-clic).
- `lib/features/artist/presentation/artist_screen.dart` (modifié) — `background:`, en-tête 120 px + Hero, actions (Lecture/aléatoire/ajouter/cœur), « Titres populaires » 5 + « Tout afficher ».
- `lib/app/router.dart` (modifié) — helper `linerTopLevelPage`, `_DesktopLanding` supprimé (tâche 9).
- `lib/main.dart` (modifié) — `_RootLinerBackground` dans le `builder`.
- `lib/app/shell/liner/liner_desktop_shell.dart` (modifié) — `LinerBackdrop` retiré, carte translucide.
- `lib/app/shell/app_shell.dart`, `lib/features/player/presentation/player_screen.dart` (modifiés) — `background:` passe à `LinerPageBackground`.
- Supprimés : `lib/core/backdrop/liner_backdrop.dart`, `lib/features/home/presentation/liner_home_screen.dart`, `test/features/home/liner_home_screen_test.dart`.

## Review Focus

1. **Extraction qui échoue** (URL morte, hors-ligne, décodage raté) → le fond reste un dégradé lisible, jamais d'exception ni de page cassée. Test : Task 2, « échec d extraction → teinte de repli ».
2. **Préférences artistes corrompues** (JSON invalide dans SharedPreferences) → liste vide, aucun crash, réécriture propre au prochain ajout. Test : Task 4, « JSON corrompu ».
3. **Reduced motion partout** (survol, stagger, fond, transition) → durées à zéro, aucune translation, contenu visible d'emblée. Tests : Task 2 (fond), Task 5 (hover + stagger), Task 8 (transition).
4. **Largeurs extrêmes** (360 / 800 / 1440 px) → grille sans débordement, liste mobile intacte, fiche artiste sans débordement avec les nouveaux boutons. Tests : Task 5 (grille 800/1440 + liste 360), Task 6 (fiche 360/1440).
5. **Tags Hero en double ou vol inter-route** → un seul `Hero` par tag par route, aucune exception `Hero` après navigation ; hors bureau, aucune transition nouvelle. Tests : Task 8 (tags uniques + `takeException` nul + mode bureau éteint = `MaterialPage`).

---

### Task 1: Extraction de la couleur dominante d'une pochette

**Files:**
- Create: `lib/core/backdrop/cover_palette.dart`
- Test: `test/core/backdrop/cover_palette_test.dart`

**Interfaces:**
- Produit (consommé par Task 2) :
  - `Color? dominantColorFromRgba(Uint8List rgba, int width, int height)`
  - `Future<Color?> paletteFromImageBytes(Uint8List bytes)`
  - `abstract class CoverPaletteExtractor { Future<Color?> extract(String imageUrl); }`
  - `class HttpCoverPaletteExtractor implements CoverPaletteExtractor` (constructeur sans argument)
  - `class CoverPaletteCache { Color? get(String url); void put(String url, Color color); }`
  - `final coverPaletteExtractorProvider = Provider<CoverPaletteExtractor>(...)`
  - `final coverPaletteCacheProvider = Provider<CoverPaletteCache>(...)`
  - `final coverColorProvider = FutureProvider.autoDispose.family<Color?, String>((ref, url) ...)`

- [ ] **Step 1: Write the failing tests** — `test/core/backdrop/cover_palette_test.dart`

```dart
group('dominantColorFromRgba', () {
  test('pochette majoritairement rouge → rouge dominant (bordure sombre ignoree)', () {
    // 64×64 : pixels (200,30,30) ; bandeau 8 px en bas = (10,10,10)
    final color = dominantColorFromRgba(rgba, 64, 64)!;
    // distance RGB à (200,30,30) < 40
  });
  test('image 100 % gris → repli sur la moyenne (aucun pixel retenu)', () {
    final color = dominantColorFromRgba(grayRgba, 8, 8)!;
    // chaque canal dans [118, 138]
  });
  test('aucun pixel → null', () {
    expect(dominantColorFromRgba(Uint8List(0), 0, 0), isNull);
  });
});
group('paletteFromImageBytes', () {
  test('PNG rouge genere en memoire → couleur proche du rouge', () async {
    // PictureRecorder → 32×32 rouge → toByteData(ImageByteFormat.png)
    final color = await paletteFromImageBytes(pngBytes)!;
    // distance au rouge < 40
  });
  test('octets invalides → null sans exception', () async {
    expect(await paletteFromImageBytes(Uint8List.fromList([1, 2, 3])), isNull);
  });
});
group('coverColorProvider', () {
  test('cache : une seule extraction par URL', () async {
    // container avec coverPaletteExtractorProvider surchargé (faux compteur)
    final first = await container.read(coverColorProvider('https://x/a.jpg').future);
    final second = await container.read(coverColorProvider('https://x/a.jpg').future);
    expect(first, second); expect(fake.calls, 1);
  });
  test('extraction qui renvoie null → valeur null, aucune erreur', () async {
    // fake renvoie null → container.read(...future) se resout sans throw
  });
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/core/backdrop/cover_palette_test.dart`
Expected: FAIL (erreur de compilation — `cover_palette.dart` absent)

- [ ] **Step 3: Implement `lib/core/backdrop/cover_palette.dart`**

Corps de l'algorithme (seul corps que la signature ne détermine pas) :

1. `dominantColorFromRgba` : échantillonnage en grille au plus 32×32 (`stepX = max(width ~/ 32, 1)`, idem Y), chaque pixel échantillonné alimente un bucket `(r >> 4, g >> 4, b >> 4)` (compteur + sommes R/G/B).
2. Filtre par pixel : luminance `0.2126r + 0.7152g + 0.0722b` dans `[0.15, 0.92]` (en 0..1) ET saturation `(max-min)/max ≥ 0.18` — gris et blancs exclus.
3. Score du bucket = `compte × (0.5 + saturation de la moyenne du bucket)` ; gagnant = score max ; résultat = moyenne des pixels du bucket gagnant.
4. Si aucun pixel ne passe le filtre → moyenne de tous les pixels échantillonnés ; si aucun pixel → `null`.
5. `paletteFromImageBytes` : `instantiateImageCodec(bytes)` → `frame.image.toByteData(format: ImageByteFormat.rawRgba)` → `dominantColorFromRgba` ; toute erreur de décodage → `null` (catch `Exception`).
6. `HttpCoverPaletteExtractor.extract` : `http.get(Uri.parse(url))` ; statut 200 → `paletteFromImageBytes(bodyBytes)`, sinon `null` ; exception réseau → `null`.
7. `coverColorProvider` : cache hit → `Color` immédiat ; sinon `extractor.extract(url)` ; `Color` non nulle → `cache.put` ; renvoie `Color?`.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/core/backdrop/cover_palette_test.dart`
Expected: PASS

- [ ] **Step 5: Analyze + Commit**

Run: `flutter analyze` → 0 issue ; `flutter test` → vert.
```bash
git add lib/core/backdrop/cover_palette.dart
git commit -m "feat: extraction de la couleur dominante d une pochette"
git add test/core/backdrop/cover_palette_test.dart
git commit -m "test: couverture de l extraction de couleur de pochette"
```

---

### Task 2: LinerPageBackground + résolveur de source par route

**Files:**
- Create: `lib/shared/widgets/liner_page_background.dart`
- Create: `lib/app/liner_background_source.dart`
- Test: `test/core/backdrop/liner_page_background_test.dart`
- Test: `test/app/liner_background_source_test.dart`

**Interfaces:**
- Consomme Task 1 (`coverColorProvider`, providers d'extraction).
- Produit (consommé par Task 3, 5, 6) :
  - `class LinerPageBackground extends ConsumerWidget { const LinerPageBackground({super.key, this.coverUrl}); final String? coverUrl; }`
  - `final linerRouteCoverUrlProvider = Provider.autoDispose.family<String?, String>((ref, String location) ...)`

- [ ] **Step 1: Write the failing tests**

`test/core/backdrop/liner_page_background_test.dart` — harnais maison `ProviderScope(overrides: [coverPaletteExtractorProvider.overrideWithValue(fake)]) + MaterialApp(home: Directionality(child: LinerPageBackground(coverUrl: ...)))` :

```dart
testWidgets('coverUrl nul → AnymusicBackground (neutre)', ...);
testWidgets('coverUrl presente → AnimatedContainer avec degradé teinte', ...);
//   → deuxi�me couleur du LinearGradient == Color.lerp(tokens.bgCanvas, tokens.accentPrimary, 0.4)!
//     quand l'extraction renvoie null (teinte de repli)
testWidgets('extraction coloree → deuxieme couleur == teinte extraite', ...);
testWidgets('disableAnimations true → AnimatedContainer.duration == Duration.zero', ...);
//   (harnais avec MediaQuery copyWith(disableAnimations: true))
testWidgets('disableAnimations false → duration == 400 ms', ...);
testWidgets('le fond IgnorePointer : tap au centre touche le contenu dessous', ...);
```

`test/app/liner_background_source_test.dart` — `ProviderContainer` avec dépôt Drift mémoire réel (`DriftPlaylistRepository(AppDatabase(memoryConnection()))`, pattern `playlists_ui_test`) + `searchRepositoryProvider` faux servant `ArtistDetail` :

```dart
test("'/playlists' → pochette du liked (coverUrl ou premier morceau)", ...);
test("'/playlist/p1' → coverUrl de p1, sinon premier morceau", ...);
test("'/playlists' sans liked → null", ...);
test("'/artist/a1' → imageUrl de la fiche ; fiche en erreur → null", ...);
test("'/settings' et '' → null", ...);
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/core/backdrop/liner_page_background_test.dart test/app/liner_background_source_test.dart`
Expected: FAIL (fichiers absents)

- [ ] **Step 3: Implement the two files**

`liner_page_background.dart` (doc-comment : fond décoratif, `IgnorePointer` + `ExcludeSemantics`, source unique `coverColorProvider`) :

```dart
class LinerPageBackground extends ConsumerWidget {
  const LinerPageBackground({super.key, this.coverUrl});
  final String? coverUrl;
  @override
  Widget build(BuildContext context, WidgetRef ref) { ... }
}
```

- `coverUrl` null ou vide → `const AnymusicBackground(logoAssetPath: AppLogo.assetName)`.
- Sinon : `reduce = MediaQuery.disableAnimationsOf(context)` ; `tint = ref.watch(coverColorProvider(coverUrl!)).valueOrNull ?? Color.lerp(tokens.bgCanvas, tokens.accentPrimary, 0.4)!` ;
  `AnimatedContainer(duration: reduce ? Duration.zero : const Duration(milliseconds: 400), curve: Curves.easeOutCubic, decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [tokens.bgCanvas, Color.lerp(tokens.bgCanvas, tint, 0.55)!])))`.
- Enveloppé dans `IgnorePointer(child: ExcludeSemantics(child: ...))`.

`liner_background_source.dart` :

```dart
final linerRouteCoverUrlProvider =
    Provider.autoDispose.family<String?, String>((ref, String location) {
  // segments = Uri.parse(location).pathSegments
  // [] ou ['playlists'] → liked : state.playlists.firstWhere((p) => p.isLikedSongs, orElse: null)
  //   → playlist?.coverUrl ?? (songs non vides ? songs.first.coverUrl : null)
  // ['playlist', id]    → state.byId(id) → même règle de repli
  // ['artist', id]      → ref.watch(artistControllerProvider(id)).valueOrNull?.imageUrl
  // sinon               → null
});
```

Attention : regarder `playlistsControllerProvider` et `artistControllerProvider` uniquement dans les branches correspondantes (un `ref.watch` conditionnel dans un `Provider` est légal et évite un fetch artiste sur `/settings`).

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/core/backdrop/liner_page_background_test.dart test/app/liner_background_source_test.dart`
Expected: PASS

- [ ] **Step 5: Analyze + Commit**

Run: `flutter analyze` → 0 issue ; `flutter test` → vert.
```bash
git add lib/shared/widgets/liner_page_background.dart
git commit -m "feat: fond de page teinte par la couleur de la pochette"
git add lib/app/liner_background_source.dart
git commit -m "feat: source du fond de page derivee de la route courante"
git add test/core/backdrop/liner_page_background_test.dart
git commit -m "test: rendu du fond de page et repli en cas d echec"
git add test/app/liner_background_source_test.dart
git commit -m "test: resolution de la pochette par localisation"
```

---

### Task 3: Montage racine du fond + remplacements + suppression de LinerBackdrop

**Files:**
- Modify: `lib/main.dart` (builder de `MaterialApp.router`, `_RootLinerBackground`)
- Modify: `lib/app/shell/liner/liner_desktop_shell.dart:70-135`
- Modify: `lib/app/shell/app_shell.dart:89-91`
- Modify: `lib/features/player/presentation/player_screen.dart:74-76`
- Modify: `lib/features/artist/presentation/artist_screen.dart:77` (`background:`)
- Modify: `lib/features/playlists/presentation/playlist_detail_screen.dart:94` (`background:`)
- Modify: `test/helpers/app.dart` (override extracteur neutre)
- Delete: `lib/core/backdrop/liner_backdrop.dart`
- Test: `test/app/root_background_test.dart` (créé), `test/app/shell/liner_desktop_shell_test.dart` (mise à jour)

**Interfaces:**
- Consomme Task 2 (`LinerPageBackground`, `linerRouteCoverUrlProvider`).
- Produit : fond visible derrière toutes les branches (desktop ET Android), `LinerBackdrop` n'existe plus.

- [ ] **Step 1: Write the failing tests** — `test/app/root_background_test.dart`

```dart
testWidgets("appAt('/playlists') : LinerPageBackground monte a la racine", ...);
//   → find.byType(LinerPageBackground) findsWidgets
testWidgets("appAt('/settings') : fond neutre monte (AnymusicBackground)", ...);
testWidgets("detail de playlist : background du GlassScaffold == LinerPageBackground", ...);
//   → pump appAt('/playlist/<id>') avec une playlist seedée ; trouver le GlassScaffold
//     dont le paramètre background est un LinerPageBackground (find par widget)
```

Mise à jour `liner_desktop_shell_test.dart` (tâche rouge) : dans le test « rayon 12 px et marge OS », ajouter `expect(decoration.color, isNull, reason: 'carte translucide : le fond de page transparait')`.

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/app/root_background_test.dart test/app/shell/liner_desktop_shell_test.dart`
Expected: FAIL (fond absent ; carte encore opaque)

- [ ] **Step 3: Implement**

a) `main.dart` — dans le `builder` de `MaterialApp.router`, construire d'abord l'arbre existant (les deux branches `withWindowTitleBar` inchangées), puis retourner :

```dart
Stack(children: [
  Positioned.fill(child: _RootLinerBackground(router: _router)),
  Positioned.fill(child: tree),
])
```

`_RootLinerBackground extends ConsumerWidget` (privé, `main.dart`) : `ListenableBuilder(listenable: router.routerDelegate, builder: (context, _) => Consumer(builder: (context, ref, _) => LinerPageBackground(coverUrl: ref.watch(linerRouteCoverUrlProvider(router.routerDelegate.currentConfiguration.uri.toString())))))`.

b) `liner_desktop_shell.dart` — supprimer l'import `liner_backdrop`, supprimer `color: tokens.bgSurface` de la `BoxDecoration` de la carte (border + rayon seuls), remplacer le bloc `LinerBackdrop(coverUrl: ..., child: content)` par `content`, retirer le `watch(playerControllerProvider)` devenu inutile (et son import si rien d'autre ne l'utilise), mettre à jour le doc-comment (le fond vient de la racine).

c) `app_shell.dart` — `background: AnymusicBackground(...)` → `background: LinerPageBackground(coverUrl: ref.watch(linerRouteCoverUrlProvider(_currentLocation(context))))` où `_currentLocation` = `GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration.uri.toString() ?? ''` (helper privé du fichier).

d) `player_screen.dart` — `background: AnymusicBackground(...)` → `background: const LinerPageBackground()` (neutre), imports ajustés.

e) `artist_screen.dart` — ajouter `background: LinerPageBackground(coverUrl: detail.valueOrNull?.imageUrl)` au `GlassScaffold`.

f) `playlist_detail_screen.dart` — ajouter `background: LinerPageBackground(coverUrl: playlist?.coverUrl ?? (songs.isNotEmpty ? songs.first.coverUrl : null))` au `GlassScaffold` (playlist et songs déjà calculés dans le build ; repli exact de `PlaylistCover`).

g) `test/helpers/app.dart` — dans `_withPlayerComposition`, ajouter l'override `coverPaletteExtractorProvider.overrideWithValue(_NeutrualPaletteExtractor())` avec classe privée `implements CoverPaletteExtractor { Future<Color?> extract(String url) async => null; }` : aucun réseau de palette dans les tests d'application.

h) Supprimer `lib/core/backdrop/liner_backdrop.dart`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/app/root_background_test.dart test/app/shell/liner_desktop_shell_test.dart`
Expected: PASS

- [ ] **Step 5: Full suite + Commit**

Run: `flutter analyze` → 0 issue ; `flutter test` → vert (corriger toute régression du lot dans cette tâche : c'est elle qui retire `LinerBackdrop`).
```bash
git add lib/main.dart
git commit -m "feat: fond de page monte a la racine du routeur"
git add lib/app/shell/liner/liner_desktop_shell.dart
git commit -m "feat: carte du shell translucide, LinerBackdrop retire"
git add lib/app/shell/app_shell.dart
git commit -m "feat: fond de page teinte derriere la coquille mobile"
git add lib/features/player/presentation/player_screen.dart
git commit -m "feat: lecteur sur le fond de page racine"
git add lib/features/artist/presentation/artist_screen.dart
git commit -m "feat: fiche artiste sur le fond de page teinte"
git add lib/features/playlists/presentation/playlist_detail_screen.dart
git commit -m "feat: detail de playlist sur le fond de page teinte"
git add test/helpers/app.dart
git commit -m "test: extracteur de palette neutre dans les harnais d app"
git add lib/core/backdrop/liner_backdrop.dart
git commit -m "feat: suppression du fond Liner backdrop"
git add test/app/root_background_test.dart
git commit -m "test: montage du fond de page a la racine"
git add test/app/shell/liner_desktop_shell_test.dart
git commit -m "test: carte du shell attendue translucide"
```

---

### Task 4: Artistes aimés — contrat domaine, persistance, contrôleur

**Files:**
- Create: `lib/domain/repositories/liked_artists_repository.dart`
- Create: `lib/data/persistence/liked_artists_repository.dart`
- Create: `lib/features/artist/liked_artists_controller.dart`
- Test: `test/data/persistence/liked_artists_repository_test.dart`
- Test: `test/features/artist/liked_artists_controller_test.dart`

**Interfaces:**
- Produit (consommé par Task 5, 6) :

```dart
class LikedArtist {
  const LikedArtist({required this.id, required this.name, this.imageUrl});
  final String id; final String name; final String? imageUrl;
  // == / hashCode sur les trois champs
}
abstract class LikedArtistsRepository {
  Future<List<LikedArtist>> list();
  Stream<List<LikedArtist>> watch();      // émet la liste courante à l'écoute, puis chaque mutation
  Future<void> add(LikedArtist artist);   // idempotent : un id = une entrée (remplace)
  Future<void> remove(String id);         // id absent = no-op
}
final likedArtistsRepositoryProvider = Provider<LikedArtistsRepository>(
  (ref) => SharedPreferencesLikedArtistsRepository(),
);
class LikedArtistsNotifier extends Notifier<List<LikedArtist>> { ... }
final likedArtistsControllerProvider =
    NotifierProvider<LikedArtistsNotifier, List<LikedArtist>>(LikedArtistsNotifier.new);
// LikedArtistsNotifier : bool isLiked(String id) ; Future<void> toggle(LikedArtist artist)
```

- [ ] **Step 1: Write the failing tests**

`test/data/persistence/liked_artists_repository_test.dart` (pattern `sync_config_test` : `setUp(() => SharedPreferences.setMockInitialValues({}))`) :

```dart
test('ajout puis list : ordre d insertion, meme cle de persistance', ...);
test('add idempotent : deux memes id = une seule entree (nom mis a jour)', ...);
test('remove supprime ; retirer un id absent ne plante pas', ...);
test('watch : emission initiale a l ecoute puis a chaque mutation', ...);
test('JSON corrompu sous la cle → liste vide, aucune exception', () async {
  SharedPreferences.setMockInitialValues({'artists.liked': '{pas du json'});
  expect(await repo.list(), isEmpty);
});
```

`test/features/artist/liked_artists_controller_test.dart` — `ProviderContainer(overrides: [likedArtistsRepositoryProvider.overrideWithValue(fakeEnMemoire)])` :

```dart
test('build publie la liste du depot', ...);
test('toggle ajoute puis retire, l etat suit le watch', ...);
test('isLiked reflete la liste courante', ...);
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/data/persistence/liked_artists_repository_test.dart test/features/artist/liked_artists_controller_test.dart`
Expected: FAIL (fichiers absents)

- [ ] **Step 3: Implement**

- `SharedPreferencesLikedArtistsRepository` : clé `'artists.liked'`, `jsonEncode` d'une liste de maps `{'id','name','imageUrl'}` (sérialisation privée dans ce fichier, jamais dans le domaine) ; lecture paresseuse avec cache mémoire ; `watch()` = `StreamController.broadcast` qui rejoue la liste courante à chaque `listen` ; `add`/`remove` relisent → mutent → écrivent → publient ; `FormatException` à la lecture → `[]` (et la clé reste telle quelle jusqu'à la prochaine écriture).
- `LikedArtistsNotifier extends Notifier<List<LikedArtist>>` — pattern `PlaylistsNotifier` : dans `build()`, `final sub = ref.read(likedArtistsRepositoryProvider).watch().listen((all) => state = all); ref.onDispose(sub.cancel); return const [];` puis `state =` piloté par le stream.
- `toggle` : `isLiked(artist.id) ? remove(id) : add(artist)` — le stream publie le résultat ; `isLiked` lit `state`.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/data/persistence/liked_artists_repository_test.dart test/features/artist/liked_artists_controller_test.dart`
Expected: PASS

- [ ] **Step 5: Analyze + Commit**

Run: `flutter analyze` → 0 issue ; `flutter test` → vert.
```bash
git add lib/domain/repositories/liked_artists_repository.dart
git commit -m "feat: contrat domaine des artistes aimes"
git add lib/data/persistence/liked_artists_repository.dart
git commit -m "feat: persistance des artistes aimes en preferences locales"
git add lib/features/artist/liked_artists_controller.dart
git commit -m "feat: controleur des artistes aimes"
git add test/data/persistence/liked_artists_repository_test.dart
git commit -m "test: depot des artistes aimes (persistance, watch, json casse)"
git add test/features/artist/liked_artists_controller_test.dart
git commit -m "test: bascule coeur des artistes aimes"
```

---

### Task 5: Grille de cartes playlists + section Artistes (desktop) + animations

**Files:**
- Create: `lib/features/playlists/presentation/playlists_grid.dart`
- Modify: `lib/features/playlists/presentation/playlists_screen.dart` (`_body`)
- Modify: `test/features/playlists/playlists_ui_test.dart` (harnais : overrides + durées d'animation)
- Test: `test/features/playlists/playlists_ui_test.dart` — nouveau `group('grille desktop des playlists')`

**Interfaces:**
- Consomme Task 4 (`likedArtistsControllerProvider`).
- Produit : `class PlaylistsGrid extends ConsumerWidget { const PlaylistsGrid({super.key, required this.playlists, this.failure}); final List<Playlist> playlists; final Failure? failure; }`
- Clés produites : `liked-card`, `playlist-card-<id>`, `artist-card-<id>`, `artists-section`, `artists-empty`, `stagger-<index>`.

- [ ] **Step 1: Write the failing tests** — nouveau groupe dans `playlists_ui_test.dart`

Préparation du harnais : `_harness` reçoit `List<Override> extra` (appendé aux overrides) et `bool disableAnimations = true` (le `copyWith` du builder). Nouveaux imports : `liner_desktop_mode.dart`, `liked_artists_controller.dart`, `liner_page_background` non requis.

```dart
// Semence : liked + 2 playlists (dont une avec 4 pochettes) + 1 artiste aimé via
// likedArtistsRepositoryProvider.overrideWithValue(fake) ou prefs mock + add.
group('grille desktop des playlists', () {
  uiTest('carte Liked en premier, une carte par playlist, section Artistes', ...);
  //   desktop: true → keys : liked-card (1), playlist-card-* (2), artists-section (1)
  //   ordre : centerY(liked) < centerY(des cartes playlist)
  uiTest('carte Liked : coeur sur degrade + compteur reel', ...);
  //   descendant de liked-card : findIcon(MingCuteIcons.heartFill) + text 'N morceau(x)'
  uiTest('collage 2x2 : quatre pochettes, puis repli monogramme si couverture absente', ...);
  //   playlist 4 titres avec coverUrl → 4 SongCover dans playlist-card-* ;
  //   playlist sans coverUrl → aucune exception, monogramme rendu
  uiTest('section vide : « Aucun artiste aimé pour l instant. », aucune carte artiste', ...);
  uiTest('clic carte playlist → detail ; clic carte artiste → fiche', ...);
  //   (montage sans routeur : pousses locales, même filet que PlaylistTile._open)
  uiTest('survol : scale 1.03 et duree zero sous reduced motion', ...);
  //   geste souris (createGesture kind mouse + moveTo) sur playlist-card-* :
  //   tester.widget<AnimatedScale>(...).scale == 1.03 et .duration == Duration.zero
  uiTest('stagger : wrapper absent sous reduced motion, actif sinon', ...);
  //   disableAnimations: true → find.byKey('stagger-0') findsNothing
  //   disableAnimations: false → findsOneWidget ; pumpAndSettle ; Opacity.value == 1
  uiTest('largeurs 800 et 1440 px sans debordement', ...);
  //   physicalSize regle (pattern des tests largeurs existants), takeException null
  uiTest('mode bureau eteint → la liste mobile reste (PlaylistTile)', ...);
  //   desktop: false → find.byType(PlaylistTile) findsWidgets, find.byKey('liked-card') findsNothing
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/features/playlists/playlists_ui_test.dart --plain-name "grille desktop"`
Expected: FAIL (clés introuvables)

- [ ] **Step 3: Implement**

`playlists_grid.dart` :

- `PlaylistsGrid.build` → `CustomScrollView(slivers: [ si failure : banner ; SliverPadding(fromLTRB(md, md, md, 100), slivers: [ SliverGrid (cartes), SliverToBoxAdapter (section Artistes) ]) ])`.
- `SliverGrid` : `SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 260, mainAxisExtent: 300, crossAxisSpacing: spaceMd, mainAxisSpacing: spaceMd)` ; enfants = carte Liked (si `playlists.any(isLikedSongs)`, en PREMIER, liked retiré de la suite) puis une `_PlaylistCard` par autre playlist, dans l'ordre du dépôt.
- `_LikedCard` : aire carrée `Container(decoration: LinearGradient([tokens.bgCanvas, tokens.bgPanel]))` + `AppIcon(MingCuteIcons.heartFill, color: tokens.accentPrimary)` centré, puis `playlist.name` et le compteur réel (mêmes libellés que `PlaylistTile`) ; ouverture = même `_open` que `PlaylistTile` (extraire la logique en fonction privée partagée ou dupliquer les 8 lignes `GoRouter.maybeOf` → `pushNamed` sinon `Navigator.push(PlaylistDetailScreen)`).
- `_PlaylistCard` : collage 2×2 (`GridView.count(shrinkWrap, crossAxisCount: 2)` de cellules : `SongCover(url: ...)` si le morceau a une `coverUrl`, sinon carré dégradé `[tokens.bgCanvas, tokens.bgPanel]` avec la première lettre de `playlist.name`) + nom + compteur.
- `_HoverCard` (Stateful) : `MouseRegion(cursor: SystemMouseCursors.click, onEnter/onExit → setState)` + `Card(color: tokens.bgGlass, elevation: hovered ? 8 : 0, child: AnimatedScale(scale: hovered ? 1.03 : 1, duration: reduce ? Duration.zero : tokens.durationDefault, curve: Curves.easeOutCubic, child: ...))`.
- `_StaggerCard({required int index, required Widget child})` : si `MediaQuery.disableAnimationsOf(context)` → retourner `child` tel quel ; sinon `TweenAnimationBuilder<double>` dur `delay + 200 ms` (`delay = 40 * index`), `curve: Interval(delay / total, 1, curve: Curves.easeOutCubic)`, pilotant `Opacity` + `Transform.translate(Offset(0, 12 * (1 - value)))`, avec `Key('stagger-$index')`.
- Section Artistes : `SliverToBoxAdapter` → en-tête style `_sectionHeader` de `library_screen.dart:285` (libellé « Artistes » + compteur issu de la donnée, `Key('artists-section')`), puis `Wrap(spacing: spaceMd, runSpacing: spaceMd)` de `_ArtistCard` : `Hero(tag: 'artist-cover-${a.id}')` sur `ClipOval` (photo `Image.network` repli `AppLogo`, `ExcludeSemantics`), nom dessous, sous-titre « Artiste » ; clic → `pushNamed('artist')` (repli `Navigator.push(ArtistScreen)` sans routeur). Liste = `ref.watch(likedArtistsControllerProvider)` ; vide → `Text('Aucun artiste aimé pour l'instant.')` key `artists-empty` (aucune carte, aucune action fantôme).
- `playlists_screen.dart._body` : après les états chargement/erreur/vide, `if (ref.watch(linerDesktopModeProvider)) return PlaylistsGrid(playlists: state.playlists, failure: state.failure);` — la liste mobile et les FABs ne changent pas.

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/features/playlists/playlists_ui_test.dart`
Expected: PASS (ancien groupe liste inclus)

- [ ] **Step 5: Analyze + Commit**

Run: `flutter analyze` → 0 issue ; `flutter test` → vert.
```bash
git add lib/features/playlists/presentation/playlists_grid.dart
git commit -m "feat: grille de cartes playlists et section artistes en bureau"
git add lib/features/playlists/presentation/playlists_screen.dart
git commit -m "feat: la branche bascule entre liste mobile et grille bureau"
git add test/features/playlists/playlists_ui_test.dart
git commit -m "test: grille bureau, survol, stagger et largeurs"
```

---

### Task 6: Fiche artiste refaite — actions, cœur aimé, « Tout afficher »

**Files:**
- Modify: `lib/features/artist/presentation/artist_screen.dart`
- Modify: `lib/features/playlists/presentation/add_to_playlist_sheet.dart` (`showAddSongsToPlaylistSheet`)
- Test: `test/features/artist/artist_screen_test.dart`
- Test: `test/features/playlists/playlists_ui_test.dart` (groupe feuille existant)

**Interfaces:**
- Consomme Task 4 (`likedArtistsControllerProvider`), Task 2 (`LinerPageBackground` déjà posé en Task 3).
- Produit :
  - `Future<void> showAddSongsToPlaylistSheet(BuildContext context, {required List<Song> songs})`
  - Clés : `artist-play`, `artist-shuffle`, `artist-add`, `artist-like`, `artist-popular-header`, `artist-show-all`.

- [ ] **Step 1: Write the failing tests**

`artist_screen_test.dart` (fixtures : ajouter `_kDetailLongue` avec 7 morceaux ; `setUp` avec `SharedPreferences.setMockInitialValues({})` si le harnais ne le fait pas déjà ; wrapper du fichier = `artistUiTest`) :

```dart
group('actions de la fiche', () {
  artistUiTest('boutons Lecture, Aléatoire, Ajouter, cœur — cibles ≥ 44 px, role button', ...);
  //   keys trouvés ; getSize(...).shortestSide >= 44 pour chacun
  artistUiTest('Lecture : setQueue(topSongs) → file + lecture en cours', ...);
  //   tap artist-play → container.read(playerControllerProvider).queue ids == topSongs ids
  artistUiTest('Aléatoire : setShuffle(true) et même contenu de file melange', ...);
  artistUiTest('cœur : toggle ajoute puis retire l artiste (etat suivi)', ...);
  //   tap → likedArtistsControllerProvider contient id ; tap → plus là ; icone heartFill vs heartLine
  artistUiTest('Titres populaires : 5 puis Tout afficher → 7', ...);
  //   _kDetailLongue : 5 SongTile + artist-show-all ; tap → 7 SongTile, bouton disparu
  artistUiTest('fiche sans cœur aimé : rien d invente (pas de compteur d auditeurs)', ...);
  //   find.textContaining('auditeur') findsNothing ; largeurs 360/1440 sans debordement
});
```

`playlists_ui_test.dart` — groupe « feuille réutilisable », nouveau test :

```dart
uiTest('feuille multi-morceaux : choisit la playlist, ajoute tous les morceaux absents', ...);
//   pump ShowAddSongsToPlaylistSheet-equivalent (ou le widget direct) avec 3 morceaux,
//   tap sur la playlist → repo : 3 morceaux presents ; seconde ouverture → doublons exclus
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/features/artist/artist_screen_test.dart`
Expected: FAIL (clés introuvables)

- [ ] **Step 3: Implement**

a) `add_to_playlist_sheet.dart` :

```dart
Future<void> showAddSongsToPlaylistSheet(
  BuildContext context, {required List<Song> songs}) { ... }
```

Feuille même forme que `AddToPlaylistSheet` : titre « Ajouter N morceaux à une playlist » (`N = songs.length`, réel), liste des playlists via `_PlaylistChoiceTile` ; au tap : pour chaque morceau **absent** de la playlist (filtre sur `state.byId(id)?.songs`, ids) → `notifier.addSong(playlistId, song)` en séquence, puis `pop` ; `songs` vide → `StateView.empty` (jamais d'action fantôme).

b) `artist_screen.dart` :

- `_Body` → `ConsumerStatefulWidget` (état local `bool _showAll = false`).
- En-tête : `_ArtistAvatar(size: 120)` enveloppé dans `Hero(tag: 'artist-cover-$artistId')` (même tag que la carte de la grille, Task 5), nom (`artist-name`) et compteur (`artist-count`) inchangés.
- Rangée d'actions sous l'en-tête, `Wrap(spacing: spaceSm, runSpacing: spaceSm)`, chaque bouton `minimumSize: Size(44, 44)` + `VisualDensity.standard` :
  - `artist-play` — `FilledButton.icon` « Lecture » → `unawaited(notifier.setQueue(detail.topSongs))` (aucune navigation : le mini-lecteur reflète la file).
  - `artist-shuffle` — `OutlinedButton.icon` « Aléatoire » → `setShuffle(true)` puis `setQueue(List<Song>.of(detail.topSongs)..shuffle(Random()))`.
  - `artist-add` — `OutlinedButton.icon` « Ajouter » → `showAddSongsToPlaylistSheet(context, songs: detail.topSongs)`.
  - `artist-like` — `IconButton` cœur : `liked = ref.watch(likedArtistsControllerProvider).any((a) => a.id == artistId)` ; icône `MingCuteIcons.heartFill` (accent) si aimé sinon `MingCuteIcons.heartLine` (textSecondary) ; `onPressed` → `toggle(LikedArtist(id: detail.id, name: detail.name, imageUrl: detail.imageUrl))` ; `tooltip` « Retirer des artistes aimés » / « Ajouter aux artistes aimés » (le `IconButton` porte le rôle button).
- Section « Titres populaires » : en-tête `Text('Titres populaires')` key `artist-popular-header` ; liste = `_showAll ? songs : songs.take(5)` ; si `songs.length > 5 && !_showAll` → `TextButton` key `artist-show-all` libellé « Tout afficher » → `setState(() => _showAll = true)`.
- Bio, file de téléchargement, bouton « Télécharger les morceaux », états loading/erreur/empty : conservés à l'identique.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/features/artist/artist_screen_test.dart test/features/playlists/playlists_ui_test.dart`
Expected: PASS (mettre à jour les tests existants de la fiche qui ciblent l'ancienne structure, sans affaiblir leurs assertions d'origine)

- [ ] **Step 5: Analyze + Commit**

Run: `flutter analyze` → 0 issue ; `flutter test` → vert.
```bash
git add lib/features/playlists/presentation/add_to_playlist_sheet.dart
git commit -m "feat: feuille d ajout de plusieurs morceaux a une playlist"
git add lib/features/artist/presentation/artist_screen.dart
git commit -m "feat: fiche artiste refaite, coeur aime et titres populaires"
git add test/features/artist/artist_screen_test.dart
git commit -m "test: actions, coeur et tout afficher de la fiche artiste"
git add test/features/playlists/playlists_ui_test.dart
git commit -m "test: feuille d ajout en masse depuis la fiche artiste"
```

---

### Task 7: Renommage de playlist par double-clic dans le détail

**Files:**
- Modify: `lib/features/playlists/presentation/playlist_detail_screen.dart` (widget privé `_EditablePlaylistName`)
- Test: `test/features/playlists/playlists_ui_test.dart` (groupe détail)

**Interfaces:**
- Consomme : `notifier.rename(playlistId, name)` existant.
- Produit : clés `playlist-detail-name` (inchangée), `playlist-detail-name-field`.

- [ ] **Step 1: Write the failing tests** — groupe « écran détail d une playlist »

```dart
uiTest('double-clic sur le nom ouvre le champ inline', ...);
//   deux tapis rapprochés sur playlist-detail-name → playlist-detail-name-field trouvé,
//   texte initial == nom courant, autofocus
uiTest('Entrée valide le renommage', ...);
//   enterText 'Road trip 2' + testTextInput.receiveAction(TextInputAction.done)
//   → find.text('Road trip 2') + champ fermé + depot renommé
uiTest('Echap annule sans ecrire', ...);
//   enterText 'Bidon' + sendKeyEvent(LogicalKeyboardKey.escape)
//   → champ fermé, nom inchangé dans le depot
uiTest('nom vide ou en blanc : aucun renommage, champ fermé', ...);
uiTest('le bouton renommer de len-tete existe toujours (en plus du double-clic)', ...);
//   find.byKey('playlist-detail-name') toujours present quand le champ est fermé
```

- [ ] **Step 2: Run test to verify it fails**

Run: `flutter test test/features/playlists/playlists_ui_test.dart --plain-name "double-clic"`
Expected: FAIL

- [ ] **Step 3: Implement**

Widget privé `_EditablePlaylistName extends StatefulWidget` (`{required Playlist playlist, required Future<void> Function(String name) onRename}`) remplaçant le `Text` de l'en-tête :

- État `false` : `GestureDetector(onDoubleTap: () => setState(() => _editing = true), child: Text(playlist.name, key: Key('playlist-detail-name'), ...))` — style `titleLarge/textPrimary` identique à aujourd'hui.
- État `true` : `TextField(key: Key('playlist-detail-name-field'), autofocus: true, initialValue: playlist.name, style: ..., onSubmitted: _submit, ...)` enveloppé d'un `Focus(onKeyEvent: ...)` qui intercepte `LogicalKeyboardKey.escape` (état keyDown) → `_cancel()` (ferme sans renommer, `KeyEventResult.handled`).
- `_submit(String raw)` : `final name = raw.trim();` ; si vide → fermer sans renommer ; sinon `await onRename(name)` puis fermer ; `mounted` vérifié avant `setState` (l'asynchrone du dépôt).
- Le `Text` reprend la main au prochain build (le watch du dépôt publie le nouveau nom).
- Le bouton renommer existant (`playlist-detail-rename`) et le bouton supprimer sont intacts (décision : le double-clic est **en plus**).

- [ ] **Step 4: Run test to verify it passes**

Run: `flutter test test/features/playlists/playlists_ui_test.dart`
Expected: PASS

- [ ] **Step 5: Analyze + Commit**

Run: `flutter analyze` → 0 issue ; `flutter test` → vert.
```bash
git add lib/features/playlists/presentation/playlist_detail_screen.dart
git commit -m "feat: renommage de playlist par double-clic sur le nom"
git add test/features/playlists/playlists_ui_test.dart
git commit -m "test: renommage inline validation entree et echap"
```

---

### Task 8: Transitions axis-X + Hero de pochette (desktop uniquement)

**Files:**
- Modify: `lib/app/router.dart` (helper `linerTopLevelPage` + les 3 routes de haut niveau)
- Modify: `lib/features/playlists/presentation/playlists_grid.dart` (Hero cartes)
- Modify: `lib/features/playlists/presentation/playlist_detail_screen.dart` (Hero en-tête)
- Modify: `lib/features/artist/presentation/artist_screen.dart` (Hero avatar)
- Test: `test/app/router_test.dart` (nouveau groupe)

**Interfaces:**
- Produit :

```dart
@visibleForTesting
Page<void> linerTopLevelPage({
  required bool desktop,
  required bool reduceMotion,
  required String pageKey,
  required Widget child,
});
// !desktop            → MaterialPage(child: child)            [Android inchange]
// desktop && reduce   → CustomTransitionPage, transitionDuration: Duration.zero
// desktop             → CustomTransitionPage, transitionDuration: tokens.durationSlow (300 ms)
//   transitionsBuilder : animation → SlideTransition(Offset(1,0)→Offset.zero)
//                        secondaryAnimation → SlideTransition(Offset.zero→Offset(-0.25,0))
//                        curve : Curves.easeOutCubic sur les deux
```

Tags Hero : `playlist-cover-<playlist.id>` (carte grille ↔ en-tête détail), `artist-cover-<artistId>` (carte grille ↔ photo fiche).

- [ ] **Step 1: Write the failing tests** — `router_test.dart`, nouveau groupe

```dart
group('transitions de haut niveau en mode bureau', () {
  test('sans bureau → MaterialPage (aucune glisse)', () {
    final page = linerTopLevelPage(desktop: false, reduceMotion: false, pageKey: 'x', child: const SizedBox());
    expect(page, isA<MaterialPage>());
  });
  test('bureau + reduceMotion → CustomTransitionPage a duree nulle', ...);
  test('bureau → CustomTransitionPage de 300 ms, courbe easeOutCubic', ...);
  uiTest('poussee d une carte : la page glisse depuis la droite', ...);
  //   appAtWithOverrides('/playlists', linerDesktopOverrides()) + playlist seedee
  //   tap liked-card → un pump() → exist un SlideTransition dont position.value.dx > 0.5
  //   pumpAndSettle → PlaylistDetailScreen visible, takeException null
  uiTest('Hero : un seul tag par route, aucun apres navigation', ...);
  //   grille puis detail → find.byTag? (parcourir find.byType(Hero)) : tags uniques par route ;
  //   pumpAndSettle puis takeException null (pas d exception Hero)
});
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `flutter test test/app/router_test.dart --plain-name "transitions"`
Expected: FAIL (`linerTopLevelPage` absent, pas de glisse)

- [ ] **Step 3: Implement**

a) `router.dart` — helper `linerTopLevelPage` (signature ci-dessus ; corps : `MaterialPage` ou `CustomTransitionPage<void>(key: ValueKey(pageKey), child: child, transitionDuration: ..., transitionsBuilder: ...)`). Dans `pageBuilder` des routes `player`, `playlist`, `artist` :

```dart
pageBuilder: (context, state) {
  final desktop = ProviderScope.containerOf(context, listen: false).read(linerDesktopModeProvider);
  final reduce = MediaQuery.disableAnimationsOf(context);
  return linerTopLevelPage(
    desktop: desktop, reduceMotion: reduce,
    pageKey: state.pageKey.value ?? state.location,
    child: const PlayerScreen(), // ou PlaylistDetail / ArtistScreen
  );
}
```

(`state.pageKey` : `ValueKey<String>` — utiliser `state.pageKey.value!` ; le helper construit sa propre clé.)

b) Hero — dans `playlists_grid.dart`, envelopper l'aire de couverture de `_LikedCard` et de `_PlaylistCard` de `Hero(tag: 'playlist-cover-${playlist.id}')` ; dans `playlist_detail_screen.dart`, envelopper `PlaylistCover(playlist: playlist, size: tokens.size56)` de `Hero(tag: 'playlist-cover-${playlist.id}')` (déjà importé) ; dans `artist_screen.dart`, l'avatar porte déjà `artist-cover-$artistId` (posé en Task 6) — vérifier l'unicité (un seul Hero par tag par route : la grille est hors détail, la fiche est hors grille).

c) Vérifier que le mode bureau éteint ne construit AUCUN `SlideTransition` supplémentaire : le helper rend `MaterialPage` — les tests Android existants (`router_test` sans overrides) doivent rester verts sans modification.

- [ ] **Step 4: Run tests to verify they pass**

Run: `flutter test test/app/router_test.dart`
Expected: PASS

- [ ] **Step 5: Analyze + Commit**

Run: `flutter analyze` → 0 issue ; `flutter test` → vert.
```bash
git add lib/app/router.dart
git commit -m "feat: transitions axis-x des pages de haut niveau en bureau"
git add lib/features/playlists/presentation/playlists_grid.dart
git commit -m "feat: hero de pochette sur les cartes de la grille"
git add lib/features/playlists/presentation/playlist_detail_screen.dart
git commit -m "feat: hero de pochette sur len-tete du detail"
git add lib/features/artist/presentation/artist_screen.dart
git commit -m "feat: hero de la photo artiste"
git add test/app/router_test.dart
git commit -m "test: transitions bureau, glisse et hero sans exception"
```

---

### Task 9: Accueil bureau réduit à la grille (héros retiré)

**Files:**
- Modify: `lib/app/router.dart` (route `/playlists` → `PlaylistsScreen`, suppression de `_DesktopLanding`)
- Delete: `lib/features/home/presentation/liner_home_screen.dart`
- Delete: `test/features/home/liner_home_screen_test.dart`
- Test: `test/app/router_test.dart` (vert sans modification attendue — vérifier)

**Interfaces:**
- Consomme Task 5 (`PlaylistsGrid` derrière `PlaylistsScreen`).

- [ ] **Step 1: Observe the failing state** — le retrait est le test : écrire d'abord le test d'absence dans `router_test.dart` :

```dart
test("mode bureau : /playlists n affiche que PlaylistsScreen (pas de hero d accueil)", () async {
  // appAtWithOverrides('/playlists', linerDesktopOverrides())
  // expect(find.byType(PlaylistsScreen), findsOneWidget)
  // expect(find.byKey(const Key('liner-home')), findsNothing)  // key disparu avec l ecran
});
```

Run: `flutter test test/app/router_test.dart --plain-name "hero d accueil"` — FAIL tant que `_DesktopLanding` montre encore `LinerHomeScreen` (si le test passe déjà car la clé n'est pas montée, le constater et passer à l'état suivant : la suppression du fichier est la preuve).

- [ ] **Step 2: Implement**

- `router.dart` : la route `playlists` appelle directement `const PlaylistsScreen()` ; supprimer la classe `_DesktopLanding`, l'import `liner_home_screen` et (si plus rien ne les référence) l'import `liner_desktop_mode` devenu inutile dans ce fichier.
- Supprimer `lib/features/home/presentation/liner_home_screen.dart` et `test/features/home/liner_home_screen_test.dart` (dossier `lib/features/home/` entier vidé).

- [ ] **Step 3: Run full suite**

Run: `flutter test` → vert (toute référence résiduelle à `LinerHomeScreen` casse la compilation : la corriger dans cette tâche).
Run: `flutter analyze` → 0 issue.

- [ ] **Step 4: Commit**

```bash
git add lib/app/router.dart
git commit -m "feat: accueil bureau reduit a la grille playlists"
git add lib/features/home/presentation/liner_home_screen.dart
git commit -m "feat: suppression du hero d accueil bureau"
git add test/features/home/liner_home_screen_test.dart
git commit -m "test: suppression des tests du hero d accueil"
git add test/app/router_test.dart
git commit -m "test: la branche playlists bureau n affiche que la grille"
```

---

### Task 10: Vérification finale — analyze, lot complet, build Windows release

- [ ] **Step 1: Analyze + full test**

Run: `flutter analyze` → 0 issue.
Run: `flutter test` → vert (une seule commande flutter à la fois ; si flaky ≈ 22 tests, relancer LA commande fautive seule, jamais en parallèle).

- [ ] **Step 2: Build release**

Run: `flutter build windows --release`
Expected: `BUILD SUCCESSFUL` ; binaire `build\windows\x64\runner\Release\anymusic.exe`.

- [ ] **Step 3: Revue visuelle minimale (sans question à l'utilisateur)**

Lancer l'exécutable, vérifier à l'œil : fond teinté qui change entre grille → détail → fiche ; cartes qui survolent ; glisse de page + morph de pochette ; section Artistes ; aucun écran blanc. Si le verre des `GlassScaffold` sembleplat au-dessus du nouveau fond (sampling désactivé), revenir sur la décision : passer `background: LinerPageBackground(...)` aussi aux écrans qui n'en ont pas encore (`not_found`) — jamais remettre `LinerBackdrop`.

- [ ] **Step 4: Rapport final**

Rapport : commits (une ligne chacun), `flutter analyze`, compte de tests, chemin de l'exécutable. Aucun commit supplémentaire sans vert.
