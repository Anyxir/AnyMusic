# Reprise — branchement des Lots E/F/H restes invisibles

Constat (2026-11-22) : les widgets existent mais 3/4 ne sont jamais montres.
Seul le panneau file d'attente est visible dans le lecteur.

## Lot I — Menus 4 actions, branches

1. Retirer « Lancer une station » et « Partager » des deux menus (API a 4 callbacks).
   - lib/shared/widgets/song_context_menu.dart
   - lib/shared/widgets/song_dropdown_menu.dart
   - tests existants : song_context_menu_test, song_dropdown_menu_test,
     context_menu_integration_test (6 -> 4 items).
2. Helper `openSongRowMenu` : branche les 4 actions reelles
   (playNext, addToQueue, toggleLike, showAddToPlaylistSheet) via
   ProviderScope.containerOf — aucun ref a threader.
3. SongTile : param `onOpenMenu(position, preferBelow)` ->
   clic droit (GestureDetector onSecondaryTap) + bouton ⋮ en trailing.
4. Ecrans : search, library, playlist detail, downloads, artist passent
   `onOpenMenu`.

## Lot J — Paroles via LRCLIB

1. `LrclibClient` GET https://lrclib.net/api/get?track_name&artist_name
   (syncedLyrics LRC ou plainLyrics), Result typé, MockClient en test.
2. Provider lyrics : parse LRC -> lignes + timestamps, currentLine derive
   de la position du lecteur.
3. Bouton « Paroles » dans le lecteur -> PlayerLyricsPanel (compose existant).

## Regles

- TDD : test rouge d'abord a chaque etape.
- Commits francais sans accent, staging fichier par fichier.
- flutter test lance seul (jamais en parallele).
- Captures sur DISPLAY2 seulement.
