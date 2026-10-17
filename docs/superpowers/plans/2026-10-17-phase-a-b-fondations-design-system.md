# AnyMusic — Phase A + B : Fondations et Design System — Plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Créer le projet Flutter Windows+Android, les fondations typées (Result/Failure, domaine, contrats) et le design system Liquid Glass sombre/doré avec navigation shell — application lançable, testée, sans aucune fonctionnalité factice.

**Architecture:** Couche `domain/` pure (aucune dépendance HTTP/Drift/Flutter) consommée par des écrans Riverpod, avec `data/` branché plus tard (Plan 2) ; thème porté par un `ThemeExtension` unique ; navigation GoRouter à branches préservées avec mini-lecteur prévu dans le shell.

**Tech Stack:** Flutter 3.47.6 (Dart 3.13.5), flutter_riverpod 3.4.3, go_router 18.1.0, drift 2.35.2 + drift_flutter 0.3.1, http 1.6.0, flutter_test (integré), `MockClient` de `package:http/testing` (aucune lib de mock ajoutée).

**Spec:** `docs/superpowers/specs/2026-10-17-anymusic-design.md` — le plan argumente de la spec ; l'exécutant lit les deux. Audit de référence : `docs/LISTENFREE_AUDIT.md`.

**Portée de CE plan :** Phase A (fondations) + Phase B (design system, navigation, composants partagés). NON couverts ici, reportés aux plans suivants : client réseau/DTO (Plan 2 = Phase C, avec la preuve de lecture MP4/AAC), base Drift/favoris/playlists/historique (Plan 3 = Phase D), lecteur audio (Plan 2, après sa preuve), paramètres complets (Plan 3).

## Global Constraints

- Lecture seule réseau : aucune méthode d'écriture HTTP, aucune écriture distante, aucun téléchargement permanent (spec C1).
- Timeout par tentative : **8 s** ; une seule séquence de repli de bases ; attente `1 s × (n+1)` uniquement sur 429 ; jamais de boucle après échec (spec C2, §6.1).
- `lib/domain/` : **aucun import** `package:http`, Drift, ni Flutter (spec §4.2).
- **Aucune compilation de distribution** (APK/EXE/`build` release) sans accord explicite (spec C7). Autorisés : `flutter analyze`, `flutter test`, `flutter run` local.
- Couleurs/valeurs brutes **uniquement** dans `lib/core/theme/` (spec §9).
- Cibles tactiles/souris **≥ 44 px** ; contraste texte **≥ 4,5:1** ; erreur **distincte de l'or** (spec §9).
- `MediaQuery.of` interdit pour sizing/padding : utiliser `sizeOf`/`paddingOf`/`viewInsetsOf` (rebuilds minimaux).
- Reduced motion : toute animation doit se réduire à **0 ms** sous `disableAnimations` (spec §9).
- Aucun bouton essentiel factice : les écrans de ce plan n'affichent que de vrais états vides d'information, sans commande de lecture inventée.
- Dépendances : caret ranges, `pubspec.lock` commité, aucune dépendance sans nécessité démontrée (aucune nouvelle hors celles listées ci-dessus).
- Chaque tâche : test échouant → implémentation → test qui passe → commit.

## Review Focus

Cinq classes d'entrée/échecs que la spec implique et qu'aucun test de tâche n'exercerait spontanément :

1. **Route inconnue / deep-link mort** → attendu : page 404 lisible avec retour vers l'accueil. Test : `test/app/router_test.dart` — `router.configuration` résolu pour `/route-inconnue` affiche `Page not found` et un bouton qui ramène à `/` (Task 6).
2. **Largeur 360 px avec texte long** → attendu : aucun overflow, pas d'ellipsis tronquant un titre de morceau. Test : `test/app/responsive_test.dart` — golden-free assertions `tester.takeException() == null` + `find.text` entier visible à 360/800/1440 px (Task 7).
3. **État d'erreur sans réseau avec bouton Réessayer inactif/actif** → attendu : message non vide + callback réellement invoqué au tap. Test : `test/shared/widgets/state_view_test.dart` — `onRetry` appelé une fois (Task 5).
4. **Couleur d'erreur confondue avec l'or ou contraste faible** → attendu : `errorColor != goldAccent` et ratio ≥ 4,5:1 sur `backgroundDeep`. Test : `test/core/theme/theme_test.dart` — calcul WCAG du ratio (Task 4).
5. **Éléments non accessibles au lecteur d'écran** → attendu : `Semantics(button/label)` sur chaque cible, taille ≥ 44 px. Test : `test/shared/widgets/state_view_test.dart` + `test/app/router_test.dart` — `SemanticsHandle` et assertions de taille (Task 5, 6).
6. **Dérive de la couche `domain/`** (import `http`/Drift/Flutter ou déclaration d'écriture distante) → attendu : refus immédiat par la suite de tests. Tests : `test/architecture/domain_is_pure_test.dart` (détection prouvée par violation temporaire, Task 8) + test de contrat `music_catalog_repository` refusant `post|put|delete|patch` (Task 3).

---

### Task 1: Création du projet Flutter (Windows + Android)

**Files:**
- Create: `pubspec.yaml`, `analysis_options.yaml`, `lib/main.dart`, `android/**`, `windows/**` (générés)
- Modify: `.gitignore` (fusionner nos règles si flutter create l'écrase)

**Interfaces:**
- Produces: application « vide » lançable, `flutter analyze` sans erreur — socle des tasks suivantes.

- [ ] **Step 1: Vérifier l'environnement réel (aucune version supposée)**

Run: `flutter --version` puis `dart --version`
Expected : à **enregistrer tel quel** dans le rapport de phase (mesure du 2026-10-17 : Flutter 3.47.6 stable / Dart 3.13.5). Si la version diffère de cette mesure, **s'arrêter** et le signaler avant toute création — ne pas prétendre avoir validé une version non observée.

- [ ] **Step 2: Protéger le dépôt avant toute génération**

Run: `git status --porcelain` puis `Get-ChildItem -Force -Recurse -File | Select FullName,Length`
Expected : `git status` **propre** (tout est commité) et la liste des fichiers connus = `.gitignore`, `logo.png`, `docs/**`. **Aucun fichier ne doit être supprimé ni remplacé** ; si `flutter create` modifie un fichier existant (`logo.png`, `.gitignore`, `docs/`), restaurer/merger au lieu d'écraser.

- [ ] **Step 3: Générer le squelette**

Run: `flutter create --project-name anymusic --org com.anymusic --platforms=android,windows .`
Expected: création de `pubspec.yaml`, `android/`, `windows/`, `lib/main.dart`, `analysis_options.yaml` ; **aucun fichier de `docs/` ni `logo.png` modifié** (revérifié par `git status --porcelain` juste après).

- [ ] **Step 4: Vérifier que `.gitignore` contient encore nos règles**

Run: `Select-String -Path .gitignore -Pattern "secrets.json", "*.apk", "*.exe"`
Expected: 3 occurrences ; sinon ré-ajouter les blocs `# Secrets` et livrables de compilation (sans écraser les règles ajoutées par flutter create).

- [ ] **Step 5: Ajouter les dépendances de la spec et résoudre**

Run: `flutter pub add flutter_riverpod go_router drift drift_flutter http`
Expected: résolution réussie (aucun conflit de contrainte) ; `pubspec.lock` créé.

- [ ] **Step 6: Vérifier les versions réellement résolues**

Run: `Select-String -Path pubspec.lock -Pattern "^  (flutter_riverpod|go_router|drift|drift_flutter|http):" -Context 0,2`
Expected : chaque paquet présent avec sa version résolue (mesure du 2026-10-17 attendue : `flutter_riverpod 3.4.3`, `go_router 18.1.0`, `drift 2.35.2`, `drift_flutter 0.3.1`, `http 1.6.0`) ; **si une version diffère, la noter telle quelle** — seule la valeur du lock fait foi.

- [ ] **Step 7: Vérifier l'analyse**

Run: `flutter analyze`
Expected: `No issues found!`

- [ ] **Step 8: Commit**

```powershell
git add -A; git commit -m "chore: squelette Flutter windows+android et dépendances de base"
```

---

### Task 2: `Result<T, F>` et taxonomie de `Failure`

**Files:**
- Create: `lib/core/errors/result.dart`
- Create: `lib/core/errors/failures.dart`
- Test: `test/core/errors/result_test.dart`

**Interfaces:**
- Produces (utilisé par toutes les tasks suivantes):
  - `sealed class Result<T, F>` ; `final class Ok<T, F>(T value)` ; `final class Err<T, F>(F failure)` ; extension `ResultX.when<R>({required R Function(T) ok, required R Function(F) err})`.
  - `sealed class Failure { String get code; }` + `NoConnectionFailure`, `TimeoutFailure`, `HttpFailure(int status)`, `InvalidJsonFailure`, `IncompleteDataFailure`, `RateLimitedFailure(Duration retryAfter)`, `SearchCancelledFailure`, `StreamFailure(StreamFailureReason reason)`, `PlaybackFailure(PlaybackFailureReason reason)`, `NotFoundFailure(String id)`.
  - `enum StreamFailureReason { expired, missing, unsupportedCodec, network }` ; `enum PlaybackFailureReason { decode, interruption, unknown }`.
  - Codes stables littéraux : `"no_connection"`, `"timeout"`, `"http_###"` (`http_404`), `"invalid_json"`, `"incomplete_data"`, `"rate_limited"`, `"search_cancelled"`, `"stream_expired"`, `"stream_missing"`, `"codec_unsupported"`, `"stream_network"`, `"playback_decode"`, `"playback_interrupted"`, `"playback_unknown"`, `"not_found"`.

- [ ] **Step 1: Écrire le test échouant**

```dart
test('Err expose le failure et when est exhaustif', () {
  const Result<int, Failure> r = Err<int, Failure>(HttpFailure(404));
  expect(r.when(ok: (v) => 'ok', err: (f) => f.code), 'http_404');
});
test('Ok transporte la valeur', () {
  const Result<int, Failure> r = Ok<int, Failure>(7);
  expect(r.when(ok: (v) => v, err: (_) => -1), 7);
});
test('les codes sont stables', () {
  expect(const NoConnectionFailure().code, 'no_connection');
  expect(const RateLimitedFailure(Duration(minutes: 5)).code, 'rate_limited');
  expect(const StreamFailure(StreamFailureReason.expired).code, 'stream_expired');
  expect(const PlaybackFailure(PlaybackFailureReason.decode).code, 'playback_decode');
});
```

- [ ] **Step 2: Lancer le test — attendu FAIL**

Run: `flutter test test/core/errors/result_test.dart`
Expected: FAIL (`Error: Method not found: 'Result'`)

- [ ] **Step 3: Implémenter `result.dart` et `failures.dart`**

Signatures exactes ci-dessus ; les `Failure` sont `const` immuables avec `==`/`hashCode` générés à la main sur les champs.

- [ ] **Step 4: Lancer le test — attendu PASS**

Run: `flutter test test/core/errors/result_test.dart`
Expected: `+N: All tests passed!`

- [ ] **Step 5: Commit** `git add lib/core/errors test/core/errors; git commit -m "feat(core): Result<T,F> et failures typées"`

---

### Task 3: Modèles de domaine `Song` / `MediaStream` + contrats de repositories

**Files:**
- Create: `lib/domain/models/song.dart`
- Create: `lib/domain/repositories/music_catalog_repository.dart`
- Create: `lib/domain/repositories/library_repository.dart`
- Create: `lib/domain/repositories/stream_resolver.dart`
- Test: `test/domain/models/song_test.dart`

**Interfaces:**
- Produces (consommé par Plan 2 et les features):
  - `class Song { final String id; final String title; final List<String> artists; final String? albumName; final int? durationSeconds; final String? coverUrl; bool get hasPlayableStream; }` — constructeur **const**, `==`/`hashCode` sur tous les champs, `hasPlayableStream == true` **uniquement** si un flux a été résolu et rattaché (champ `resolvedStream` nullable).
  - `class MediaStream { final String url; final String qualityLabel; final int? bitrateKbps; final String container; }` — `container` attendu `"mp4"` (audit §4).
  - `abstract interface class MusicCatalogRepository` — **6 opérations de lecture** alignées sur la spec §5.1, implémentations réseau reportées au Plan 2 :

```dart
abstract interface class MusicCatalogRepository {
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0});
  Future<Result<Song, Failure>> song(String id);
  Future<Result<List<Song>, Failure>> suggestions(String id, {int limit = 10});
  Future<Result<ArtistDetail, Failure>> artist(String id);
  Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0});
  Future<Result<AlbumDetail, Failure>> album(String id);
}
```

  - `class SearchPage { final List<Song> songs; final int total; final int page; }`
  - `class ArtistDetail { final String id; final String name; final String? bio; final String? imageUrl; final List<Song> topSongs; }`
  - `class AlbumDetail { final String id; final String title; final String? artistName; final String? coverUrl; final List<Song> songs; }`
  - `abstract interface class StreamResolver { Future<Result<MediaStream, Failure>> resolve(Song song); }`
  - `abstract interface class LibraryRepository` : méthodes `watchFavorites()`, `toggleFavorite(Song)`, `watchPlaylists()`, `history()` — **aucune** méthode réseau.

- [ ] **Step 1: Test échouant** (le fichier importe `dart:io`, `flutter_test` et les contrats du domaine)

```dart
test('Song sans flux résolu ne propose pas de lecture', () {
  const s = Song(id: 'WQhKX4KX', title: 'Skyfall', artists: ['Adele'], resolvedStream: null);
  expect(s.hasPlayableStream, isFalse);
});
test('Song avec flux résolu propose la lecture', () {
  const s = Song(id: 'WQhKX4KX', title: 'Skyfall', artists: ['Adele'],
      resolvedStream: MediaStream(url: 'https://aac.saavncdn.com/x_320.mp4', qualityLabel: '320kbps', bitrateKbps: 320, container: 'mp4'));
  expect(s.hasPlayableStream, isTrue);
  expect(s.resolvedStream!.container, 'mp4');
});
test('égalité de valeur et champs absents tolérés', () {
  expect(const Song(id: 'a', title: 't', artists: [], resolvedStream: null),
      const Song(id: 'a', title: 't', artists: [], resolvedStream: null));
  expect(const Song(id: 'a', title: 't', artists: [], albumName: null, resolvedStream: null).albumName, isNull);
});
// Contrat complet : cette classe doit compiler — toute divergence de signature casse le test.
class _FakeCatalog implements MusicCatalogRepository {
  @override Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) async => throw UnimplementedError();
  @override Future<Result<Song, Failure>> song(String id) async => throw UnimplementedError();
  @override Future<Result<List<Song>, Failure>> suggestions(String id, {int limit = 10}) async => throw UnimplementedError();
  @override Future<Result<ArtistDetail, Failure>> artist(String id) async => throw UnimplementedError();
  @override Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0}) async => throw UnimplementedError();
  @override Future<Result<AlbumDetail, Failure>> album(String id) async => throw UnimplementedError();
}
test('contrat: les 6 opérations existent et aucune écriture réseau n\'est déclarée', () {
  expect(_FakeCatalog(), isA<MusicCatalogRepository>());
  final src = File('lib/domain/repositories/music_catalog_repository.dart').readAsStringSync();
  for (final op in ['search', 'song', 'suggestions', 'artist', 'artistSongs', 'album']) {
    expect(src, contains(op), reason: 'opération manquante: $op');
  }
  expect(RegExp(r'\b(post|put|delete|patch)\b', caseSensitive: false).hasMatch(src), isFalse,
      reason: 'écriture distante interdite (spec C1)');
});
```

- [ ] **Step 2:** Run `flutter test test/domain/models/song_test.dart` → attendu FAIL.
- [ ] **Step 3:** Implémenter `song.dart` + les 3 fichiers de contrats (interfaces pures, sans corps réseau).
- [ ] **Step 4:** Run `flutter test test/domain/models/song_test.dart` → attendu PASS.
- [ ] **Step 5: Commit** `git commit -m "feat(domain): modèles Song/MediaStream et contrats de repositories"`

---

### Task 4: Design system — tokens, `ThemeExtension`, `ThemeData`

**Files:**
- Create: `lib/core/theme/app_colors.dart` (primitifs)
- Create: `lib/core/theme/app_tokens.dart` (`AnymusicTokens extends ThemeExtension<AnymusicTokens>`)
- Create: `lib/core/theme/anymusic_theme.dart` (`ThemeData buildAnymusicTheme(AnymusicAppearance appearance)`, `enum AnymusicAppearance { standard, oled }`)
- Test: `test/core/theme/theme_test.dart`

**Interfaces:**
- Produces: `AnymusicTokens.of(context)` (assertion si absent), `buildAnymusicTheme` utilisé par `main.dart` (Task 6). Champs du token : `backgroundDeep`, `surfaceGlass`, `surfaceSmoked`, `goldAccent`, `champagneAccent`, `textPrimary`, `textSecondary`, `errorColor`, `hairlineBorder`, `blurSigma`, `radiusSm/Md/Lg`, `spaceXs…Xl`, `durationFast` (150 ms), `durationBase` (250 ms).
- Valeurs figées par la spec : fonds `#000000`/charbon, or doux, champagne, blanc cassé, gris clair, erreur rouge accessible **≠ or** ; `appearance == oled` → `backgroundDeep = #000000`, `standard` → charbon.

- [ ] **Step 1: Test échouant**

```dart
test('l\'erreur est distincte de l\'or et contraste >= 4.5:1 sur le fond', () {
  final t = buildAnymusicTheme(AnymusicAppearance.standard);
  final tok = t.extension<AnymusicTokens>()!;
  expect(tok.errorColor, isNot(tok.goldAccent));
  expect(_contrast(tok.errorColor, tok.backgroundDeep), greaterThanOrEqualTo(4.5));
  expect(_contrast(tok.textPrimary, tok.backgroundDeep), greaterThanOrEqualTo(4.5));
});
test('mode oled: fond noir pur, standard: charbon', () {
  expect(buildAnymusicTheme(AnymusicAppearance.oled).extension<AnymusicTokens>()!.backgroundDeep,
      const Color(0xFF000000));
  expect(buildAnymusicTheme(AnymusicAppearance.standard).extension<AnymusicTokens>()!.backgroundDeep,
      isNot(const Color(0xFF000000)));
});
test('durées d\'animation bornées et matière accessible', () {
  final tok = buildAnymusicTheme(AnymusicAppearance.standard).extension<AnymusicTokens>()!;
  expect(tok.durationFast, const Duration(milliseconds: 150));
  expect(tok.durationBase, const Duration(milliseconds: 250));
  expect(tok.blurSigma, lessThanOrEqualTo(12)); // blur borné, jamais plein écran
});
```

(`_contrast` = helper WCAG écrit dans le test : `(L1+0.05)/(L2+0.05)` avec luminance sRGB.)

- [ ] **Step 2:** Run `flutter test test/core/theme/theme_test.dart` → FAIL.
- [ ] **Step 3:** Implémenter les 3 fichiers de thème (toutes les valeurs brutes ici, **aucune ailleurs**).
- [ ] **Step 4:** Run le test → PASS.
- [ ] **Step 5: Commit** `git commit -m "feat(theme): tokens Liquid Glass sombre/doré et ThemeExtension"`

---

### Task 5: Composants partagés — `GlassSurface` et `StateView`

**Files:**
- Create: `lib/shared/widgets/glass_surface.dart`
- Create: `lib/shared/widgets/state_view.dart` — `StateView.loading({String? label})`, `StateView.empty({required String title, String? message, VoidCallback? action, String? actionLabel})`, `StateView.error({required String message, VoidCallback? onRetry})`
- Test: `test/shared/widgets/state_view_test.dart`

**Interfaces:**
- Produces: composants réutilisés par tous les écrans (Plan 2/3) ; `StateView.error(message:, onRetry:)` = seule porte des messages d'erreur réseau côté UI.

- [ ] **Step 1: Test échouant**

```dart
testWidgets('error: message non vide, onRetry invoqué une seule fois, cible >= 44px', (t) async {
  var calls = 0;
  await t.pumpWidget(app(StateView.error(message: 'No connection', onRetry: () => calls++)));
  expect(find.text('No connection'), findsOneWidget);
  final btn = find.byType(ElevatedButton);
  final size = t.getSize(btn);
  expect(size.height, greaterThanOrEqualTo(44));
  await t.tap(btn); expect(calls, 1);
  // sémantique
  expect(t.getSemantics(btn), isNotNull);
});
testWidgets('empty: titre visible, action absente si non fournie', (t) async {
  await t.pumpWidget(app(StateView.empty(title: 'No favorites yet')));
  expect(find.text('No favorites yet'), findsOneWidget);
  expect(find.byType(ElevatedButton), findsNothing);
});
testWidgets('empty avec action: bouton >= 44 px et un seul tap attendu', (t) async {
  var taps = 0;
  await t.pumpWidget(app(StateView.empty(title: 'Empty', action: () => taps++, actionLabel: 'Refresh')));
  await t.tap(find.byType(ElevatedButton));
  expect(taps, 1);
  expect(t.getSize(find.byType(ElevatedButton)).height, greaterThanOrEqualTo(44));
});
testWidgets('loading: indicateur animé par défaut, anneau statique si disableAnimations', (t) async {
  await t.pumpWidget(app(const StateView.loading(label: 'Loading…')));
  expect(find.byType(CircularProgressIndicator), findsOneWidget);
  expect(find.text('Loading…'), findsOneWidget);

  await t.pumpWidget(app(MediaQuery(
      data: const MediaQueryData(disableAnimations: true),
      child: const Directionality(
          textDirection: TextDirection.ltr, child: StateView.loading(label: 'Loading…')))));
  expect(find.byType(CircularProgressIndicator), findsNothing); // aucune animation sous reduced-motion
  expect(find.byKey(const Key('static-loading-indicator')), findsOneWidget);
});
testWidgets('GlassSurface: clip + bordure hairline, sans blur plein écran', (t) async { /* ... */ });
```

- [ ] **Step 2:** Run `flutter test test/shared/widgets/state_view_test.dart` → FAIL.
- [ ] **Step 3:** Implémenter (Semantics sur chaque cible, `durationFast` sous `disableAnimations` → 0 ms).
- [ ] **Step 4:** Run → PASS.
- [ ] **Step 5: Commit** `git commit -m "feat(shared): GlassSurface et StateView (chargement/vide/erreur)"`

---

### Task 6: Navigation shell GoRouter (4 branches + 404 + mini-lecteur)

**Files:**
- Create: `lib/app/router.dart` (`AnymusicRouter.create()`)
- Create: `lib/app/shell/app_shell.dart`
- Create: `lib/features/home/presentation/home_screen.dart`, `.../search/presentation/search_screen.dart`, `.../library/presentation/library_screen.dart`, `.../settings/presentation/settings_screen.dart` (état vide réel : `StateView.empty` avec texte d'information honnête, ex. « La recherche arrive dans la prochaine étape » est **interdit** — utiliser des états vides neutres type « Aucun élément pour l'instant » sans promesse ni bouton factice)
- Create: `lib/main.dart` (ProviderScope + MaterialApp.router + thème)
- Test: `test/app/router_test.dart`

**Interfaces:**
- Produces: `AnymusicRouter.create()` ; routes nommées `home`, `search`, `library`, `settings` ; chemin mini-lecteur réservé dans `AppShell` (`bottomSlot`) que le lecteur remplira en Phase D — **vide aujourd'hui, sans faux contrôles**.

- [ ] **Step 1: Test échouant**

```dart
testWidgets('navigation entre les 4 branches conserve la branche', (t) async {
  await t.pumpWidget(app());
  expect(find.byType(HomeScreen), findsOneWidget);
  await t.tap(find.byKey(const Key('nav-library'))); await t.pumpAndSettle();
  expect(find.byType(LibraryScreen), findsOneWidget);
  await t.tap(find.byKey(const Key('nav-home'))); await t.pumpAndSettle();
  expect(find.byType(HomeScreen), findsOneWidget); // retour possible, branche conservée
});
testWidgets('route inconnue -> 404 lisible + retour accueil', (t) async {
  await t.pumpWidget(appAt('/route-inconnue'));
  expect(find.text('Page not found'), findsOneWidget);
  await t.tap(find.byKey(const Key('back-home'))); await t.pumpAndSettle();
  expect(find.byType(HomeScreen), findsOneWidget);
});
testWidgets('les 4 cibles de navigation font >= 44 px et portent une Semantics', (t) async {
  await t.pumpWidget(app());
  for (final k in ['nav-home', 'nav-search', 'nav-library', 'nav-settings']) {
    final f = find.byKey(Key(k));
    expect(t.getSize(f).height, greaterThanOrEqualTo(44), reason: k);
    expect(t.getSemantics(f), isNotNull, reason: k);
  }
});
```

- [ ] **Step 2:** Run `flutter test test/app/router_test.dart` → FAIL.
- [ ] **Step 3:** Implémenter `StatefulShellRoute.indexedStack` + écrans + `errorBuilder`.
- [ ] **Step 4:** Run → PASS ; `flutter analyze` → `No issues found!`
- [ ] **Step 5: Commit** `git commit -m "feat(app): shell de navigation GoRouter et écrans de base"`

---

### Task 7: Adaptation Windows/Android (largeurs, SafeArea, clavier)

**Files:**
- Test: `test/app/responsive_test.dart`
- Modify: `lib/app/shell/app_shell.dart` (nav : `NavigationBar` < 600 px, `NavigationRail` ≥ 600 px — décision par **largeur disponible**, jamais par plateforme)

**Interfaces:**
- Produces: comportement responsive vérifié ; `AppShell` lit `MediaQuery.sizeOf/paddingOf/viewInsetsOf`.

- [ ] **Step 1: Test échouant**

```dart
testWidgets('360 px: NavigationBar, aucun overflow', (t) async {
  await t.pumpWidget(appAtSize('/', const Size(360, 740)));
  expect(find.byType(NavigationBar), findsOneWidget);
  expect(t.takeException(), isNull);
});
testWidgets('800 px: NavigationRail', (t) async {
  await t.pumpWidget(appAtSize('/', const Size(800, 900)));
  expect(find.byType(NavigationRail), findsOneWidget);
  expect(find.byType(NavigationBar), findsNothing);
  expect(t.takeException(), isNull);
});
testWidgets('clavier ouvert: le contenu est poussé au-dessus du clavier', (t) async {
  await t.pumpWidget(appAtSize('/', const Size(400, 800),
      viewInsets: const EdgeInsets.only(bottom: 300)));
  expect(t.takeException(), isNull);
  expect(t.getBottomPadding(find.byKey(const Key('shell-content'))), 300); // lit viewInsetsOf
});
```

- [ ] **Step 2:** FAIL → **Step 3:** implémenter par `LayoutBuilder` + `MediaQuery.*Of` → **Step 4:** PASS.

- [ ] **Step 5: Commit** `git commit -m "feat(app): adaptation par contraintes de taille (barre/rail)"`

---

### Task 8: Garde d'architecture (imports interdits dans `domain/`)

**Files:**
- Test: `test/architecture/domain_is_pure_test.dart`

- [ ] **Step 1: Test échouant** — échouera si un import interdit apparaît ; passerait aujourd'hui, donc on écrit **d'abord** une violation temporaire pour prouver qu'il détecte (Step 2), puis on la retire.

```dart
test('aucun fichier de lib/domain/ n\'importe http, drift ou flutter', () {
  final files = Directory('lib/domain').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
  expect(files, isNotEmpty);
  for (final f in files) {
    final src = f.readAsStringSync();
    expect(src.contains("package:http/"), isFalse, reason: f.path);
    expect(src.contains('package:drift/'), isFalse, reason: f.path);
    expect(src.contains('package:flutter/'), isFalse, reason: f.path);
  }
});
```

- [ ] **Step 2:** Ajouter temporairement `import 'package:http/http.dart';` à `lib/domain/models/song.dart` → Run → attendu **FAIL** (preuve de détection) → retirer l'import.
- [ ] **Step 3:** Run → PASS.
- [ ] **Step 4: Commit** `git commit -m "test(architecture): garde d'import de la couche domaine"`

---

### Task 9: Documentation de l'architecture et README (mention légale)

**Files:**
- Create: `docs/ARCHITECTURE.md` (schéma en couches, DAG, conventions, ordre des phases)
- Create: `README.md` (objectif, état réel, **mention : source ListenFree/JioSaavn non officielle, aucune autorisation de redistribution établie, usage personnel, distribution suspendue**, commandes, aucun livrable compilé sans accord)

- [ ] **Step 1:** Écrire les deux documents (aucun TODO/TBD).
- [ ] **Step 2:** Vérifier `Select-String README.md -Pattern "aucune autorisation"` → occurrence présente.
- [ ] **Step 3: Commit** `git commit -m "docs: architecture et README avec mention légale"`.

---

### Task 10: Vérification finale de fin de plan

**Files:** aucun fichier produit — exécutions réelles uniquement.

- [ ] **Step 1: Analyse statique**

Run: `flutter analyze`
Expected: `No issues found!` — en cas d'erreur, corriger puis relancer jusqu'à ce que la sortie soit propre.

- [ ] **Step 2: Suite de tests complète**

Run: `flutter test`
Expected: `All tests passed!` (sortie complète à conserver dans le rapport : nombre de tests).

- [ ] **Step 3: Re-vérifier le périmètre**

Run: `git log --oneline` + `Select-String -Path pubspec.yaml -Pattern "just_audio|media_kit"`
Expected : aucun commit ni dépendance liés au lecteur/audio/réseau — les 5 dépendances de la Task 1 seulement. **Aucun `flutter build`** n'est exécuté (interdit sans accord).

- [ ] **Step 4: Rapport** — consigner commandes et sorties exactes ; aucun test n'est déclaré réussi sans sa sortie.

---

## Couverture de la spec par ce plan

| Section spec | Task |
|---|---|
| §4.1/4.2 structure + DAG | 1, 8 |
| §5 modèles + `hasPlayableStream` + contrats (6 opérations, lecture seule) | 3 |
| §5.1 `Result`/`Failure` | 2 |
| §6.1 (bases, timeout, annulation) | **Plan 2** (non couvert ici) |
| §7 local Drift | **Plan 3** (non couvert ici) |
| §8 lecteur + preuves C4 | **Plan 2** (porte : preuve MP4/AAC) |
| §9 design system | 4, 5, 7 |
| §4.4 navigation | 6 |
| §10 tests (widget, architecture) | 4, 5, 6, 7, 8 |
| §11 mentions légales | 9 |
| §12 critères de terminé | évalués en fin de plan (analyze + tests + rapport) |
