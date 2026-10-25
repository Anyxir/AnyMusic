# Mini-lecteur : transport complet style Spotify (design 2026-10-25)

## Intention

Le lecteur réduit prend la mise en page fournie par le commanditaire (capture
Spotify) : pochette + titre/artistes à gauche, transport complet centré
(mélange, précédente, lecture/pause, suivante, répétition), progression avec
les deux temps, et un bouton muet à droite — le tout avec nos SFIcons, notre
matière verre et notre palette (or `goldAccent`, charbon `backgroundDeep`).
Le mini-lecteur doit être présent sur **tous les écrans** sauf le lecteur
complet.

## Décisions (validées par le commanditaire)

1. **Volume** : bouton muet seul (pas de curseur de volume).
2. **Sans morceau** : le mini-lecteur disparaît (comportement actuel conservé,
   aucun contrôle fantôme).
3. **Progression interactive** : la barre du mini seek directement (tap et
   glisser → `seekTo`) ; la ligne métadonnées ouvre le lecteur complet.
4. **Badge « vérifié »** : abandonné (aucune donnée « vérifié » dans le
   domaine).
5. **Présence** : visible sur les 5 branches de coquille + détail de playlist +
   fiche artiste ; `/player` reste le seul écran sans mini.

## Objectifs / non-objectifs

- Objectifs : transport complet, temps écoulé/total affichés, seek depuis le
  mini, muet, présent partout, mise en page par **contrainte de largeur**
  (jamais de test plateforme).
- Non-objectifs : curseur de volume, réglage « vu/ vérifié », notification de
  lecture, changement de la file d'attente depuis le mini (ouvrir le lecteur
  pour ça).

## Mise en page (contrainte, pas appareil)

- **Large (≥ 640 px de conteneur)** : deux lignes comme la capture —
  `[pochette + titre/artistes] [transport centré] [muet]` puis
  `[temps | barre | temps]`.
- **Étroit (< 640 px)** : trois lignes —
  1. `[pochette + titre/artistes] [muet]`,
  2. transport centré (5 boutons),
  3. `[temps | barre | temps]`.
- Hauteur réservée par `MiniPlayer.barHeight(tokens, width)` (la coquille
  compacte et les écrans poussés passent la largeur disponible ; LayoutBuilder
  ou largeur lue une fois — jamais `MediaQuery.of`).

## Comment c'est construit (choix retenus)

- **Muet** : `PlaybackEngine.setMuted(bool)` (contrat bas niveau, domaine
  pur), `PlayerState.muted`, `PlayerNotifier.toggleMute()` ; adaptateur
  `media_kit` (`setVolume(0|100)`), faux de test alignés.
- **Seek mini** : pattern du lecteur complet repris — aperçu local pendant le
  glisser, `seekTo` en fin de geste ; barre visuelle + temps de chaque côté.
- **Transport** : réutilise `setShuffle`, `previous`, `togglePlayPause`,
  `next`, `cycleRepeatMode` — aucune nouvelle logique métier.
- **Ancrage hors coquille** : `MiniPlayer` monté en `bottomBar` (preferredSize)
  des `GlassScaffold` de playlist/détail et artiste, avec la même réservation
  de hauteur que la coquille.

## Contraintes

- Cibles tactiles ≥ 44 px mesurées à 360 / 800 / 1440 ; sémantique
  (boutons nommés d'état, barre = `slider` annonçant position/durée).
- `flutter analyze` sans issue, suite complète verte, `dart format` avant
  commit ; TDD (rouge → vert).
- Aucune valeur de style hors jetons (`AnymusicTokens`).
