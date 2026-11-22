# Reprise — branchement des Lots E/F/H restes invisibles

Constat (2026-11-22) : les widgets existent mais 3/4 ne sont jamais montres.
Seul le panneau file d'attente est visible dans le lecteur.

## Lot I — Menus 4 actions, branches [LIVRE]

1. Menus reduits a 4 actions reelles (station/partager retires). OK.
2. Helper `openSongRowMenu` (lib/shared/widgets/song_row_menu.dart) :
   playNext, addToQueue, toggleLike, showAddToPlaylistSheet via
   ProviderScope.containerOf. OK.
3. SongTile : `onOpenMenu(position, preferBelow)` -> clic droit
   (InkWell.onSecondaryTapDown) + bouton ⋮ trailing (44 px, densite
   standard). Duree omise sous 360 px de contenu pour eviter le
   debordement avec le bouton. OK.
4. Ecrans branches : search, library, playlist detail, downloads, artist.
   Fix bonus : les items de menu ferment le menu AVANT l'action (sinon
   la feuille playlist etait poppee immediatement).
   Recherche : l'ancien bouton « + » est remplace par le menu ⋮.

## Lot J — Paroles via LRCLIB [LIVRE]

1. `LrclibClient` GET https://lrclib.net/api/get (syncedLyrics /
   plainLyrics), Result type, MockClient en test. OK.
2. `lyrics_controller.dart` : parseLrc, currentLyricLine,
   currentSongLyricsProvider (suit le morceau courant, echec -> null).
3. `PlayerLyricsSection` dans le lecteur : bascule `player-lyrics-toggle`,
   panneau synchronise (position reelle), brut, chargement ou
   « Paroles indisponibles pour ce morceau ».

## Connu (hors perimetre)

- test `boutons du lecteur : compression au press style Liner` echoue
  aussi sur HEAD avant ces lots (0.96 vs 1.0) — pre-existant.

## Regles

- TDD : test rouge d'abord a chaque etape.
- Commits francais sans accent, staging fichier par fichier.
- flutter test lance seul (jamais en parallele).
- Captures sur DISPLAY2 seulement.
