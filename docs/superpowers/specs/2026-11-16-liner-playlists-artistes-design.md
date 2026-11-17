# Design : refonte page Playlists + Artistes + fiche artiste + arrière-plan animé (Liner desktop)

Date : 2026-11-16
Branche : `refonte-liquid-glass`

## Intent et pourquoi

Reproduire le rendu des captures de référence (style Liner/YouTube Music) sur le desktop AnyMusic :

1. **Page Playlists** en grille de cartes (pas une liste verticale) : carte « Titres aimés », une carte par playlist (collage de pochettes), puis une section « Artistes ».
2. **Artistes aimés** : nouveau concept, indépendant des titres aimés — l'utilisateur aime manuellement des artistes depuis leur fiche.
3. **Fiche artiste** refaite : grande photo, boutons Lecture / aléatoire / ajouter, « Titres populaires » tronqué + « Tout afficher », bouton cœur « aimé ».
4. **Arrière-plan dynamique** : la couleur dominante de la pochette de la page teinte un dégradé sombre (approche A validée).
5. **Animations réelles** : survol, changement de page, changement d'arrière-plan — jamais un simple fondu.

## Goals

- Grille de cartes playlists sur le desktop, fidèle à la capture.
- Section Artistes (cartes rondes) issue des artistes aimés manuellement.
- Persistence locale des artistes aimés (jamais de contenu inventé : nom/photo viennent de la fiche réelle).
- Fiche artiste avec les boutons demandés et « Tout afficher ».
- Renommage de playlist par double-clic sur le nom dans le détail.
- Dégradé de fond piloté par la couleur extraite de la pochette de la page.
- Animations : survol des cartes/boutons, transitions de page directionnelles, morph Hero de la pochette, stagger d'entrée, transition de couleur du fond.
- Respect de `disableAnimations` / reduced-motion.

## Non-goals / anti-goals

- Fond animé : desktop **et** Android (décision 2026-11-16 — « tous passe au nouveau style ») ; les transitions de page axis-X restent desktop-only.
- Pas de bouton « partager » (aucune capacité de partage dans l'app — jamais de bouton inerte).
- Pas d'affichage d'auditeurs mensuels ni de badge ✓ (donnée inexistante = contenu inventé).
- Pas d'indicateur « E » explicite (champ absent du modèle `Song`).
- Pas de section Cached songs / Sur cet appareil sur la page playlists.
- Pas de sync des artistes aimés (hors périmètre, comme les favoris : local par appareil).
- Pas de fond piloté par le morceau en cours : uniquement la pochette de la page.

## Contraintes

- Flutter/Dart, Riverpod 3, GoRouter, architecture feature-first existante.
- TDD strict ; commits en français sans accent, staging fichier par fichier, aucun commit cassé.
- `flutter analyze` sans issue, `flutter test` vert avant tout commit.
- PowerShell 5.1 : pas de `&&` ; une seule commande flutter à la fois.
- Tokens Liner (`context.linerTokens`) pour toute couleur/typo/espacement.
- Jamais de littéral couleur hors `liner_tokens.dart`.
- Cibles ≥ 44 px, sémantique `Semantics(button)` sur chaque action.

## Approches (validées avec le commanditaire)

### Arrière-plan dynamique — choix A : couleur dominante extraite

- **A (retenu)** : extraction de la couleur dominante de la pochette de la page → dégradé sombre teinté. Extraction sur isolate, cache en mémoire par URL d'image.
- B (écarté) : pochette floutée en fond — image mouvante, lisibilité fragile, tests golden instables.
- C (écarté) : teintes fixes par page — ignore la vraie couleur du contenu.

### Artistes aimés — stockage

- Contrat domaine `LikedArtistsRepository` (list / add / remove / watch) + implémentation `SharedPreferences` (JSON `[{id,name,imageUrl}]`) dans `lib/data/`.
- Raison : donnée petite, locale par appareil, aucun schéma SQL à migrer ; le pattern prefs existe déjà (`linerLibraryViewModeKey`, `download_preferences.dart`).
- State Riverpod : `likedArtistsControllerProvider` (Notifier + watch depuis l'écran playlists et la fiche artiste).

## Décisions de composition

### Page Playlists (desktop)

- Structure : `CustomScrollView` → en-tête éventuel, grille (Wrap ou GridView responsive) des cartes, section « Artistes », padding bas ≥ 100 px (FABs).
- Cartes dans l'ordre : **Titres aimés** (cœur sur dégradé, compteur de titres), puis **une carte par playlist** (collage 2×2 des pochettes, nom, compteur), puis section **Artistes**.
- Carte playlist : clic = ouverture du détail uniquement (pas de menu sur la grille).
- Carte « Titres aimés » = ouverture de la playlist Liked Songs (elle existe déjà via `getOrCreateLikedSongs`).
- FABs Importer / Créer conservés (overlay existant).
- États chargement / erreur / vide inchangés (StateView + bandeau).
- Mode liste mobile : l'écart existant (`linerDesktopModeProvider`) — mobile garde l'actuelle liste + FABs.

### Section Artistes

- Titre de section identique au pattern `_sectionHeader` (libellé + compteur issu de la donnée).
- Carte rondes : photo (repli logo AnyMusic), nom dessous, sous-titre « Artiste » (comme la capture).
- Clic → `pushNamed('artist', id)`.
- Vide : texte explicite « Aucun artiste aimé pour l'instant. » — aucune action fantôme.

### Fiche artiste

- En-tête : photo rondre grande (≈ 120 px), nom, ligne secondaire = nombre de morceaux (donnée réelle existante ; pas d'auditeurs mensuels).
- Boutons : **Lecture** (`setQueue(topSongs)` + play), **aléatoire** (`setQueue` ordre tiré + `setShuffle(true)`), **ajouter à une playlist** (feuille existante `AddToPlaylistSheet` sur le premier morceau ? → non : ouverture de la feuille de choix de playlist avec les morceaux de l'artiste reste à trancher dans le plan ; minimum : bouton cœur aimé), **cœur aimé** (toggle `LikedArtistsRepository`).
- Bio conservée si présente.
- « Titres populaires » : 5 premiers + bouton « Tout afficher » qui déplie la liste (état local).
- Téléchargement en file : conservé (existant).
- Double-clic sur le nom de la playlist dans le détail → édition inline du nom (TextField qui remplace le Text, Entrée/Echap valide/annule) ; bouton supprimer existant dans l'en-tête conservé.

### Décisions de la revue builder (2026-11-16)

1. **Toutes les branches** passent au nouveau style : l'arrière-plan flouté sur le morceau en cours (`LinerBackdrop`) disparaît au profit du fond piloté par la pochette de la page. Desktop **et** Android.
2. **Bouton cœur aimé** sur la fiche artiste : desktop **et** Android (l'écran est partagé).
3. **Accueil desktop** : le héros « morceau en cours » tombe — la branche playlists devient la grille seule (cartes Titres aimés + playlists + section Artistes), fidèle à la capture.
4. Double-clic renommage **en plus** du bouton renommer existant (mobile garde son bouton).
5. Transitions axis-X + Hero : desktop uniquement (gate par mode Liner) ; Android garde ses transitions.
6. `LinerPageBackground` monté **derrière le navigateur racine** (racine de l'arbre, sous tout contenu), sa source suit la route courante — le dégradé transparaît sous les `GlassScaffold` translucides ; jamais deux couches de fond concurrentes.

### Arrière-plan animé

- Nouveau widget `LinerPageBackground` monté à la racine de l'arbre (derrière le navigateur racine), derrière le contenu.
- Source par page : détail playlist → collage/pochette de la playlist ; fiche artiste → photo de l'artiste ; page playlists → pochette de la playlist Liked Songs (ou cœur des titres aimés si absente) ; autres branches → couleur neutre actuelle.
- Pipeline : URL pochette → extraction couleur dominante (isolate, ~100 lignes : downscale 32×32, bucket quantization, filtre saturation/luminance) → `Color` → dégradé `LinearGradient` sombre (base `bgGlass`/noir → teinte) vers le bas.
- Cache : `Map<String, Color>` en mémoire + valeur par défaut si extraction échoue (jamais de page cassée).
- Transition : la couleur du dégradé s'interpole (~400 ms, `Curves.easeOutCubic`) via `TweenAnimationBuilder<Color>` / `AnimatedContainer` quand la page change — le fond bouge, il ne clignote pas.

### Animations (desktop)

1. **Survol cartes grille** : `MouseRegion` + `AnimatedScale` (1.0 → 1.03, 150 ms, `easeOutCubic`) + élévation d'ombre + curseur `SystemMouseCursors.click`. Survol boutons : léger scale + changement de fond animé.
2. **Changement de page** : pas de fondu — transition axis-X (page entrante glisse depuis la droite, sortante vers la gauche, 250–300 ms, `Curves.easeOutCubic`) via `CustomTransitionPage` GoRouter, **avec Hero** sur la pochette : la carte → en-tête de la page détail (morph d'image).
3. **Entrée en scène** : stagger des cartes à l'ouverture de la page playlists (fade + translation 12 px, décalage 40 ms par carte, une seule fois).
4. **Fond** : interpolation couleur (ci-dessus).
5. **Reduced motion** : `MediaQuery.disableAnimations` → durations à 0, plus aucune translation (accessibility-as-code).

## Ce qui reste au builder (plan d'implémentation)

- TDD : test d'abord pour `LikedArtistsRepository` (fake prefs), le Notifier, la grille playlists (cartes trouvées, ordre, section artistes), le toggle cœur, « Tout afficher », double-clic renommage, extraction de couleur (golden sur image fixture), transitions (pump + vérif displacement).
- Chargeurs `liquid-glass-widgets` + `flutter-performance` avant l'UI.
- Point d'attention : GoRouter est partagé mobile/desktop — les nouvelles transitions ne doivent pas changer Android (gate par `linerDesktopModeProvider` ou routes dédiées shell).
- Point d'attention : bouton « ajouter à une playlist » de la fiche artiste — contrat exact à trancher dans le plan (feuille existante vs nouvelle entrée).
- Extraction couleur : package `palette_generator` (audit dépendance) ou implémentation maison — arbitrage dans le plan.
