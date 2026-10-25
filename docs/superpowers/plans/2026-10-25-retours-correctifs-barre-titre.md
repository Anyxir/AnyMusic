# Plan — Retours : mini-lecteur centré, glyphes, réordonnancement, barre de titre

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Livrer les 6 retours utilisateurs — glyphes de contrôle en références const, transport du mini-lecteur centré, timeline resserrée, visibilité des bascules (pastille + désactivé lisible), réordonnancement par poignée de glisser-déposer, barre de titre Windows personnalisée — jusqu'aux builds APK + Windows.

**Architecture:** Chaque correction est prouvée par un test d'abord (rouge → vert). Les icônes de contrôle migrent vers des constantes (`ControlIcons`) pour survivre au tree-shaker. La barre de titre passe par une couture `WindowOps` (défaut qui jette, surchargée dans `main()` sur Windows uniquement) pour rester testable sans plateforme.

**Tech Stack:** Flutter (Riverpod 3, go_router, liquid_glass_widgets, flutter_sficon), `window_manager` (nouvelle dépendance, auditée), tests widget + fakes, script fontTools de vérification des glyphes.

**Spec:** `docs/superpowers/specs/2026-10-25-retours-correctifs-barre-titre.md`

## Global Constraints

- TDD strict : chaque comportement a d'abord un test qui échoue (rouge prouvé), puis le vert.
- `flutter analyze` → `No issues found!` ; `flutter test` complet vert (base : 640 verts / 3 skips) ; `dart format .` avant chaque commit.
- Staging fichier par fichier (jamais `git add -A`) ; messages de commit en français **sans accent**.
- Aucune valeur de style hors `AnymusicTokens` ; cibles ≥ 44 px ; sémantique explicite (jamais la couleur seule) ; mise en page par **contrainte de largeur**, jamais par plateforme (unique exception : le gate `Platform.isWindows` du bootstrap, capacité fenêtre documentée).
- Rien réinstaller sur le téléphone sans le feu vert de l'utilisateur ; builds finaux demandés en fin de chantier.
- Branche : `refonte-liquid-glass`.

## Review Focus

1. **Tree-shaker des icônes** — toute icône ajoutée (poignée `sf_line_3_horizontal_decrease`, boutons `sf_minus`/`sf_square`/`sf_arrow_down_right_and_arrow_up_left`) référencée seulement en runtime disparaîtra du build Windows. Chaque tâche qui ajoute une icône l'ajoute via `ControlIcons` (const) ; la Tâche 6 prouve `0 manquant` sur les deux builds.
2. **Convention d'index de `SliverReorderableList.onReorder`** — `newIndex` est l'index d'insertion avant retrait (`to > from` ⇒ `to -= 1`). Un mapping inversé déplacerait le mauvais titre : la Tâche 4 teste un drag vers le bas **et** vers le haut sur le fake repository.
3. **Centrage à deux colonnes flex en layout large** — à 640 px exact (seuil), le transport (~288 px) ne doit pas entrer en collision avec les métadonnées ni déborder : test à 640, 800 et 1440 px avec absence de `RenderFlex overflow` + centre exact du bouton lecture.
4. **Bootstrap `window_manager`** — `ensureInitialized` avant `runApp`, plugin jamais touché hors Windows : test que `AnymusicApp` par défaut **ne monte pas** la barre de titre (tests existants déterministes quel que soit l'hôte).
5. **Doublons dans une playlist** — `ValueKey(song.id)` casserait si le même morceau est ajouté deux fois ; la clé d'item inclut la position (`'$position:${song.id}'`) et la Tâche 4 le prouve par un test avec doublon.

---

### Task 1: `ControlIcons` — glyphes de contrôle en contexte const (P1)

**Files:**
- Create: `lib/shared/icons/control_icons.dart`
- Modify: `lib/features/player/presentation/mini_player.dart` (appels `SFIcons.*` des boutons de contrôle)
- Modify: `lib/features/player/presentation/player_screen.dart` (idem)
- Test: `test/shared/icons/control_icons_test.dart`

**Interfaces:**
- Produces: `abstract final class ControlIcons` avec les champs `static const IconData` : `shuffle`, `repeatAll`, `repeatOne`, `volumeOn`, `volumeOff`, `play`, `pause`, `previous`, `next`. Les tâches suivantes (boutons de fenêtre, poignée) ajoutent leurs propres constats via ce fichier ou des const locaux — jamais un `SFIcons.*` dans un ternaire de `build()`.

- [ ] **Step 1: Écrire le test rouge**

```dart
test('glyphes de controle resolvent en contexte const', () {
  const IconData shuffle = ControlIcons.shuffle; // compilation = preuve const
  expect(shuffle, SFIcons.sf_shuffle);
  expect(ControlIcons.repeatAll, SFIcons.sf_repeat);
  expect(ControlIcons.repeatOne, SFIcons.sf_repeat_1);
  expect(ControlIcons.volumeOn, SFIcons.sf_speaker_wave_2_fill);
  expect(ControlIcons.volumeOff, SFIcons.sf_speaker_slash_fill);
  expect(ControlIcons.play, SFIcons.sf_play_fill);
  expect(ControlIcons.pause, SFIcons.sf_pause_fill);
  expect(ControlIcons.previous, SFIcons.sf_backward_fill);
  expect(ControlIcons.next, SFIcons.sf_forward_fill);
});
```

- [ ] **Step 2: Vérifier le rouge**

Run: `flutter test test/shared/icons/control_icons_test.dart`
Expected: échec de compilation — `ControlIcons` undefined.

- [ ] **Step 3: Implémenter `ControlIcons` et basculer les références**

Créer la classe (consts statiques, doc : le shaker Flutter ne détecte que le pool de constantes — constat 2026-10-25, muet + répétition 1 vides sur Windows). Remplacer dans `mini_player.dart` et `player_screen.dart` chaque `SFIcons.sf_*` de contrôle par `ControlIcons.*` (le reste des écrans — cœur, gear, etc. — n'est pas touché).

- [ ] **Step 4: Vérifier le vert + la suite**

Run: `flutter test test/shared/icons/control_icons_test.dart` puis `flutter analyze`
Expected: PASS puis `No issues found!` (les tests existants restent verts : `IconData` égal → mêmes `find.byIcon`).

- [ ] **Step 5: Commit**

```bash
git add lib/shared/icons/control_icons.dart lib/features/player/presentation/mini_player.dart lib/features/player/presentation/player_screen.dart test/shared/icons/control_icons_test.dart
git commit -m "fix: glyphes de controle en constantes pour survivre au tree-shaker"
```

---

### Task 2: Mini-lecteur — transport centré + timeline resserrée (P2 + P3)

**Files:**
- Modify: `lib/features/player/presentation/mini_player.dart` (`_MiniPlayerBar.build` large/étroit, `_ProgressSlider`)
- Test: `test/features/player/mini_player_test.dart` (ajouts + adaptation des tests de layout existants qui mesurent shuffle/seek)

**Interfaces:**
- Consomme: clés existantes `mini-player`, `mini-player-play-toggle`, `mini-player-shuffle`, `mini-player-mute`, `mini-player-position`, `mini-player-duration`, `mini-player-seek-zone`.
- Invariants: `MiniPlayer.barHeight(tokens, width)` **inchangée** (mêmes hauteurs de lignes) ; contrat de coquille préservé.

- [ ] **Step 1: Écrire les tests rouges (3 nouveaux)**

```dart
testWidgets('layout large : transport centre geometriquement', (t) async {
  // pump à 1000 px avec morceau en lecture
  final bar = t.getRect(find.byKey(const Key('mini-player')));
  final play = t.getRect(find.byKey(const Key('mini-player-play-toggle')));
  expect((play.center.dx - bar.center.dx).abs(), lessThan(1));
  final mute = t.getRect(find.byKey(const Key('mini-player-mute')));
  expect(mute.center.dx, greaterThan(play.center.dx)); // muet a droite
});

testWidgets('layout etroit : cluster transport+muet centre', (t) async {
  // pump à 360 px
  final bar = t.getRect(find.byKey(const Key('mini-player')));
  final shuffle = t.getRect(find.byKey(const Key('mini-player-shuffle')));
  final mute = t.getRect(find.byKey(const Key('mini-player-mute')));
  expect(((shuffle.left + mute.right) / 2 - bar.center.dx).abs(), lessThan(1));
});

testWidgets('timeline inseree de spaceLg des deux cotes', (t) async {
  // pump à 360 px, morceau avec duree connue
  final bar = t.getRect(find.byKey(const Key('mini-player')));
  final pos = t.getRect(find.byKey(const Key('mini-player-position')));
  final dur = t.getRect(find.byKey(const Key('mini-player-duration')));
  final tokens = /* lus via AnymusicTokens.of sur le contexte du mini */;
  expect(pos.left - bar.left, greaterThanOrEqualTo(tokens.spaceLg - 0.1));
  expect(bar.right - dur.right, greaterThanOrEqualTo(tokens.spaceLg - 0.1));
});
```

Adapter aussi les tests de layout existants (lignes ~650-780) qui placent le transport à droite en large : ils doivent désormais exiger le centrage.

- [ ] **Step 2: Vérifier le rouge**

Run: `flutter test test/features/player/mini_player_test.dart`
Expected: les 3 nouveaux tests échouent (transport actuellement à droite en large, timeline à fleur du bord).

- [ ] **Step 3: Implémenter la mise en page**

- Large (≥ 640 px) : `Row [ Expanded(métadonnées-existantes), controls, Expanded(Align(alignment: centerRight, child: mute)) ]` — deux colonnes flex 1 encadrent le transport → centre exact.
- Étroit : `SizedBox(height: _transportRowHeight, child: Row [ Expanded(Center(child: Row(mainAxisSize: min, children: [controls, SizedBox(spaceSm), mute]))) ])`.
- `_ProgressSlider` : envelopper la rangée `[position, Expanded(seek), duration]` d'un `Padding(padding: EdgeInsets.symmetric(horizontal: tokens.spaceLg))`.
- Mettre à jour la doc d'en-tête du fichier (2 branches : centrage exact, gouttière).

- [ ] **Step 4: Vérifier le vert + la suite complète**

Run: `flutter test test/features/player/mini_player_test.dart` puis `flutter test`
Expected: verts ; `barHeight` mesure inchangée (tests de mesure existants).

- [ ] **Step 5: Commit**

```bash
git add lib/features/player/presentation/mini_player.dart test/features/player/mini_player_test.dart
git commit -m "feat: transport du mini-lecteur centre et timeline resserree"
```

---

### Task 3: Visibilité des bascules — pastille active, désactivé lisible, contrat de toggle (P4)

**Files:**
- Modify: `lib/shared/widgets/icon_control_button.dart`
- Modify: `lib/features/player/presentation/mini_player.dart` (shuffle/répétition/muet : `toggle: true`)
- Modify: `lib/features/player/presentation/player_screen.dart` (shuffle/répétition : `toggle: true`)
- Test: `test/shared/widgets/icon_control_button_test.dart` (nouveau) + `test/features/player/mini_player_test.dart`

**Interfaces:**
- Produces: `IconControlButton({..., bool toggle = false})` — `toggle: true` ajoute sous l'icône une pastille or (`tokens.goldAccent`, côté `tokens.spaceXs`, toujours réservée en place) visible uniquement quand `active: true` ; canal **forme** (pas la couleur seule). `style` gagne `disabledColor: tokens.textSecondary` (bouton désactivé jamais fantôme). `previous`/`next` restent sans pastille.

- [ ] **Step 1: Écrire les tests rouges**

Dans `icon_control_button_test.dart` :
- « pastille d'etat actif » : `toggle: true, active: true` → clé `icon-control-active-dot` présente ; `active: false` → absente ; `toggle: false` → absente même actif.
- « desactivation lisible » : `onPressed: null` → l'`IconButton` rendu a `style.foregroundColor!.resolve(const {WidgetState.disabled}) == tokens.textSecondary` et l'icône reste trouvée.

Dans `mini_player_test.dart` (contrat shuffle, reprend le scénario utilisateur) :
- « shuffle : bascule trois fois sans jamais perdre l'icone » : tap → sémantique `Désactiver le mode aléatoire` + pastille ; tap → `Activer le mode aléatoire` + sans pastille **et icône toujours présente** ; tap → à nouveau actif.
- « muet et repetition exposent leur etat en pastille » : après activation, la clé `icon-control-active-dot` existe dans chaque bouton.

- [ ] **Step 2: Vérifier le rouge**

Run: `flutter test test/shared/widgets/icon_control_button_test.dart test/features/player/mini_player_test.dart`
Expected: échecs (pas de pastille, disabledColor fantôme).

- [ ] **Step 3: Implémenter**

`IconControlButton` : `toggle` + pastille (`Column(mainAxisSize: min, [Icon, SizedBox(height: tokens.spaceXs), SizedBox(width: tokens.spaceXs, height: tokens.spaceXs, child: active ? DecoratedBox(or) : null)])` — réservation de place stable, aucun décalage au toggle) ; `disabledColor: tokens.textSecondary` dans le style. Brancher `toggle: true` sur shuffle/répétition/muet (mini) et shuffle/répétition (lecteur complet).

- [ ] **Step 4: Vérifier le vert + la suite**

Run: `flutter test` complet
Expected: vert (aucun test existant n'exige l'absence de pastille).

- [ ] **Step 5: Commit**

```bash
git add lib/shared/widgets/icon_control_button.dart lib/features/player/presentation/mini_player.dart lib/features/player/presentation/player_screen.dart test/shared/widgets/icon_control_button_test.dart test/features/player/mini_player_test.dart
git commit -m "fix: etat actif des bascules visible en forme et desactivation lisible"
```

---

### Task 4: Réordonnancement par poignée de glisser-déposer (P5)

**Files:**
- Modify: `lib/features/playlists/presentation/playlist_detail_screen.dart` (`PlaylistSongTile`, liste en `SliverReorderableList`)
- Test: `test/features/playlists/playlists_ui_test.dart` (remplacement des deux sections réordonnancement, lignes ~699-880)

**Interfaces:**
- Consomme: `notifier.reorder(playlistId, from, to)` (inchangé), `SFIcons.sf_line_3_horizontal_decrease` (ajouté à `ControlIcons` comme `dragHandle` — const, Tâche 1).
- Produces: item `Row [ poignée, Expanded(SongTile), retirer ]`, clé d'item `ValueKey('$position:${song.id}')`, clé de poignée `song-drag-handle`, `onReorder` mappé (si `to > from` ⇒ `to -= 1`).

- [ ] **Step 1: Réécrire les tests (rouge)**

Remplacer les sections `song-up`/`song-down` :
- « une poignee par titre, sans fleches » : N titres → N clés `song-drag-handle`, sémantique `Déplacer {titre}`, taille ≥ 44 px ; `song-up`/`song-down` → `findsNothing` ; `song-remove` toujours présent ≥ 44 px.
- « drag vers le bas » : `tester.drag(handle premier titre, Offset(0, +400))` + `pumpAndSettle` → le fake repository a reçu `reorder(playlistId, 0, 1)`.
- « drag vers le haut » : drag du dernier handle en `Offset(0, -400)` → `reorder(playlistId, n-1, n-2)`.
- « playlist avec doublon » : même morceau ajouté deux fois → rendu sans exception de clé, drag fonctionne.

- [ ] **Step 2: Vérifier le rouge**

Run: `flutter test test/features/playlists/playlists_ui_test.dart`
Expected: échecs (clés absentes, flèches encore présentes).

- [ ] **Step 3: Implémenter**

- `ControlIcons.dragHandle = SFIcons.sf_line_3_horizontal_decrease` (const).
- `PlaylistSongTile` : supprimer la branche monter/descendre ; `Row(crossAxisAlignment: center, [ poignée, Expanded(SongTile), retirer ])` ; poignée = `ReorderableDragStartListener(index: position, child: Semantics(button: true, label: 'Déplacer ${song.title}', child: IconButton(key: Key('song-drag-handle'), tooltip: 'Glisser pour déplacer', style: _iconButtonTargetStyle, icon: SFIcon(ControlIcons.dragHandle))))` ; garder `song-remove`.
- Liste : extraire le bloc des titres du `SliverList.list` dans un `SliverPadding(sliver: SliverReorderableList(itemCount, onReorder, itemBuilder))` avec `key: ValueKey('$position:${song.id}')` ; `onReorder`: `final to = newTo > from ? newTo - 1 : newTo; notifier.reorder(playlistId, from, to);`.
- Mettre à jour la doc du fichier (monter/descendre → poignée).

- [ ] **Step 4: Vérifier le vert + la suite**

Run: `flutter test test/features/playlists/playlists_ui_test.dart` puis `flutter test`
Expected: verts ; `SliverReorderableList` exige des clés uniques — le test doublon le prouve.

- [ ] **Step 5: Commit**

```bash
git add lib/features/playlists/presentation/playlist_detail_screen.dart test/features/playlists/playlists_ui_test.dart lib/shared/icons/control_icons.dart
git commit -m "feat: reordonnancement des playlists par poignee de glisser-deposer"
```

---

### Task 5: Barre de titre Windows personnalisée (P6)

**Files:**
- Modify: `pubspec.yaml` + `pubspec.lock` (audit)
- Create: `lib/app/window/window_ops.dart`
- Create: `lib/app/window/window_title_bar.dart`
- Modify: `lib/main.dart` (gate Windows + init) et le fichier d'app (`AnymusicApp` : paramètre `withWindowTitleBar` + `MaterialApp.router(builder:)`)
- Test: `test/app/window_title_bar_test.dart` (nouveau)

**Interfaces:**
- Produces: `abstract interface class WindowOps { Future<void> minimize(); Future<void> toggleMaximize(); Future<void> close(); Future<void> startDragging(); bool get maximized; Stream<bool> get maximizedChanged; }` ; `class WindowManagerOps implements WindowOps` ; `final windowOpsProvider = Provider<WindowOps>((_) => throw UnimplementedError(...))` ; `class WindowTitleBar extends ConsumerWidget` (hauteur 44, verre, « AnyMusic » à gauche, boutons 44×44 : réduire `ControlIcons.windowMinimize`, agrandir `ControlIcons.windowMaximize`, restaurer `ControlIcons.windowRestore`, fermer `ControlIcons.windowClose`, pastille hover rouge `tokens.errorColor` sur fermer, sémantique+tooltip, `onPanStart → startDragging`, `onDoubleTap → toggleMaximize`, `MouseRegion(cursor: move)` sur la zone de titre).

- [ ] **Step 1: Audit dependency-hygiene + ajout**

Run: `dart pub add window_manager` puis `dart pub deps --style=compact` (inspecter l'arbre de `window_manager` : attendu `win32` en FFI pur). **Refus** si arbre contient réseau/télémétrie/crash-reporting → repli FFI maison (stop, remonter à l'utilisateur). Verdict écrit dans le message de commit.

- [ ] **Step 2: Écrire le test rouge (`FakeWindowOps` : `StreamController<bool>`, journal d'appels)**

- « titre et boutons presents » : `AnyMusic` + 4 boutons (réduire/agrandir-restaurer/fermer), chacun ≥ 44×44 avec sémantique.
- « reduire » : tap → `minimize()` journalisé.
- « agrandir puis restaurer » : tap agrandir → `toggleMaximize()` ; pousser `maximizedChanged(true)` → l'icône devient restaurer ; tap → `toggleMaximize()` à nouveau.
- « fermer » : tap → `close()`.
- « double-tap sur la barre » : `tester.tap(..., doubleTap: true)` sur le titre → `toggleMaximize()`.
- « glisser la barre » : `tester.drag` sur le titre → `startDragging()`.
- « aucune barre par defaut » : pump `AnymusicApp` sans flag → `find.byType(WindowTitleBar)` absent (tests existants préservés).

- [ ] **Step 3: Vérifier le rouge**

Run: `flutter test test/app/window_title_bar_test.dart`
Expected: échecs (types inexistants).

- [ ] **Step 4: Implémenter**

- `window_ops.dart` : interface + `WindowManagerOps` (délègue à `window_manager`, implémente `WindowListener`, tient `maximized` synchronisé via `onWindowMaximize`/`onWindowUnmaximize`) + provider défaut qui jette (couture de test).
- `window_title_bar.dart` : barre verre 44 px, `StreamBuilder` sur `maximizedChanged` pour l'icône agrandir/restaurer, boutons `InkWell`/`IconButton` style 44×44 tokens, zone titre `GestureDetector(onPanStart, onDoubleTap)` + `MouseRegion(move)`.
- `ControlIcons` : `windowMinimize` (`sf_minus`), `windowMaximize` (`sf_square`), `windowRestore` (`sf_arrow_down_right_and_arrow_up_left`), `windowClose` (`sf_xmark`) — const.
- `main()` : `if (Platform.isWindows)` → `ensureInitialized`, `WindowOptions(titleBarStyle: TitleBarStyle.hidden, title: 'AnyMusic', center: true)`, `waitUntilReadyToShow(..., runApp avec override provider + withWindowTitleBar: true)` ; sinon `runApp` inchangé. `AnymusicApp({this.withWindowTitleBar = false})` : `MaterialApp.router(builder: (context, child) => withWindowTitleBar ? Column(children: [WindowTitleBar(), Expanded(child: child!)]) : child!)`.

- [ ] **Step 5: Vérifier le vert + la suite complète**

Run: `flutter test test/app/window_title_bar_test.dart` puis `flutter test` puis `flutter analyze`
Expected: verts, `No issues found!` — les tests existants ne voient pas la barre (flag défaut false).

- [ ] **Step 6: Commit**

```bash
git add pubspec.yaml pubspec.lock lib/app/window/window_ops.dart lib/app/window/window_title_bar.dart lib/main.dart lib/shared/icons/control_icons.dart test/app/window_title_bar_test.dart <fichier app>
git commit -m "feat: barre de titre Windows personnalisee dans le DA (window_manager)"
```

---

### Task 6: Vérifications finales + builds (APK + Windows)

**Files:**
- Aucun commit attendu (artefacts de build non versionnés) ; script `%TEMP%\diff_icons.py` (fontTools) réutilisé.

- [ ] **Step 1: Galop complet**

Run: `dart format .` puis `flutter analyze` puis `flutter test`
Expected: format appliqué, `No issues found!`, suite verte (base 640/3 skips + nouveaux tests).

- [ ] **Step 2: Builds**

Run: `flutter build apk --release` puis `flutter build windows --release`
Expected: succès ; artefacts `build\app\outputs\flutter-apk\app-release.apk` et `build\windows\x64\runner\Release\anymusic.exe`.

- [ ] **Step 3: Preuve glyphes (les deux builds)**

Run: script fontTools — extraire `sficons.ttf` de chaque build, comparer codepoints des `SFIcons.*` référencés dans `lib/` + `ControlIcons` → **0 manquant** (attendu : plus aucun `sf_speaker_*`/`sf_repeat_1` absent ; ajouts de fenêtre et poignée présents).

- [ ] **Step 4: Rapport de livraison**

Tailles des artefacts, comptes de glyphes, arbre git propre, et **check-list manuelle** pour l'utilisateur : barre de titre (glisser/double-clic/min/max/fermer/snap), clics shuffle répétés (bug « case vide » — observation live), poignée de réordonnancement à la souris, timeline et centrage.
