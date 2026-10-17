# AnyMusic — Architecture

- **Date** : 2026-10-17
- **Références** : spécification approuvée `docs/superpowers/specs/2026-10-17-anymusic-design.md`, audit `docs/LISTENFREE_AUDIT.md`, plan Phase A+B `docs/superpowers/plans/2026-10-17-phase-a-b-fondations-design-system.md`
- **Contexte légal** : source ListenFree/JioSaavn via API non officielle, **aucune autorisation** de redistribution établie, usage personnel/local, distribution publique suspendue (détails dans `README.md` et l'audit §5).

## 1. Objectif

AnyMusic est une application musicale Flutter pour **Windows et Android** : recherche, lecture audio réelle en flux direct (MP4/AAC), bibliothèque locale (favoris, playlists, historique). Ce document décrit la structure **cible** du code et les règles qui la protègent. À la date de rédaction, la Phase A/B est en cours : `lib/` contient le shell de navigation réel (`main.dart` avec `MaterialApp.router`, `app/router.dart`, `app/shell/app_shell.dart`), les fondations typées `core/` (erreurs `Result`/`Failure`, thème et tokens), `domain/` (modèles `Song`/`MediaStream`, contrats de repositories) et `shared/` (`GlassSurface`, `StateView`), ainsi que quatre écrans squelette dans `features/` (Accueil, Recherche, Bibliothèque, Réglages), chacun réduit à un état vide honnête. Seul `lib/data/` n'est pas en place (Phase C/D) et **aucune fonctionnalité** de recherche, de lecture ou de bibliothèque n'existe. Le schéma ci-dessous est le contrat des phases A à E, pas un état des lieux de fonctionnalités livrées.

## 2. Structure en couches

```
lib/
  main.dart                 # point d'entrée : ProviderScope + MaterialApp.router + thème
  app/                      # bootstrap, widget racine, routing GoRouter, shell de navigation
  core/                     # config, erreurs typées (Result/Failure), journalisation,
                            # thème et tokens (lib/core/theme/), utilitaires, horloge injectée
  domain/                   # modèles immuables, contrats de repositories, cas d'usage
                            # AUCUNE dépendance Flutter, HTTP ni Drift
  data/
    remote/                 # client ListenFree (GET uniquement), DTO, mapping DTO→domaine,
                            # politiques de repli de bases et d'annulation des recherches
    local/                  # Drift/SQLite (favoris, playlists, historique), préférences
    repositories/           # implémentations des contrats du domaine
                            # seule couche qui relie remote et local
  features/
    home/ search/ player/ library/ favorites/ playlists/ history/ settings/
                            # un ViewModel (Notifier) par feature, écrans Riverpod
  shared/widgets/           # composants réutilisables : GlassSurface, StateView
                            # (chargement/vide/erreur), cartes, états vides
```

Chaque feature est un dossier ; les fondations transversales vivent dans `core/`. Aucune couche ne « remonte » : les dépendances ne vont que vers le bas.

## 3. DAG de dépendances (strictement descendant)

Forme canonique (spec §4.2) :

```
features/* → domain ← data/repositories
data/repositories → data/remote + data/local
tout → core
```

Règles :

1. **`domain/` n'importe ni `package:http`, ni `package:drift/`, ni `package:flutter/`.** Il ne connaît ni HTTP, ni ListenFree, ni SQLite, ni les widgets. Toute la connaissance du fournisseur vit dans `data/remote`. Violation = erreur d'architecture, refusée par `test/architecture/domain_is_pure_test.dart`.
2. **Lecture seule réseau** : `data/remote` n'expose que des opérations GET. Aucun contrat du domaine ne déclare `post`/`put`/`delete`/`patch` (test de contrat sur `MusicCatalogRepository`).
3. **`core/` ne dépend d'aucune couche applicative** (ni features, ni data, ni domain) — il est la base de toutes les autres.
4. **`app/` orchestre** : le routing connaît les features, jamais l'inverse ; les features s'appellent entre elles uniquement par leurs routes.
5. **`shared/widgets`** dépend de `core/` (tokens de thème) mais pas de `data/`.
6. Les valeurs brutes (couleurs, durées, rayons, espacements) n'existent que dans `lib/core/theme/` ; le reste du code lit `AnymusicTokens.of(context)`.

Le fournisseur est isolé derrière les contrats du domaine : si ListenFree disparaît ou si l'usage est refusé, seule la couche `data/remote` change.

## 4. Gestion d'état — Riverpod

- **Riverpod 3.x** (`flutter_riverpod` 3.4.3) : un `Notifier`/`AsyncNotifier` par feature, sur un état immutable à égalité de valeur.
- `ref.watch` pour l'affichage, `ref.read(notifier)` dans les callbacks, `ref.listen` pour les effets de bord.
- `ProviderScope` en racine de `main.dart` ; les tests remplacent les providers par des overrides.
- Interdits : `StateProvider` legacy, `get_it`, `package:provider`.
- Une seule source de vérité par donnée : les repositories sont le seul chemin d'écriture (locale) ; l'UI ne fabrique jamais son propre état métier.

## 5. Navigation — GoRouter (shell)

- **GoRouter** (18.1.0) unique, monté via `MaterialApp.router`.
- `StatefulShellRoute.indexedStack` avec quatre branches : **Accueil, Recherche, Bibliothèque, Paramètres** — l'état de chaque branche est préservé au changement d'onglet.
- Emplacement réservé au **mini-lecteur** au-dessus de la barre de navigation du shell (`bottomSlot`) : rempli en Phase D, vide et sans faux contrôles avant.
- `errorBuilder` : page 404 lisible avec retour vers l'accueil (deep-links morts inclus).
- Transitions respectant la réduction des animations (`disableAnimations`).
- Choix de la barre de navigation par **largeur disponible** (NavigationBar < 600 px, NavigationRail ≥ 600 px), jamais par vérification de plateforme ; SafeArea, clavier (`viewInsetsOf`) et rotations gérés.

## 6. Erreurs et résultats typés

- `Result<T, F>` scellé (`Ok`/`Err`) : aucun `throw` au-delà d'une frontière de couche.
- `Failure` scellé portant un **code stable** (`no_connection`, `timeout`, `http_###`, `stream_expired`, …) et des paramètres typés — jamais de chaîne localisée dans le domaine.
- L'UI construit ses messages à partir des codes ; toute erreur réseau passe par `StateView.error`.

## 7. Stratégie de tests

Le tableau ci-dessous est le **contrat visé pour l'ensemble des phases** (spec §10) ; la liste qui suit dit ce que la suite contient **réellement au 2026-10-17**, à la fin de la Phase A/B.

| Niveau | Contenu (contrat des phases A à E) | Exécution |
|---|---|---|
| Unitaires | DTO→domaine, `Result`/`Failure`, repli de bases, annulation des recherches, transitions du lecteur, favoris/playlists/historique, rétention | Toujours |
| Repositories | Contre `MockClient` (`package:http/testing`) avec réponses réalistes issues de l'audit ; Drift testé sur base mémoire réelle, **jamais de mock de DAO** | Toujours |
| Widgets | Shell/navigation, états chargement/vide/erreur, thème sombre doré (contraste, erreur ≠ or), largeurs 360/800/1440 px, sémantique et cibles ≥ 44 px | Toujours |
| Architecture | Garde d'imports : `lib/domain/` sans `package:http`, Drift ni Flutter ; contrats sans écriture réseau | Toujours |
| Fournisseur | Recherche réelle et résolution de flux contre l'API | Désactivables (`--dart-define=LIVE_TESTS=true`) ; marquées **non exécutées** (jamais « réussies ») quand l'accès manque |
| Intégration | Lancement → recherche → lecture → favori persistant → relance | Quand l'environnement le permet |

**État réel de la suite au 2026-10-17 (Phase A/B) :**

- **Unitaires** : `Result`/`Failure` (codes stables, exhaustivité), modèles `Song`/`MediaStream` (lecture selon flux résolu, égalité de valeur). Pas encore : DTO→domaine, repli, annulation, lecteur, bibliothèque (Phase C/D, faute de `data/` et de lecteur).
- **Repositories** : aucun — `lib/data/` n'existe pas encore.
- **Widgets** : shell et navigation (4 branches, deep links, 404, cibles ≥ 44 px sémantiques), largeurs **360/800/1440 px** avec affordance contrainte par la largeur (NavigationBar < 600 px, NavigationRail ≥ 600 px), **texte long : libellés et titres vérifiés en chaîne complète** (`find.text`) sans `RenderFlex` overflow ni `RenderParagraph.didExceedMaxLines` (pas d'ellipsis tronquante), clavier (`viewInsetsOf`), états `StateView` (chargement/vide/erreur, reduced motion, bouton ≥ 44 px), thème (contraste WCAG calculé, erreur ≠ or, OLED, tokens).
- **Architecture** : garde d'imports de `lib/domain/` (sans HTTP/Drift/Flutter) + contrat `MusicCatalogRepository` sans écriture réseau et opérations présentes.
- **Fournisseur / Intégration** : **non exécutés** (Phase C/D) — aucun test live n'est déclaré réussi.

Aucun test n'est déclaré réussi sans sortie exécutée et consignée.

## 8. Ordre des phases

| Phase | Contenu | Porte de sortie |
|---|---|---|
| **A — Fondations** | Projet Flutter Windows+Android, `Result<T,F>` et taxonomie `Failure`, modèles de domaine (`Song`, `MediaStream`) et contrats de repositories, garde d'imports de `domain/` | `flutter analyze` et `flutter test` verts |
| **B — Design system** | Tokens Liquid Glass sombre/doré (`ThemeExtension`), composants partagés (`GlassSurface`, `StateView`), shell GoRouter à 4 branches, adaptation par contraintes de taille | tests de thème, widgets et navigation verts |
| **C — Intégration + preuve d'écoute** | Client réseau `data/remote` (GET, DTO→domaine, repli de bases, annulation), résolution des flux, **preuve de lecture réelle MP4/AAC sur Windows ET Android** | les deux preuves exécutées avant toute construction audio par-dessus ; échec → repli documenté sur `media_kit` |
| **D — Application** | Lecteur audio (`just_audio`, file d'attente, mini-lecteur), base Drift locale (favoris, playlists, historique), écrans complets, Paramètres avec mention de la source | fonctionnalités démontrées par tests, persistances vérifiées après redémarrage |
| **E — Fiabilisation** | États vide/erreur partout, vérifications séparées Windows et Android, suite complète, critères de terminé de la spec §12 | rapports de phase consignés, aucun livrable compilé sans accord |

La Phase C est une **condition** (contrainte C4 de la spec) : la compatibilité audio MP4/AAC n'est pas acquise tant qu'elle n'a pas été prouvée sur les deux plateformes.

## 9. Contraintes transversales

- **Réseau sobre** : un seul appel par opération, timeout 8 s par tentative, une seule séquence de repli des bases, attente `1 s × (n+1)` uniquement sur 429, jamais de boucle après échec, annulation des recherches obsolètes.
- **Aucun secret en dur** : aucune clé n'est requise (audit §3.4) ; aucun token journalisé.
- **Local d'abord** : favoris/playlists/historique 100 % locaux ; aucune donnée locale envoyée sur le réseau ; aucun téléchargement permanent d'audio.
- **Accessibilité** : cibles ≥ 44 px, contraste texte ≥ 4,5:1, couleur d'erreur distincte de l'or, reduced motion → animations à 0 ms.
- **Aucun bouton factice** : aucun contrôle de lecture n'est affiché actif sans flux exploitable (`hasPlayableStream`), aucun état vide ne promet une fonctionnalité absente.
- **Aucune compilation de distribution** (APK/EXE/`flutter build`) sans accord explicite du commanditaire ; la distribution publique reste suspendue.
