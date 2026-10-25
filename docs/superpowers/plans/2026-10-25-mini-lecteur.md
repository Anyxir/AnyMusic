# Plan : mini-lecteur transport complet (2026-10-25)

Spec : `docs/superpowers/specs/2026-10-25-mini-lecteur-transport-design.md`

## Ordre d'implémentation (TDD : test rouge avant chaque fix)

1. **Muet — domaine** : `PlaybackEngine.setMuted(bool)` + `PlayerState.muted`
   + `PlayerNotifier.toggleMute()` ; tests rouge → adaptateur media_kit +
   faux de test → vert.
2. **Présence hors coquille** : `MiniPlayer` en `bottomBar` du détail de
   playlist et de la fiche artiste (réservation de hauteur partagée) ; tests
   de présence sur les 3 familles d'écrans.
3. **Barre interactive** : seek tap + glisser depuis le mini (aperçu local,
   `seekTo` au relâchement), temps écoulé/total affichés ; tests de geste et
   d'annonce.
4. **Transport** : shuffle / précédente / play-pause / suivante / répétition
   (dont pastille d'état actif), bouton muet (icône + libellé d'état) ;
   tests de présence, d'état et cibles ≥ 44 px.
5. **Mise en page par contrainte** : ≥ 640 px = 2 lignes (image), < 640 px =
   3 lignes ; `barHeight(tokens, width)` ; tests 360/800/1440 sans
   débordement + mesure de hauteur.
6. **Docs** : en-tête du fichier mini_player (spec §8.2 abandonnée →
   référence au nouveau spec), refonte §8.2 si mention.
7. **Gates** : format / analyze / suite complète ; commits fichier par
   fichier ; **build APK + Windows**.
