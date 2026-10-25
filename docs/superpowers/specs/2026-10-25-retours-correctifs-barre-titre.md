# Spec — Retours utilisateurs : correctifs mini-lecteur, réordonnancement, barre de titre

Date : 2026-10-25 · Branche : `refonte-liquid-glass` · Suite directe de la spec
mini-lecteur (mêmes règles : TDD, jetons `AnymusicTokens` exclusifs, contrainte
de largeur jamais plateforme, cibles ≥ 44 px, sémantique explicite).

## Contexte

Après livraison du mini-lecteur redesigné (4 commits), l'utilisateur émet
6 retours et demande de travailler jusqu'aux builds (APK + Windows).

Décisions recueillies (questions posées puis tranchées) :

1. Centrage transport : **garder le layout 2 lignes en large, transport centré**
   (façon Spotify desktop).
2. Timeline : **gouttière `tokens.spaceLg` (24 px)** de chaque côté.
3. Bug shuffle : l'icône **devient invisible (case vide)** au 2ᵉ clic.
4. Réordonnancement : **poignée de déplacement à gauche de chaque titre, à
   toutes les largeurs** (une seule mécanique : souris sur Windows, doigt sur
   mobile).
5. Barre de titre : **dépendance `window_manager`** (audit dependency-hygiene
   avant ajout), contenu **« AnyMusic » à gauche, 3 boutons à droite**.

## Causes diagnostiquées (reconnaissance, preuves à l'appui)

### P1 — Icône muet absente (et `sf_repeat_1` aussi)

Le tree-shaker d'icônes du build **Windows** produit une police de 34 glyphes
alors que l'APK en garde 37. Diff établi par fontTools entre la police source
du package `flutter_sficon` et la police shakee du build :

- `sf_speaker_wave_2_fill` (0x1002a7) — **absente** du build Windows, présente
  dans l'APK ;
- `sf_speaker_slash_fill` (0x1002a3) — idem ;
- `sf_repeat_1` (0x10029f) — idem (bug latent : la répétition « 1 morceau »
  affiche un bouton vide sur Windows, personne ne s'en est aperçu).

Cause : ces symboles ne sont référencés que dans des ternaires **non-const**
au sein de `build()`. Le shaker Flutter ne détecte que les `IconData` présents
dans le pool de constantes du kernel ; tout symbole utilisé uniquement dans une
expression runtime est retiré. Les icônes référencées au moins une fois en
contexte `const` (ex. `icon: const SFIcon(...)`) sont conservées — d'où les
34 autres glyphes intacts.

`sf_shuffle` (0x10029d) **est** présent dans la police shakee : le bug du
shuffle (P4) n'est pas une cause glyphe.

### P4 — Shuffle « disparaît » au 2ᵉ clic

Aucun défaut de logique trouvé : `setShuffle` (`player_controller.dart:469`)
bascule l'état, `copyWith` le préserve, les deux boutons (mini + lecteur
complet) reconstruisent à chaque changement d'état, et la reconstruction
complète d'état (`_play`, ligne 193) réinjecte `shuffle`. Mécanisme retenue la
plus probable : **état désactivé** — `_controlsEnabled` est faux hors
`playing/paused/completed`, et un `IconButton` désactivé peint le
`disabledColor` Material par défaut (**`onSurface` à 38 % d'opacité** : fantôme
sur verre sombre). Correctifs défensifs (chacun prouvé par test) :

1. contrat de toggle testé (actif → inactif actif, icône **toujours présente**,
   bouton actif, couleurs opaques mesurées) ;
2. `disabledColor` explicite et lisible sur `IconControlButton` (jamais de
   fantôme) ;
3. **signal redondant non-couleur** pour l'état actif des bascules
   (mélange / répétition / muet) : petite pastille or sous l'icône (canal
   forme, présent/absent — la couleur seule ne dit plus rien), sur le modèle
   Spotify. Les boutons momentanés (précédente / suivante) n'ont pas de
   pastille ;
4. vérification live sur le build Windows à la livraison (clics répétés,
   observation) + plan de contournement documenté (inspection DevTools) si le
   symptôme persiste.

## Étendue

### P1 — Glyphes de contrôle en références const

Nouveau fichier `lib/shared/icons/control_icons.dart` : classe
`ControlIcons` (consts statiques) portant **toutes** les icônes de contrôle
(mélange, répétition, répétition 1, muet on/off, lecture, pause, précédente,
suivante). `mini_player.dart` et `player_screen.dart` ne référencent plus que
`ControlIcons.*` — jamais `SFIcons.*` directement dans un ternaire de `build()`.

Barre de titre (P6) : mêmes constantes pour réduire/agrandir/restaurer/fermer.

Vérification (étape de build, script fontTools déjà en place) : après chaque
build (APK + Windows), diff des `SFIcons.*` référencés dans `lib/` contre la
police shakee livrée → **0 manquant**, preuve jointe au rapport de fin.

### P2 — Centrage du transport (layout 2 lignes conservé)

Ligne de métadonnées en large (≥ 640 px) :

```
Row [ Expanded(métadonnées), transport (min), Expanded(Align(droite, muet)) ]
```

Les deux colonnes flex 1 encadrent le transport → **centre géométrique exact**
de la barre (façon Spotify desktop). La zone métadonnées se tronque avec
ellipsize (déjà le cas).

Ligne de transport en étroit (< 640 px) :

```
Row [ Expanded( Center( Row [transport, muet] ) ) ]
```

Le muet rejoint le cluster centré : centre exact aussi en étroit (aujourd'hui
le muet, hors du `Center`, décale visuellement le groupe).

`MiniPlayer.barHeight` est **invariante** (mêmes hauteurs de lignes) : contrat
de coquille préservé, mesures existantes valables.

### P3 — Timeline resserrée

La rangée `[temps —— zone de seek —— durée]` est enveloppée d'un
`Padding(horizontal: tokens.spaceLg)` (24 px) : les temps ne frôlent plus le
cadre du verre, la barre est naturellement centrée. La zone de geste garde ses
44 px de hauteur ; le seek reste piloté par la largeur réelle de la zone.

### P5 — Réordonnancement par poignée (toutes largeurs)

`playlist_detail_screen.dart` :

- suppression des boutons `song-up` / `song-down` (flèches monter/descendre) ;
- la liste devient un `SliverReorderableList` (le reste du
  `CustomScrollView` — bandeau d'échec, en-tête, file, boutons — reste un
  `SliverList.list` inchangé) ;
- chaque `PlaylistSongTile` devient `Row [ poignée, Expanded(SongTile), retirer ]` :
  - poignée : `ReorderableDragStartListener(index: position)` enveloppant un
    `IconButton` (clé `song-drag-handle`, icône
    `sf_line_3_horizontal_decrease`, cible 44 px, sémantique
    « Déplacer {titre} », tooltip) — le glisser démarre immédiatement, à la
    souris comme au doigt ;
  - retirer : inchangé (`song-remove`, rouge, cible 44 px) ;
  - lecture au tap sur la ligne : inchangée ;
- `onReorder(from, to)` → `notifier.reorder(playlistId, from, to)` avec la
  convention Flutter (si `to > from` alors `to -= 1`) ;
- clé d'item unique `ValueKey(song.id)` (exigence `SliverReorderableList`).

Tests `playlists_ui_test.dart` réécrits : présence d'une poignée par titre avec
libellé sémantique + cible ≥ 44 px ; plus aucune flèche ; **drag de la poignée
→ appel `reorder(playlistId, 0, 1)`** (prouvé sur le fake repository) ;
retirer inchangé.

### P6 — Barre de titre Windows personnalisée

Dépendance : `window_manager` (pub.dev, standard du domaine, v0.5.2, release
2026-10). **Audit dependency-hygiene préalable obligatoire** : arbre transitif
inspecté (`dart pub deps`), refus si réseau/télémétrie/crash-reporting ;
`win32` (FFI pur, sans code natif additionnel côté nous) est attendu et
accepté. Rejet si l'audit échoue → repli FFI maison (option B de la question).

Architecture (testable, aucune plateforme lue dans le widget) :

- `lib/app/window/window_ops.dart` :
  - `abstract interface class WindowOps` — `minimize()`, `toggleMaximize()`,
    `close()`, `startDragging()`, `bool get maximized`,
    `Stream<bool> get maximizedChanged` ;
  - `WindowManagerOps` : implémentation réelle deleguant à `window_manager`
    (écoute `WindowListener` pour tenir `maximized` synchronisé) ;
  - `windowOpsProvider` : **défaut qui jette** (couture de test, convention
    flutter-architecture) ; surchargé dans `main()` **uniquement sur Windows**.
- `lib/app/window/window_title_bar.dart` : `WindowTitleBar` — hauteur 44 px,
  matière verre du DA, « AnyMusic » à gauche, 3 boutons à droite (réduire
  `sf_minus` / agrandir `sf_square` / restaurer
  `sf_arrow_down_right_and_arrow_up_left` selon `maximizedChanged` / fermer
  `sf_xmark` au survol fond rouge `errorColor`), cibles 44×44, sémantique et
  tooltip sur chaque bouton ; fond de barre = zone de glisser
  (`onPanStart` → `startDragging()`, `MouseRegion` curseur `move`,
  `onDoubleTap` → `toggleMaximize()`).
- `main()` : gate de capacité (Windows uniquement, **un** `Platform.isWindows`
  justifié : les contrôles de fenêtre n'existent que sur desktop — ce n'est
  pas une décision de mise en page) → `windowManager.ensureInitialized()`,
  `WindowOptions(titleBarStyle: TitleBarStyle.hidden, title: 'AnyMusic',
  center: true)` via `waitUntilReadyToShow`, puis `runApp` avec
  l'override du provider.
- Montage : `MaterialApp.router(builder: ...)` prépare la barre **au-dessus**
  du routeur (présente sur toutes les routes, `/player` comprise) —
  booléen d'injection depuis `main()` (défaut `false`) pour que les tests
  widget existants restent déterministes quel que soit l'hôte.

Le « snap » aux bords de l'écran et Win+flèches restent natifs (le glisser
passe par la simulation de titre natif de `window_manager`).

Tests `test/app/window_title_bar_test.dart` avec `FakeWindowOps` (enregistre
les appels, rejoue `maximizedChanged`) : titre présent ; réduire →
`minimize()` ; agrandir → `toggleMaximize()` ; icône restaurer après événement
`maximized = true` ; fermer → `close()` ; double-tap sur la barre →
`toggleMaximize()` ; pan sur la barre → `startDragging()` ; cibles ≥ 44 px ;
sémantique de chaque bouton.

## Non-objectifs

- Pas de refonte du lecteur complet au-delà du partage `IconControlButton`
  (pastille + disabledColor s'appliquent par le partagé, effet cohérent
  accepté).
- Pas de test automatisé du snap natif ni de l'API `window_manager` réelle
  (vérification manuelle sur le build Windows).
- Pas de changement du backend `reorder` (déjà correct).
- Pas de persistance de l'état shuffle (hors sujet).

## Critères d'acceptation

- TDD : chaque comportement ci-dessus a d'abord un test rouge, puis le vert.
- `flutter analyze` → `No issues found!` ; `flutter test` complet vert (base
  640 verts / 3 skips) ; `dart format` avant chaque commit ; staging fichier
  par fichier ; messages de commit en français sans accent.
- Aucun `SFIcon`/`IconData` de contrôle référencé hors contexte const ;
  vérification post-build : 0 glyphe manquant (APK + Windows).
- Builds finaux : `app-release.apk` + `anymusic.exe`, vérification des
  glyphes dans les deux, rapport de livraison.
