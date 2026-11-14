# Plan : remplacement des icônes SF Symbols par MingCute + Solar

- **Date :** 2026-11-12
- **Spec :** `docs/superpowers/specs/2026-11-12-icone-mingcute-solar-design.md` (approuvée)
- **Commanditaire :** utilisateur (« oui remplacer toutes les icônes »)
- **Baseline :** `flutter test` = 795 passed / 3 skips ; `flutter analyze` = No issues.

## Ce que tu construis

Remplace les 66 sites `SFIcon(SFIcons.*)` de `lib/` par un widget unique
`AppIcon(IconData)` alimenté par **MingCute** (`flutter_mingcute` 2.9.72) et
**Solar** (`solar_icons` 0.2.0), **sauf la barre de titre Windows** (règle D9 :
`lib/app/window/window_title_bar.dart` reçoit zéro diff). La garde-source passe
de « tout en SFIcon » à « tout en AppIcon, SFIcon fenêtre only », et une garde
statique prouve que chaque `AppIcon` référence un `IconData` de pool const
(tree-shaking Windows, incident du 25/10).

## Outils et contraintes

- TDD : test d'abord (rouge → vert) sur chaque tâche déclarative.
- PowerShell 5.1 : **jamais de `&&`**, une commande par ligne ; code 1 du
  bruit stderr natif ignoré si la sortie est propre.
- Chaque tâche se termine par : `dart format .` → `flutter analyze` →
  `flutter test` (complet) → commit. **Aucun commit cassé.**
- Commits en français sans accent, style du dépôt : `type : description`.
- 16 Go RAM : pas d'émulateur + Gradle simultanés (ce plan n'utilise pas
  d'émulateur ; le build APK final est séquentiel).
- **D9 :** ne pas modifier `lib/app/window/window_title_bar.dart` ni les
  constantes `ControlIcons.window*`.

## Vérifications préalables faites à l'écriture du plan

- Dart 3.13.5 / Flutter 3.47.6 sur la machine → `flutter_mingcute` 3.x est
  **incompatible** (exige sdk ^3.13.7 + flutter ≥3.47.8) : pin **2.9.72**
  (sdk ≥3.8.0 <4.0.0, flutter ≥3.24.0). `solar_icons` 0.2.0 compatible
  (sdk ≥3.0.0 <4.0.0, flutter ≥3.41.0).
- Les deux packages exposent `static const IconData` avec `fontFamily` +
  `fontPackage` renseignés (arbre shakeable, même mécanisme que `flutter_sficon`).
- Chaque identifiant du mapping ci-dessous a été cherché et **trouvé** dans la
  source du package (cache pub) avant d'écrire ce plan.
- Aucun `IconData(` ni `Icon(` dans `lib/` aujourd'hui ; aucun test ne cible
  les icônes de navigation.

## Mapping SF → MingCute/Solar (source de vérité de la migration)

| SF Symbol | Famille | Nouvel identifiant |
|---|---|---|
| `sf_shuffle` | Solar Outline | `SolarIconsOutline.shuffle` |
| `sf_repeat` | Solar Outline | `SolarIconsOutline.repeat` |
| `sf_repeat_1` | Solar Outline | `SolarIconsOutline.repeatOne` |
| `sf_speaker_wave_2_fill` | Solar Bold | `SolarIconsBold.volume` |
| `sf_speaker_slash_fill` | Solar Bold | `SolarIconsBold.volumeCross` |
| `sf_backward_fill` | Solar Outline | `SolarIconsOutline.skipPrevious` |
| `sf_forward_fill` | Solar Outline | `SolarIconsOutline.skipNext` |
| `sf_play_fill` | MingCute | `MingCuteIcons.playFill` |
| `sf_pause_fill` | MingCute | `MingCuteIcons.pauseFill` |
| `sf_line_3_horizontal_decrease` | MingCute | `MingCuteIcons.alignJustifyLine` |
| `sf_magnifyingglass` | MingCute | `MingCuteIcons.searchLine` |
| `sf_music_note_house` | MingCute | `MingCuteIcons.albumLine` |
| `sf_music_note_list` | MingCute | `MingCuteIcons.playlistLine` |
| `sf_arrow_down_to_line` | MingCute | `MingCuteIcons.downloadLine` |
| `sf_gearshape` | MingCute | `MingCuteIcons.settings1Line` |
| `sf_exclamationmark_circle` | MingCute | `MingCuteIcons.alertLine` |
| `sf_music_note` | MingCute | `MingCuteIcons.musicLine` |
| `sf_music_note_slash` | MingCute | `MingCuteIcons.musicLine` |
| `sf_chevron_left` | MingCute | `MingCuteIcons.arrowLeftLine` |
| `sf_square_and_arrow_down` | MingCute | `MingCuteIcons.downloadFill` |
| `sf_xmark_circle` | MingCute | `MingCuteIcons.closeCircleLine` |
| `sf_xmark` | MingCute | `MingCuteIcons.closeLine` |
| `sf_checkmark_circle` | MingCute | `MingCuteIcons.checkCircleLine` |
| `sf_text_badge_plus` | MingCute | `MingCuteIcons.addCircleLine` |
| `sf_plus` | MingCute | `MingCuteIcons.addLine` |
| `sf_heart` | MingCute | `MingCuteIcons.heartLine` |
| `sf_heart_fill` | MingCute | `MingCuteIcons.heartFill` |
| `sf_trash` | MingCute | `MingCuteIcons.deleteLine` |
| `sf_pencil` | MingCute | `MingCuteIcons.pencilLine` |
| `sf_clock` | MingCute | `MingCuteIcons.clockLine` |
| `sf_arrow_clockwise` | MingCute | `MingCuteIcons.refresh1Line` |
| `sf_waveform` | MingCute | `MingCuteIcons.waveLine` |
| `sf_hourglass` | MingCute | `MingCuteIcons.sandglassLine` |
| `sf_pause_circle` | MingCute | `MingCuteIcons.pauseCircleLine` |
| `sf_scissors` | MingCute | `MingCuteIcons.scissorsLine` |
| `sf_link` | MingCute | `MingCuteIcons.linkLine` |
| `sf_minus`, `sf_square`, `sf_arrow_down_right_and_arrow_up_left`, `sf_xmark` | SF Symbols | **conservés** (barre de titre, D9) |

Règles appliquées : variante `*Line` (contour) par défaut ; `*Fill` quand le SF
actuel est en `*_fill` ou porte un état plein (cœur liké, file de
téléchargement) ; Solar Outline pour le transport, Solar Bold pour le volume
(usage réel mesuré chez Liner) ; play/pause en MingCute fill (spec, décision 2).
Choix assumés à revoir lors de la revue finale (tâche 12) :
`sf_music_note_slash` → `musicLine` (décoratif, le libellé porte le sens),
`sf_music_note_house` → `albumLine`, `sf_line_3_horizontal_decrease` →
`alignJustifyLine`.

## Architecture

- **`AppIcon`** (`lib/shared/icons/app_icon.dart`) : copie conforme de
  `SFIcon` (source `flutter_sficon-1.3.0`) qui lit `icon.fontFamily` /
  `icon.fontPackage` au lieu d'une famille fixe :
  - signature `const AppIcon(this.icon, {super.key, this.fontSize = 24,
    this.color, this.semanticsLabel})` ;
  - rend un `Text(String.fromCharCode(icon.codePoint), …)` avec `TextStyle(
    inherit: false, fontFamily: icon.fontFamily, package: icon.fontPackage,
    fontSize: fontSize, color: …)` ;
  - couleur : `color ?? IconTheme.of(context).color!` + opacité d'IconTheme
    (identique à `SFIcon`) ;
  - **pas** de paramètre `fontWeight`/`shadows`/`textDirection` : aucun appelant
    ne les utilise (vérifié).
- Pourquoi un miroir de `SFIcon` et pas le widget `Icon` de Material : le
  rendu reste un `Text` (sémantique, `firstRealText`, comptes de `Text` dans
  les tests inchangés) et la garde « aucun `Icon(` » n'a pas besoin
  d'exception.
- **Helper de test** `test/shared/find_icon.dart` : `findIcon(IconData)` par
  prédicat sur `AppIcon` + `firstRealText` qui saute les `Text` sous
  `AppIcon` **et** sous `SFIcon` (double saut pendant la transition, la
  branche `SFIcon` part à la tâche 11 avec la suppression de
  `find_sficon.dart`).
- **Garde-source v2** (tâche 11) : `Icons.*`/`Icon(` interdits partout ;
  `SFIcon(` uniquement dans `window_title_bar.dart` ; `SFIcons.` uniquement
  dans `control_icons.dart` (4 constantes fenêtre) ; import
  `flutter_sficon` uniquement dans ces deux fichiers.
- **Garde tree-shake** (tâche 3) : tout premier argument d'un `AppIcon(` dans
  `lib/` ne doit contenir ni `(` (appel de fonction) ni `$` (interpolation) :
  le glyphe reste une référence const de pool. Ajoutée tôt, elle accompagne
  chaque lot.

## Tâches

### Tâche 1 — Dépendances + garde allowlist (TDD)

**Fichiers :** `test/player/just_audio_gating_test.dart`, `pubspec.yaml`,
`pubspec.lock`.

- [ ] Rouge : dans `just_audio_gating_test.dart`, ajouter une carte
      `const Map<String, String> _approvedIconWaveDependencies = {
      'flutter_mingcute': '^2.9.72', 'solar_icons': '^0.2.0' };` (avec son
      doc-comment : vague icônes 2026-11-12, family MingCute + Solar,
      licences Apache-2.0/BSD-3, résolues aujourd'hui en 2.9.72 / 0.2.0),
      l'itérer dans le test `audio dependencies are declared as approved`
      (même boucle que les autres vagues), et ajouter `flutter_mingcute` +
      `solar_icons` à `_allowlistedDependencies`.
- [ ] Exécuter `flutter test test\player\just_audio_gating_test.dart` :
      **rouge** (pubspec ne déclare pas encore les clés).
- [ ] Vert : `flutter pub add "flutter_mingcute:^2.9.72" "solar_icons:^0.2.0"`
      puis relancer le test : vert (cadrage exact + allowlist).
- [ ] Vérifier que `flutter pub get` ne change rien d'autre dans le lock
      (`git diff --stat pubspec.lock` : seuls les nouveaux packages + leurs
      feuilles).
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `deps : ajoute flutter_mingcute et solar_icons pour la migration des icones`

### Tâche 2 — Widget `AppIcon` + helper `findIcon` (TDD)

**Fichiers :** `lib/shared/icons/app_icon.dart` (nouveau),
`test/shared/icons/app_icon_test.dart` (nouveau),
`test/shared/find_icon.dart` (nouveau).

- [ ] Rouge : écrire `test/shared/icons/app_icon_test.dart` :
  1. rend un `Text` dont le `TextStyle` porte `fontFamily: 'MingCute'` et
     `fontPackage: 'flutter_mingcute'` pour `MingCuteIcons.musicLine` ;
  2. `fontSize` par défaut vaut 24 ; un `fontSize:` passé est respecté ;
  3. `color:` l'emporte sur la couleur d'`IconTheme` ;
  4. `semanticsLabel` apparaît dans la sémantique du nœud
     (`tester.getSemantics`) ;
  5. construction `const AppIcon(...)` (compile en const).
- [ ] Exécuter `flutter test test\shared\icons\app_icon_test.dart` : rouge
      (fichier inexistant).
- [ ] Vert : écrire `lib/shared/icons/app_icon.dart` selon l'Architecture
      ci-dessus (miroir `SFIcon`, sans `fontWeight`/`shadows`/
      `textDirection`), relancer : vert.
- [ ] Créer `test/shared/find_icon.dart` : `Finder findIcon(IconData)` par
      `find.byWidgetPredicate((w) => w is AppIcon && w.icon == icon)` +
      `firstRealText` (double saut `SFIcon`/`AppIcon`, commentaire expliquant
      la transition). Ce fichier n'est pas encore importé : analyze seul.
- [ ] Modifier `firstRealText` **dans `test/shared/find_sficon.dart`** :
      sauter aussi les `Text` sous `AppIcon` (import de `app_icon.dart`,
      commentaire « double saut pendant la migration 2026-11-12, le fichier
      part en tâche 11 »). Sans ce correctif, un écran dont seul le widget
      a basculé (lot shared : `SongCover` entre dans les tuiles) casse les
      tests qui lisent « le premier vrai texte » des lots non migrés.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `feat : widget AppIcon miroir de SFIcon et helper findIcon de test`

### Tâche 3 — Garde tree-shake sur les arguments `AppIcon` (TDD)

**Fichiers :** `test/shared/icons/app_icon_const_gating_test.dart` (nouveau).

- [ ] Écrire `test/shared/icons/app_icon_const_gating_test.dart` : parcours
      de `lib/**/*.dart`, extraction du **premier argument** de chaque
      `AppIcon(` (scan à parenthèses équilibrées, arrêt à la première
      virgule de niveau 0), échec si l'argument contient `(` (appel de
      fonction) ou `$` (interpolation). Aucun site `AppIcon` n'existe encore :
      le compteur est 0, le test est **vert vacuairement**. Motiver en
      commentaire : incident Windows du 25/10 (glyphe retiré de la police
      shakee), preuve statique demandée (spec décision 0). L'assert
      `sites, isNotEmpty` (filet contre un filet muet) est ajouté en tâche 4,
      au premier lot qui crée des sites.
- [ ] Exécuter `flutter test test\shared\icons\app_icon_const_gating_test.dart`
      : vert.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `test : garde const sur les arguments AppIcon pour le tree-shaking`

### Tâche 4 — Lot shared (logo, cover, bannière, bouton de contrôle)

**Fichiers lib :** `lib/shared/widgets/app_logo.dart` (91-95),
`lib/shared/widgets/song_cover.dart` (103-106),
`lib/shared/widgets/failure_banner.dart` (55-56),
`lib/shared/widgets/icon_control_button.dart` (94 + import ligne 9).
**Fichiers test :** `test/shared/widgets/app_logo_test.dart` (17, 147, 149),
`test/shared/widgets/song_cover_test.dart` (16, 97, 116, 122),
`test/shared/widgets/failure_banner_test.dart` (13, 39),
`test/shared/widgets/icon_control_button_test.dart` (20, 97),
`test/features/player/mini_player_test.dart` (30 — **ajout** d'un import
`find_icon` **en plus** de `find_sficon`, et bascule partielle des lignes
354, 359, 387, 397, 826 : ces asserts ciblent les boutons partagés
`IconControlButton` qui deviennent `AppIcon` ici — constantes
`ControlIcons.repeatAll` / `repeatOne` / `volumeOn` / `volumeOff` /
`shuffle` ; les lignes 131/156 (pause/play en `SFIcon` direct du mini
lecteur) restent en `findSfIcon` jusqu'à la tâche 8),
`test/shared/icons/app_icon_const_gating_test.dart` (assert `isNotEmpty`).

- [ ] Rouge : migrer les 4 fichiers de test shared — import `find_sficon.dart`
      → `find_icon.dart`, `findSfIcon` → `findIcon`, constantes
      `SFIcons.sf_music_note` → `MingCuteIcons.musicLine`,
      `SFIcons.sf_exclamationmark_circle` → `MingCuteIcons.alertLine`,
      `findSfIcon(ControlIcons.shuffle)` → `findIcon(ControlIcons.shuffle)`
      (import `package:flutter_mingcute/flutter_mingcute.dart` où il manque ;
      `ControlIcons` vient de son import existant) — **plus** la bascule
      partielle de `mini_player_test` décrite dans la liste ci-dessus (les
      asserts bouton passent en `findIcon`, l'import `find_sficon` reste pour
      pause/play). Ajouter l'assert `sites, isNotEmpty` dans la garde
      tree-shake (0 site → rouge aussi).
- [ ] Exécuter `flutter test test\shared` : rouge.
- [ ] Vert : migrer les 4 fichiers lib — `SFIcon(` → `AppIcon(`,
      `SFIcons.sf_music_note` → `MingCuteIcons.musicLine`,
      `SFIcons.sf_exclamationmark_circle` → `MingCuteIcons.alertLine`,
      retirer les imports `flutter_sficon` devenus inutiles (les garder si le
      fichier référence encore un symbole SF), relancer `flutter test
      test\shared` puis le complet : vert.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `refactor : migre les icones shared vers AppIcon MingCute`

### Tâche 5 — Navigation (shell)

**Fichiers lib :** `lib/app/shell/app_navigation.dart` (15, 20, 25, 30, 33
= constantes ; 158, 208 = `SFIcon`). **Aucun test cible ces icônes** (vérifié).

- [ ] Remplacer les 5 constantes par le mapping (`searchLine`, `albumLine`,
      `playlistLine`, `downloadLine`, `settings1Line`), `SFIcon(` → `AppIcon(`
      aux lignes 158/208, imports `flutter_sficon` → `flutter_mingcute`.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet (le test
      de mesure `responsive_test` doit rester vert : `AppIcon` a la même
      métrique que `SFIcon`).
- [ ] Commit : `refactor : migre les icones de navigation vers AppIcon`

### Tâche 6 — Recherche, bibliothèque, artiste

**Fichiers lib :** `lib/features/search/search_view.dart` (78, 183),
`lib/features/library/presentation/library_screen.dart` (360, 384-385, 388),
`lib/features/artist/presentation/artist_screen.dart` (88, 287, 356-360,
381).
**Fichiers test :** `test/features/library/library_ui_test.dart` (import
ligne 33 : `find_sficon` → `find_icon` pour `firstRealText`).

- [ ] Vert : migrer `library_ui_test.dart` (import `find_sficon` →
      `find_icon` pour `firstRealText` — le double saut des deux helpers
      rend ce swap neutre pour les tests, il aligne le fichier sur le
      helper final) **puis** les 3 fichiers lib :
  - `search_view` : `sf_magnifyingglass` → `searchLine`, `sf_text_badge_plus`
    → `addCircleLine` ;
  - `library_screen` : `sf_text_badge_plus` → `addCircleLine`, ternaire
    `sf_heart_fill`/`sf_heart` → `heartFill`/`heartLine`, `sf_trash` →
    `deleteLine` ;
  - `artist_screen` : `sf_chevron_left` → `arrowLeftLine`,
    `sf_arrow_down_to_line` → `downloadLine`, `sf_square_and_arrow_down` →
    `downloadFill` (conserver `semanticsLabel` « Téléchargement en file »),
    `sf_xmark_circle` → `closeCircleLine` ;
  - `SFIcon(` → `AppIcon(` partout, imports ajustés.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `refactor : migre recherche bibliotheque et artiste vers AppIcon`

### Tâche 7 — Téléchargements

**Fichiers lib :** `lib/features/downloads/presentation/download_button.dart`
(69, 81, 112, 123, 210, 278, 311-312),
`lib/features/downloads/presentation/downloads_screen.dart` (246, 277-278,
305).
**Fichiers test :** `test/features/downloads/downloads_ui_test.dart` (28, 146).

- [ ] Rouge : `downloads_ui_test` — import `find_icon`, ligne 146
      `findIcon(MingCuteIcons.checkCircleLine)`.
- [ ] Vert : migrer les 2 fichiers lib :
  - `download_button` : `sf_arrow_down_to_line` → `downloadLine`,
    `sf_clock` → `clockLine`, `sf_trash` → `deleteLine`,
    `sf_arrow_clockwise` → `refresh1Line`, `sf_xmark` → `closeLine`,
    `sf_checkmark_circle` → `checkCircleLine`, et le rendu générique
    `SFIcon(icon, fontSize: tokens.iconAction)` (278) → `AppIcon(` (le
    paramètre `icon` est déjà un `IconData` générique) ;
  - `downloads_screen` : `sf_trash` → `deleteLine`,
    `sf_square_and_arrow_down` → `downloadFill` (queue, conserver
    `semanticsLabel`), `sf_xmark_circle` → `closeCircleLine`.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `refactor : migre les icones de telechargement vers AppIcon`

### Tâche 8 — Lecteur + pool de contrôle (MingCute + Solar)

**Fichiers lib :** `lib/shared/icons/control_icons.dart` (23-50, imports,
doc-comment),
`lib/features/player/presentation/player_screen.dart` (85, 273-279, 292, 419,
610), `lib/features/player/presentation/mini_player.dart` (673),
`lib/features/playlists/presentation/playlist_detail_screen.dart` (562 —
seul le site `dragHandle` dans ce lot, le reste du fichier est la tâche 9).
**Fichiers test :** `test/shared/icons/control_icons_test.dart` (11, 16-24),
`test/features/player/player_screen_test.dart` (31, 191, 203, 315, 477),
`test/features/player/mini_player_test.dart` (30, 131, 156, 354, 359, 387,
397, 826), `test/shared/widgets/icon_control_button_test.dart` (97 — déjà en
`findIcon` depuis la tâche 4, la valeur `ControlIcons.shuffle` change ici :
revérifier).

- [ ] Rouge : migrer les 3 fichiers de test :
  - `control_icons_test` : les 7 attentes de contrôle deviennent
    `SolarIconsOutline.shuffle` / `.repeat` / `.repeatOne`,
    `SolarIconsBold.volume` / `.volumeCross`,
    `SolarIconsOutline.skipPrevious` / `.skipNext` ; les attentes play/pause
    deviennent `MingCuteIcons.playFill` / `MingCuteIcons.pauseFill` ;
    **les 4 constantes fenêtre restent `SFIcons.*`** (import
    `flutter_sficon` conservé) ; ajouter les imports `flutter_mingcute` +
    `solar_icons` ;
  - `player_screen_test` / `mini_player_test` : `findSfIcon` → `findIcon`,
    `SFIcons.sf_pause_fill` → `ControlIcons.pause`, `SFIcons.sf_play_fill` →
    `ControlIcons.play`, `SFIcons.sf_repeat` → `ControlIcons.repeatAll`,
    `SFIcons.sf_repeat_1` → `ControlIcons.repeatOne`,
    `SFIcons.sf_speaker_wave_2_fill` → `ControlIcons.volumeOn`,
    `SFIcons.sf_speaker_slash_fill` → `ControlIcons.volumeOff`,
    `SFIcons.sf_waveform` → `MingCuteIcons.waveLine`,
    `SFIcons.sf_music_note` → `MingCuteIcons.musicLine`.
- [ ] Exécuter `flutter test test\features\player test\shared\icons` : rouge.
- [ ] Vert :
  - `control_icons.dart` : valeurs 23-50 selon le mapping (Solar pour
    shuffle/repeat/repeatOne/volume/previous/next, MingCute pour
    `play`/`pause`/`dragHandle`), constantes `window*` (53-62) **inchangées**,
    imports : garder `flutter_sficon`, ajouter `flutter_mingcute` +
    `solar_icons` ; mettre à jour le doc-comment : la règle « pool const »
    reste, la vérification post-build fontTools devient « garde statique
    `app_icon_const_gating_test` + contrôle visuel Windows final » (spec
    décision 0) ;
  - `player_screen` : `sf_chevron_left` → `arrowLeftLine`, statuts 273-279
    (`sf_music_note_slash` → `musicLine`, `sf_hourglass` → `sandglassLine`,
    `sf_waveform` → `waveLine`, `sf_pause_circle` → `pauseCircleLine`,
    `sf_checkmark_circle` → `checkCircleLine`,
    `sf_exclamationmark_circle` → `alertLine`), 292 → `AppIcon(icon, …)`,
    419 ternaire cœur → `heartFill`/`heartLine`, 610 → `AppIcon(playing ?
    ControlIcons.pause : ControlIcons.play)` ;
  - `mini_player` : 673 → `AppIcon(` (les refs `ControlIcons.*` des lignes
    536-622 ne changent pas, les valeurs bougent avec le pool) ;
  - `playlist_detail` : 562 → `AppIcon(ControlIcons.dragHandle, color: …)`.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `refactor : migre lecteur et pool de controle vers MingCute Solar`

### Tâche 9 — Playlists

**Fichiers lib :** `lib/features/playlists/presentation/playlists_screen.dart`
(112, 330-331, 346, 389-390),
`lib/features/playlists/presentation/playlist_detail_screen.dart` (112,
128-129, 145, 309, 355, 470-475, 495, 579 — le site 562 est déjà fait en
tâche 8),
`lib/features/playlists/presentation/add_to_playlist_sheet.dart` (261-264).
**Fichiers test :** `test/features/playlists/playlists_ui_test.dart`
(42, 224, 326, 1051).

- [ ] Rouge : `playlists_ui_test` — import `find_icon`, ligne 224
      `firstRealText` (déjà compatible), 326/1051
      `findIcon(MingCuteIcons.heartFill)`.
- [ ] Vert : migrer les 3 fichiers lib :
  - `playlists_screen` : `sf_plus` → `addLine`, `sf_pencil` → `pencilLine`,
    `sf_trash` → `deleteLine`, `sf_heart_fill` → `heartFill` ;
  - `playlist_detail` : `sf_chevron_left` → `arrowLeftLine`,
    `sf_pencil` → `pencilLine`, `sf_trash` → `deleteLine`,
    `sf_play_fill` → `playFill`, `sf_arrow_down_to_line` → `downloadLine`,
    `sf_square_and_arrow_down` → `downloadFill` (470-475, conserver
    `semanticsLabel`), `sf_xmark_circle` → `closeCircleLine`,
    `sf_xmark` → `closeLine` ;
  - `add_to_playlist_sheet` : `sf_checkmark_circle` → `checkCircleLine`,
    `sf_music_note` → `musicLine`.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet.
- [ ] Commit : `refactor : migre les icones playlists vers AppIcon`

### Tâche 10 — Garde-source v2 (TDD) + réglages + balayage

**Fichiers :** `test/app/icon_gating_test.dart` (nouveau),
`lib/features/settings/presentation/settings_screen.dart` (416, 478, 545).

- [ ] Rouge : écrire `test/app/icon_gating_test.dart` (lecture de source,
      même canevas que `sficon_gating_test.dart`) avec les 4 règles :
      1. aucun `Icons.*` Material ni widget `Icon(` nu dans `lib/` (reprise
         littérale de l'ancien test) ;
      2. `SFIcon(` uniquement dans `lib/app/window/window_title_bar.dart` ;
      3. `SFIcons.` uniquement dans `lib/shared/icons/control_icons.dart` ;
      4. import `flutter_sficon` uniquement dans ces deux fichiers.
      Motiver en commentaire : migration MingCute/Solar 2026-11-12, D9
      (fenêtre), « tout le reste passe par AppIcon ». L'ancien
      `sficon_gating_test.dart` reste en place (les deux tournent).
- [ ] Exécuter `flutter test test\app\icon_gating_test.dart` : **rouge**
      (`settings_screen` a encore `SFIcon(` + import `flutter_sficon`).
- [ ] Vert : migrer `settings_screen` — `sf_scissors` → `scissorsLine`,
      `sf_link` → `linkLine`, `sf_arrow_clockwise` → `refresh1Line`,
      `SFIcon(` → `AppIcon(`, import ajusté.
- [ ] Balayage : `grep -rn "SFIcon(\|SFIcons\.\|flutter_sficon" lib` —
      seuls `lib/app/window/window_title_bar.dart` et
      `lib/shared/icons/control_icons.dart` (4 constantes fenêtre) doivent
      subsister. Tout résidu se migre ici (un résidu qui toucherait la fenêtre
      se rapporte, D9 : ne pas y toucher).
- [ ] Relancer la garde v2 + l'ancienne : vertes. `dart format .` →
      `flutter analyze` → `flutter test` complet.
- [ ] Commit : `test : garde-source v2 AppIcon seul, reglages migres, purge residus SF`

### Tâche 11 — Suppression de l'ancien helper et de l'ancienne garde

**Fichiers :** `test/shared/find_sficon.dart` (supprimé),
`test/app/sficon_gating_test.dart` (supprimé),
`test/shared/find_icon.dart` (nettoyage de la branche `SFIcon`).

- [ ] Vérifier par grep sur `test/` : **zéro** import de `find_sficon`
      (les 9 importeurs ont été migrés lot par lot — tâches 4, 6, 7, 8, 9).
      Un importeur subsistant se migre vers `find_icon.dart` ici.
- [ ] Supprimer `test/shared/find_sficon.dart` et
      `test/app/sficon_gating_test.dart` (couverts par la garde v2).
- [ ] Dans `test/shared/find_icon.dart` : retirer la branche `SFIcon` du saut
      de `firstRealText` + son import `flutter_sficon` (plus aucun `SFIcon`
      hors fenêtre), mettre à jour le commentaire.
- [ ] `dart format .` → `flutter analyze` → `flutter test` complet
      (baseline 795/3 à préserver : zéro test perdu).
- [ ] Commit : `test : supprime find_sficon et l ancienne garde, couverts par la v2`

### Tâche 12 — Builds + preuve tree-shake + revue finale (avec l'utilisateur)

- [ ] `flutter build apk --release` (séquentiel, seul build lancé) puis
      `flutter build windows --release` — les deux verts.
- [ ] **Contrôle visuel Windows** (choix utilisateur, spec décision 0) :
      ouvrir le build Windows, vérifier que chaque bouton/zone d'icône affiche
      un glyphe (transport, volume, nav, barre d'état du lecteur, favoris) —
      c'est la preuve complémentaire du tree-shaking que l'incident du 25/10
      rendait nécessaire. Pointeur : lancer
      `build\windows\x64\runner\Release\anymusic.exe`.
- [ ] **Revue finale du mapping** (choix utilisateur) : présenter le tableau
      SF → MingCute/Solar complet avec le diff `git diff` des fichiers touchés
      pour que l'utilisateur corrige les glyphes faux. Toute correction = lot
      supplémentaire (migrer le site + son test, format, analyze, test,
      commit `fix : correction de mapping <icône>`).
- [ ] Vérification D9 finale : `git diff d5a8ddd --stat -- lib/app/window/window_title_bar.dart`
      → **aucune ligne**.
- [ ] Commit final le cas échéant ; working tree propre.

## Hors périmètre (anti-butts de la spec)

Pas d'animation d'icônes, pas de QR/lottie, pas d'icône d'application
dynamique, pas de thumbar, pas de changement de layout/comportement/navigation,
pas de suppression de `flutter_sficon`, barre de titre Windows intouchée.
