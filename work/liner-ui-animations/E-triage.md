# E-triage — Liner v0.2.11 (analyse UI + animations)

- scope.md : `work/liner-ui-animations/scope.md` (auth.status=granted, own_system, network_profile=offline, preset offline-sample)
- sample : `C:\Users\akram\AppData\Local\Programs\liner\liner.exe`

## Hash / identité

| Champ | Valeur |
|---|---|
| SHA256 liner.exe | `B8C4AEF4217B3E27193738280A4278F59386353DA2E902ADB414F577E2CCC234` |
| FileVersion | 0.2.11 |
| ProductName | Liner (CompanyName hkamori) |
| Type | Electron (app.asar 261 119 046 octets, `resources\app.asar`) |
| SHA256 app.asar (réf. rapport 2026-11-14) | `F2F7FC4E178815ABBBE25F8EF6CEC4D40467C83CE9F3BA4EA125738B36B16B9D` |

## Équivalent d'import (ancre d'entrée, qualité=n/a)

Échantillon applicatif Electron : pas de IAT native exploitable pour l'objectif UI.
Ancre équivalente = bundle renderer extrait (`dist/assets/*.js`, `dist-electron/main.js`)
déjà analysé hors-ligne le 2026-11-12/14 dans la case `20261112-181755-case`.

quality=ok (asar lisible, statique, aucun réseau vers la cible).

## Chaîne Evidence

| E-id | source | note |
|---|---|---|
| E-T1 | `Get-FileHash liner.exe -Algorithm SHA256` | hash ci-dessus |
| E-T2 | `$f.VersionInfo` | 0.2.11 / Liner / hkamori |
| E-T3 | `Get-ChildItem resources` | app.asar 261 Mo, app-update.yml, elevate.exe |
| E-T4 | Rapport `C:\AnyProject\2026-11-14_re-liner-ui-ux-report.md` | E-01..E-47, F-01..F-22, P-01..P-06 — réutilisé comme source principale (précédent `field-journal/2026-11-12_liner-playlist-import-re.md`) |

## Hypothèses

1. Le rapport 2026-11-14 est complet pour tokens/shell/composants/motion — pas de ré-extraction asar nécessaire sauf écart constaté.
2. Objectif = parité UI/animation dans AnyMusic (Flutter), pas re-reverse du binaire.
