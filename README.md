# AnyMusic

Application musicale **Flutter** pour **Windows et Android** : recherche, lecture audio en flux, bibliothèque locale (favoris, playlists, historique), identité visuelle « Liquid Glass » sombre et dorée.

- **Spécification approuvée** : `docs/superpowers/specs/2026-10-17-anymusic-design.md`
- **Architecture** : `docs/ARCHITECTURE.md`
- **Audit de la source (Phase 0)** : `docs/LISTENFREE_AUDIT.md`
- **Plan en cours** : `docs/superpowers/plans/2026-10-17-phase-a-b-fondations-design-system.md`

## Mention légale — source musicale

> **Source : ListenFree / JioSaavn, via une API non officielle.**
>
> Le catalogue consulté par AnyMusic provient de ListenFree (`listenfree.in`), agrégateur **non officiel** de JioSaavn, accessible par une API sans documentation officielle, sans contrat d'exploitation et sans politique de redistribution (constats de l'audit du 2026-10-17, `docs/LISTENFREE_AUDIT.md`).
>
> - **Aucune autorisation de redistribution n'est établie** : aucune autorisation écrite n'a été obtenue de ListenFree ni des titulaires de droits (JioSaavn). L'intégration n'est présentée comme ni autorisée, ni officielle.
> - L'usage est **strictement personnel et local** : pas de compte, pas de synchronisation cloud, pas de redistribution, bibliothèque 100 % locale.
> - La **distribution publique est suspendue** tant que les autorisations nécessaires ne sont pas clarifiées auprès de `support@listenfree.in`.
> - Lecture seule : aucun téléchargement permanent, aucune écriture distante, aucun secret intégré au code.

## État du projet

**Phase A/B en cours** (fondations et design system). À ce stade, le dépôt contient le shell de navigation réel — `lib/main.dart` avec `ProviderScope` + `MaterialApp.router` (GoRouter, quatre branches : Accueil, Recherche, Bibliothèque, Réglages) — les fondations typées (`lib/core/`, `lib/domain/`, `lib/shared/`) et quatre écrans squelette dans `lib/features/`, chacun réduit à un état vide honnête. Le dossier `lib/data/` n'existe pas encore (client réseau et base locale : Phases C et D). **Aucune fonctionnalité n'est disponible** : pas de recherche, pas de lecture audio, pas de bibliothèque, pas de lecteur, aucune intégration ListenFree. Rien n'est annoncé comme terminé tant qu'une sortie de test exécutée ne l'a pas prouvé.

L'ordre des phases est décrit dans `docs/ARCHITECTURE.md` : A fondations, B design system, C intégration avec preuve d'écoute MP4/AAC, D application, E fiabilisation.

## Commandes

```powershell
flutter pub get   # résoudre les dépendances
flutter analyze   # analyse statique (attendu : No issues found!)
flutter test      # suite de tests
flutter run       # exécution locale, uniquement en développement
```

## Interdits sans accord explicite

- **Aucun APK, aucun EXE, aucune compilation de distribution** (ni `flutter build apk`, `flutter build windows`, `flutter build appbundle`, ni aucune autre commande `flutter build`) n'est produit sans l'accord explicite du commanditaire.
- Aucune publication ni diffusion publique de l'application : la distribution reste suspendue (voir la mention légale ci-dessus).
