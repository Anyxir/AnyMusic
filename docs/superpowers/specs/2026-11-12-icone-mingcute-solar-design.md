# Spec : remplacement des icônes SF Symbols par MingCute + Solar

- **Date :** 2026-11-12
- **Statut :** draft — en attente de validation (builder-check en cours)
- **Source :** rapport d'analyse inverse `C:\AnyProject\2026-11-12_re-liner-icon-system-report.md`
  (système d'icônes de Liner 0.2.11) + décision utilisateur « remplacer toutes
  les icônes », famille **MingCute + Solar**, **barre de titre exclue (D9)**.

## Intention

Adopter le système d'icônes de Liner sur AnyMusic : **MingCute** comme famille
dominante (128/162 icônes chez Liner) et **Solar** pour la famille de transport
et de volume (usage réel mesuré chez Liner : Outline ×15 transport, Bold ×10
volume/réglages). Les SF Symbols quittent tout l'application **sauf la barre de
titre Windows** (règle D9 du spec réveil : comportement et UI de la barre de
titre strictement identiques).

## Buts

1. Zéro icône SF Symbols dans `lib/` hormis le périmètre fenêtre
   (`window_title_bar.dart` + les 4 constantes `ControlIcons.window*`).
2. Toutes les icônes passent par un widget unique `AppIcon(IconData, …)`.
3. Les garde-source existantes sont réécrites en TDD (rouge → vert) :
   - `test/app/sficon_gating_test.dart` : plus aucun `Icons.*` Material, plus
     aucun `SFIcon(` hors périmètre fenêtre, plus aucun `Icon(` nu ;
   - `test/shared/icons/control_icons_test.dart` : constantes de contrôle
     mappées aux nouvelles familles.
4. Le tree-shaking Windows est **préservé** : toute icône vit en `const`
   (règle documentée dans `control_icons.dart`, incident du 25/10 : icônes
   vides sur build Windows si usage non-const).
5. Aucune régression de sémantique / cibles ≥ 44 px / contraste
   (accessibility-as-code : chaque icône décorative est couverte par le
   libellé de son bouton, jamais d'info portée par la couleur seule).
6. `flutter analyze` = No issues, `flutter test` vert complet,
   `dart format .`, builds APK + Windows OK.

## Non-butts (anti-goals)

- **Pas d'animation d'icônes** : ni morphing play/pause (morphicons), ni
  lottie, ni QR (uqr) — le rapport décrit ces mécanismes, l'utilisateur n'a
  demandé que le remplacement des icônes.
- **Pas d'icône d'application dynamique** (canvas + IPC de Liner) : AnyMusic a
  déjà sa chaîne `tool/generate_app_icons.ps1`, inchangée.
- **Pas de thumbar Windows** nouveau, pas d'emoji flags, pas de logo
  recolorable — hors périmètre.
- **Aucun changement de layout, de comportement ou de navigation** : seule la
  forme du glyphe change. La barre de titre Windows n'est pas touchée (D9).
- Pas de suppression de `flutter_sficon` (maintenu pour la fenêtre).

## Contraintes

- D9 : `lib/app/window/window_title_bar.dart` et les constantes
  `ControlIcons.window{Minimize,Maximize,Restore,Close}` restent en SF Symbols,
  **zéro diff** sur ce fichier.
- Pool `const` obligatoire (voir But 4) — le nouveau widget et les nouvelles
  constantes respectent le motif actuel.
- Tests existants utilisant `findSfIcon(...)` (~20 sites) : le helper devient
  `findIcon(...)`, migration mécanique.
- Les libellés sémantiques, `tooltip`, `semanticsLabel` et les clés de test
  (`Key('playlist-delete')`…) sont **inchangés** : les tests fonctionnels ne
  voient pas le changement de glyphe.

## Approches considérées

| # | Approche | Arbitrage |
|---|---|---|
| 1 | **Packages IconData font** : `flutter_mingcute` ^3.1.0 + `solar_icons` ^0.2.0 | Choisi. IconData `const` → tree-shaking identique à aujourd'hui ; mêmes sites d'appel (`AppIcon(x)` ≈ `SFIcon(x)`) ; migration mécanique ; licences Apache-2.0 / BSD-3. |
| 2 | SVG (flutter_svg / solar_iconkit) | Écarté : casse le tree-shaking const (chaque SVG est un widget, pas un glyphe shakeable), ajoute un coût de rendu, migration non mécanique. |
| 3 | Codegen maison de polices depuis les SVG du rapport | Écarté : effort ×2, maintenance permanente, rien gagné face aux packages officiels. |

**Décision retenue : approche 1.**

## Décisions de conception

0. **Preuve du tree-shaking (objectif 4) — décision utilisateur** :
   **garde-statique en test + contrôle visuel unique** du build Windows à la
   fin de la migration. Le test-garde impose que chaque `AppIcon(` de `lib/`
   reference un `IconData` issu d'un pool `const` statique (même motif que
   `control_icons_test`, étendu aux ~90 icônes non-contrôle) ; puis un
   contrôle visuel manuel du build Windows (boutons non vides) valide la
   couverture. Pas de script fontTools recréé.
1. **Widget unique `AppIcon`** (`lib/shared/icons/app_icon.dart`) : signature
   miroir de `SFIcon` (`AppIcon(IconData icon, {double? fontSize, Color? color})`)
   pour que le remplacement site par site soit un renommage de widget + de
   constante, sans toucher aux paramètres. Sémantique identique à `SFIcon`
   (vérifiée pendant l'implémentation contre le comportement de
   `flutter_sficon`, test `app_logo_test` qui interroge le nœud sémantique).
1b. **Validation du mapping — décision utilisateur** : migration **autonome**
   suivie d'une **revue finale** — le diff complet de la table de mapping
   (~97 sites) est présenté à l'utilisateur à la fin pour correction, sans
   checkpoint bloquant en cours de route.
2. **Répartition des familles** (guidée par l'usage réel mesuré chez Liner,
   F-01/F-03/E-07) :
   - **Solar** : transport et volume — `shuffle`, `repeatAll`, `repeatOne`,
     `volumeOn`, `volumeOff`, `previous`, `next` (Liner : Solar Outline
     transport + SkipNext/SkipPrevious Solar en overlay) ;
   - **MingCute** : `play`, `pause` (Liner : play/pause en MingCute fill),
     `dragHandle`, et **toutes** les icônes de l'application (nav, recherche,
     CRUD, statuts, téléchargements, etc.) — la famille dominante ;
   - **SF Symbols (conservé)** : `windowMinimize`, `windowMaximize`,
     `windowRestore`, `windowClose` (D9).
3. **Mapping site par site** : table SF → MingCute/Solar établie par le
   builder en lisant les ~97 sites, en suivant la sémantique du nom SF
   (ex. `sf_trash` → MingCute `DeleteLine`, `sf_magnifyingglass` →
   `SearchLine`…), en priorisant la variante **Line** (contour) sauf là où le
   SF actuel est en `*_fill` (→ variante MingCute Fill) pour préserver le poids
   visuel.
4. **Garde-source v2** (TDD) : le test lit le source et impose
   `AppIcon(` comme seul widget d'icône ; `SFIcon(` n'est autorisé que dans
   `lib/app/window/window_title_bar.dart` ; `Icons.*` et `Icon(` nu restent
   interdits partout.
5. **Helper de test** : `test/shared/find_sficon.dart` → `find_icon.dart`
   (`findIcon(IconData)` par prédicat sur `AppIcon`), tous les appels de test
   migrés.
6. **Dépendances** : `flutter_mingcute` + `solar_icons` ajoutées en caret ;
   `flutter_sficon` conservé (fenêtre). `dependency-hygiene` appliqué :
   audit de l'arbre transif (les deux packages n'ont que `flutter` en
   dépendance directe — vérifié sur pub.dev).

## Risques identifiés

- **`solar_icons` 0.2.0, éditeur non vérifié pub.dev** (4,9k downloads) :
  package le plus faible de la sélection. Mitigation : les 7 icônes Solar
  exigées existent toutes dans le set Solar (shuffle/repeat/volume/skip sont
  des icônes Solar historiques) ; si le package s'avère incomplet ou cassé,
  repli documenté = mapping Solar → MingCute équivalent (perte fidélité
  Liner minime, aucun changement d'architecture).
- **Taille du diff** : ~97 sites lib + ~20 sites test + 3 fichiers de
  garde/helpers. Migration mécanique mais à faire fichier par fichier avec
  analyse + tests après chaque lot (aucun commit cassé).

## Ce que le builder doit décider

- La table de mapping exacte des ~97 sites (sémantique des noms, Line vs
  Fill).
- Le rendu interne d'`AppIcon` (wrapper sur `Icon()` vs équivalent texte
  direct), au comportement sémantique équivalent à `SFIcon`.
- Le découpage en lots de commits (par feature folder recommandé).
