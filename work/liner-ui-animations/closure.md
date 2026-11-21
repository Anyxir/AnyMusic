# Clôture — Refonte UI/anim Liner (AnyMusic)

Date : 2026-11-19
Branche : `refonte-liquid-glass`
Source unique : `C:\AnyProject\2026-11-14_re-liner-ui-ux-report.md` (E-01..E-47)
Liner cible : `C:\Users\akram\AppData\Local\Programs\liner\liner.exe` (SHA256 `B8C4AEF4...CCC234`, FileVersion 0.2.11)

## Evidence → Finding → Path

| ID | Evidence (rapport) | Finding (constat AnyMusic) | Path (commit) |
|----|--------------------|----------------------------|---------------|
| E-13 | contrôles fenêtre 34 px, `active:scale-95 duration-150` | boutons de la barre de titre sans press | `7a61efc` (+ test) |
| E-15 | `page-enter 200ms ease-out` (Home hero) | route bureau = slide Material 300 ms | `502904c`, test `f9628f8` |
| E-16 | skeleton anti-flash 400 ms ; erreurs min-h + retry ; rangées `hover:bg-border-alpha-14` | skeleton absent ; StateView inline ; rangées sans survol | Lot C `1fc65d5`..`6a74f3f` ; Lot B `cd18f60`,`880a14e`,`487bf68`,`b601ccf`,`59d9be9` ; hover `d14d827`,`f4b4e8c`,`ebb7c63`,`17e2d81`,`5ce4e4a` |
| E-17 | Button 7 variantes, `active:scale-[0.96]`, focus ring, hover `border-alpha-33` | boutons maison OK (Lot A) ; `IconButton` écrans sans press | Lot A `daea6dd`..`4111952` ; press `e1147a0`,`9e13dea`,`2b54a0d`,`0b9cdc8`,`414d742`,`5ce4e4a` |
| E-19..E-21 | toast `liner:toast`, viewport top-44, max 3, durée 3000 ms, exit `y-48 scale .92 180 ms` | portail codé mais non monté ; live = `GlassToast` bottom/Overlay | bus `019fbf6` ; listener `50c9331` ; montage `5b44ec7` ; test `e14bb59` ; sortie `0451f0f`,`b51a367` |
| E-18 | dialog expo-out 200 ms, backdrop black/15 blur 2, guard 6 px, radius 20, maxWidth 360 | dialog package sans voile ni garde | `7a2f81f`..`4d131e6` (5 commits) |
| E-34 | glass `blur(20) saturate(160%)` | blur 14 / sat 1.2 | `7816f92`, test `c274c3a` |
| E-27 | empty states min-h 300/320 | StateView sans plancher (régression intrinsèques : 41 exceptions) | `cd18f60`,`880a14e`,`487bf68`,`b601ccf`,`59d9be9` |

## Écarts ouverts (hors périmètre assumé)

- queue rows (#9), lyrics (#19), menu dropdown (#5), logo blobs (E-42/#20) : surfaces absentes d'AnyMusic.
- Badge « E » (explicit) : champ `Song.explicit` absent — jamais inventé.
- Hero `playlists_grid.dart:371` seul porteur (E-16 mixes hero) — non étendu.
- `window_title_bar.dart` : hover `goldAccent` conservé ( DA AnyMusic ), press 0.95 ajouté (E-13).

## Vérification finale

- `flutter analyze` → `No issues found!`
- `flutter test --timeout 90s` → `1012 ~3: All tests passed!`
- `flutter build windows --release` → `√ Built build\windows\x64\runner\Release\anymusic.exe`
- TDD : chaque lot rouge d'abord (dialog, toast, skeleton, StateView, page-enter, hover, press).
