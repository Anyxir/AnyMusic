---
name: AnyMusic
description: Personal music player, a black and gold case made entirely of liquid glass, Windows and Android (same design system as AnyAnime).
colors:
  ink: "#0A0A0B"
  case-surface: "#121214"
  case-raised: "#1A1A1D"
  case-high: "#232327"
  case-highest: "#2D2D32"
  ivory: "#F5F2EC"
  ivory-soft: "#B9B5AD"
  ivory-muted: "#8C8880"
  on-gold: "#14110A"
  spotlight-gold: "#E6B04A"
  spotlight-gold-bright: "#F6CD6B"
  spotlight-gold-deep: "#B07F24"
  spotlight-gold-subtle: "#E6B04A29"
  spotlight-gold-faint: "#E6B04A14"
  hairline: "#F5F2EC1A"
  outline: "#F5F2EC33"
  error: "#FF6B6B"
  success: "#5FD08B"
  warning: "#F5A524"
  info: "#7FB4FF"
  scrim-strong: "#0A0A0BE6"
  scrim-medium: "#0A0A0B99"
  scrim-soft: "#0A0A0B40"
typography:
  display:
    fontFamily: "Outfit"
    fontSize: "40px"
    fontWeight: 900
    lineHeight: 1.05
    letterSpacing: "-0.6px"
  headline:
    fontFamily: "Outfit"
    fontSize: "30px"
    fontWeight: 900
    lineHeight: 1.12
    letterSpacing: "-0.3px"
  title-lg:
    fontFamily: "Outfit"
    fontSize: "23px"
    fontWeight: 700
    lineHeight: 1.2
    letterSpacing: "-0.2px"
  title:
    fontFamily: "Outfit"
    fontSize: "19px"
    fontWeight: 700
    lineHeight: 1.25
    letterSpacing: "-0.2px"
  section:
    fontFamily: "Outfit"
    fontSize: "17px"
    fontWeight: 700
    lineHeight: 1.3
    letterSpacing: "-0.1px"
  card-title:
    fontFamily: "Outfit"
    fontSize: "14px"
    fontWeight: 600
    lineHeight: 1.3
  body:
    fontFamily: "Outfit"
    fontSize: "15px"
    fontWeight: 400
    lineHeight: 1.55
  body-strong:
    fontFamily: "Outfit"
    fontSize: "15px"
    fontWeight: 500
    lineHeight: 1.45
  secondary:
    fontFamily: "Outfit"
    fontSize: "13px"
    fontWeight: 400
    lineHeight: 1.4
  meta:
    fontFamily: "Outfit"
    fontSize: "12px"
    fontWeight: 500
    lineHeight: 1.35
    letterSpacing: "0.1px"
  label:
    fontFamily: "Outfit"
    fontSize: "13px"
    fontWeight: 600
    lineHeight: 1.2
    letterSpacing: "0.1px"
  button:
    fontFamily: "Outfit"
    fontSize: "15px"
    fontWeight: 700
    lineHeight: 1.2
    letterSpacing: "0.1px"
  nav:
    fontFamily: "Outfit"
    fontSize: "12px"
    fontWeight: 700
    lineHeight: 1.2
    letterSpacing: "0.1px"
  overline:
    fontFamily: "Outfit"
    fontSize: "11px"
    fontWeight: 800
    lineHeight: 1.2
    letterSpacing: "1.4px"
  caption:
    fontFamily: "Outfit"
    fontSize: "11px"
    fontWeight: 500
    lineHeight: 1.3
    letterSpacing: "0.2px"
rounded:
  sm: "8px"
  md: "12px"
  lg: "18px"
  xl: "26px"
  pill: "999px"
spacing:
  xxs: "2px"
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
  xxl: "32px"
  xxxl: "48px"
components:
  button-primary:
    backgroundColor: "{colors.spotlight-gold}"
    textColor: "{colors.on-gold}"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    padding: "0 24px"
    height: "48px"
  button-outlined:
    textColor: "{colors.ivory}"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    padding: "0 24px"
    height: "46px"
  button-text:
    textColor: "{colors.spotlight-gold}"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    padding: "0 16px"
    height: "44px"
  card:
    backgroundColor: "{colors.case-surface}"
    rounded: "{rounded.lg}"
  input:
    backgroundColor: "{colors.case-raised}"
    textColor: "{colors.ivory}"
    typography: "{typography.body-strong}"
    rounded: "{rounded.pill}"
  nav-rail:
    backgroundColor: "{colors.case-surface}"
    textColor: "{colors.ivory-soft}"
    typography: "{typography.nav}"
    width: "104px"
---

# Design System: AnyMusic

AnyMusic shares the design system of AnyAnime, token for token: same palette,
same Outfit typography, same liquid glass, same navigation. Only the content
changes (album covers instead of anime posters). When the two apps disagree,
AnyAnime's `DESIGN.md` is the reference.

## Overview

**Creative North Star: "L'écrin noir et or, en liquid glass"**

Near-black, matte surfaces; gold as a jeweler's filament (a selected state, a
progress bar, the one button that matters); the music artwork is the gem.
Every screen sits on the shared ambient backdrop (ink lit by two very soft gold
halos, anchored to the screen). When a route shows an album cover, its dominant
colour adds a discreet halo at the top of the page.

## Source of truth in code

- `lib/core/theme/design_tokens.dart`: `AppPalette`, `AppSpacing`, `AppRadius`,
  `AppElevation`, `AppMotion`, `AppBreakpoints`, `AppSizes` (identical to
  AnyAnime's `tokens.dart`).
- `lib/core/theme/typography.dart`: `AppText` scale and `appTextTheme()` (Outfit).
- `lib/core/theme/glass.dart`: `AmbientBackdrop`, `GlassPanel`, `AppGlass`.
- `lib/core/theme/anymusic_theme.dart`: Material theme (pill buttons, glass
  dialogs, translucent fields, gold switches and sliders).
- `lib/core/theme/am_tokens.dart` and `app_tokens.dart`: historical token
  sets, now carrying the same black and gold values so older widgets follow.

## Colors

- **Ink** #0A0A0B (page), case steps #121214 → #1A1A1D → #232327 → #2D2D32.
- **Ivory** #F5F2EC (text), soft #B9B5AD, muted #8C8880. No pure white.
- **Spotlight gold** #E6B04A, bright #F6CD6B, deep #B07F24, subtle 16 %, faint 8 %.
- **Error** #FF6B6B, success #5FD08B, warning #F5A524, info #7FB4FF.

**The Filament Rule.** At most one gold-filled control per view (play, create,
save); elsewhere gold is an icon, an indicator, a thin bar or a 8–16 % tint.

## Typography

Outfit (variable, SIL OFL 1.1, `assets/fonts/Outfit-Variable.ttf`). Black (900)
for screen titles only, Bold (700) for sections, buttons and navigation, Regular
for body. Durations and counts use tabular figures. Lyrics use Outfit 800.

## Layout and navigation

- Below 800 px: big screen title, content, mini-player, then a liquid glass
  bottom bar (icons only, gold active icon on a subtle gold pill).
- From 800 px: bare side rail on the ambient backdrop (104 px, 232 px with labels
  from 1200 px), logo at its head, a gold-tinted liquid glass pill that slides
  under the active destination. The mini-player floats at the bottom of the
  content area.
- Five destinations: Recherche, Bibliothèque, Playlists, Téléchargements, Réglages
  (compact rail labels: Biblio, Hors ligne; full names stay in tooltips and
  for screen readers). The rail is a floating glass panel; the active
  destination gets a gold pill (fill and rim) around its icon.
- Page gutters 16 / 24 / 36 / 48 px; the screen title is the window's drag
  handle on Windows (frameless window, controls pill top-right).

## Components

- **Song row**: 40 px cover, title in body strong, artists, tabular duration;
  hover is a faint gold tint with 12 px corners.
- **Playlist and artist cards**: glass cards (fill and rim, no blur), gold rim
  and gold glow on hover, scale 1.02. "Titres aimés" is the gold featured card.
- **Mini-player**: one liquid glass bar with 26 px continuous corners; play is
  the gold-filled control.
- **Lyrics screen** (« Paroles » in the player): full screen over a
  flowing mesh gradient of the cover's own colours, darkened (luminance capped
  so ivory text reads), with folds of light and a fine grain; colours melt into
  the next song's. It runs at the
  display's own rate (240 Hz included), all glyphs batched in a few draw calls.
  Each letter jumps, tilts and flashes as it is sung, shedding dust. Flash, dust
  and glow take the cover's main colour, brightened (near white for a grey
  cover, gold when it cannot be read). Its word grows and pushes the rest of the
  row, never past the text's edges; the glow is never cut by its frame. A held
  word waves; lines
  follow one another on springs. Other lines are dimmed and blurred by distance
  (sharp on hover or
  manual scroll); tapping a line seeks there; long silences show three
  dots that gather, then burst. Word timing is estimated from line timestamps; the
  screen does not name the lyrics source. When the song has a motion artwork
  (a short, silent, looping portrait video), it replaces the cover: full height
  on the right, faded into the backdrop, title and controls over it (behind the
  lyrics on phones); a button hides it. Lyrics and motion
  artwork of downloaded songs are stored with them.
- **« À l'écoute » panel**: the same loop edge to edge at the top, faded into
  the panel, else the framed cover; then lyrics and the queue.
- **Song download**: one icon per row, always visible before the duration: arrow,
  clock (queued), gold ring (running, click cancels), gold check (offline), red
  retry. Removing goes through the ⋮ menu or the Downloads page.
- **Messages**: dark blurred glass at the top centre, 40 px cover or tinted
  medallion with the state, one strong line, one detail, one gold action. Never a
  SnackBar.
- **States**: empty and error share one layout — a tinted medallion, an h3 title,
  one sentence, one real action (gold pill for empty, outlined pill for retry).

## Do's and Don'ts

- **Do** keep targets ≥ 44 px with accessible names, respect reduced motion,
  go through the motion tokens (140 / 240 / 420 ms).
- **Don't** nest glass in glass, draw opaque grey panels, use pure white or
  neon glows, write "AnyMusic" next to the logo (it already carries the name),
  or show fake data.
