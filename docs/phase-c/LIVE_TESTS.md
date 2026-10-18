# Tests fournisseur vivants — `LIVE_TESTS` (Phase C, tâche 7)

Fichier : `test/live/live_provider_test.dart` — trois tests vivants (recherche
réelle, résolution réelle, requête `Range` réelle) gate par
`bool.fromEnvironment('LIVE_TESTS')`. Sans le drapeau, chaque test est déclaré
`skip` avec sa raison explicite (`non exécuté: LIVE_TESTS absent`) — jamais
rapporté « réussi » — et **aucune** requête réseau n'est émise : les corps des
tests ne s'exécutent pas.

Exécuté le **2026-10-18** depuis `C:\AnyProject\AnyMusic` (branche
`phase-a-b`, HEAD `d1372de`, arbre propre avant cette tâche), Flutter
3.47.6 / Dart 3.13.5, sur réseau réel.

## Budget réseau (C2 — sobriété)

Au plus **trois** requêtes à l'exécution vivante, chacune journalisée par le
test lui-même (client témoin pour (1) et (2), en-tête vérifié pour (3)) :

1. `GET https://backend2.listenfree.in/api/search/songs?query=adele&page=0&limit=10`
   via `ListenFreeMusicCatalogRepository.search('adele')`. Le paramètre
   `query=adele` est celui de la tâche ; `limit=10` est la taille de page
   fixe imposée par le repository (`kSearchPageSize`, identique à ce que la
   production envoie — le contrat `search` n'expose pas de `limit`).
2. `GET https://backend2.listenfree.in/api/songs/WQhKX4KX` via
   `ListenFreeStreamResolver.resolve` — une seule requête ; les cinq
   `downloadUrl` sont observés sur le corps **enregistré** de cette requête,
   sans appel supplémentaire.
3. `GET` avec `Range: bytes=0-1023` sur l'URL CDN résolue par (2), réutilisée
   en mémoire — pas de quatrième requête, pas de re-résolution.

Les deux exécutions confirment le compte réel : **0 requête** sans drapeau,
**3 requêtes** avec le drapeau, toutes sur la première base (`backend2`),
aucun repli, aucun 429.

---

## Exécution 1 — sans le drapeau (attendu : 3 `skipped`, zéro réseau)

```powershell
flutter test test/live/live_provider_test.dart
```

Sortie verbatim (temps de mur mesuré en fin de capture) :

```text
00:00 +0: loading C:/AnyProject/AnyMusic/test/live/live_provider_test.dart
00:00 +0: live: search returns a real song
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~1: live: resolve yields five mp4 bitrates
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~2: live: range request returns 206 audio/mp4
  Skip: non exécuté: LIVE_TESTS absent
00:00 +0 ~3: All tests skipped.
WALL_CLOCK_SECONDS=4.35
```

Observations (décrites telles que constatées) :

- Les **3** tests sont rapportés `Skip` avec la raison
  `non exécuté: LIVE_TESTS absent` — aucun n'est rapporté « réussi »
  (`+0` : zéro test exécuté, `~3` : trois sautés).
- **Zéro requête réseau** : aucune ligne `[live:search]`, `[live:resolve]` ou
  `[live:range]` n'apparaît — ces lignes sont imprimées *à l'intérieur* des
  corps de test, donc leur absence prouve que les corps ne se sont jamais
  exécutés. La durée totale (4,35 s) est dominée par le démarrage de la VM
  Dart et la compilation ; aucune temporisation réseau (timeout 8 s, backoff
  429) n'est perceptible.

---

## Exécution 2 — avec `LIVE_TESTS=true` (attendu : 3 PASS, réseau réel)

```powershell
flutter test --dart-define=LIVE_TESTS=true test/live/live_provider_test.dart
```

Sortie verbatim (temps de mur mesuré en fin de capture) :

```text
00:00 +0: loading C:/AnyProject/AnyMusic/test/live/live_provider_test.dart
00:00 +0: live: search returns a real song
[live:search] requêtes: [GET https://backend2.listenfree.in/api/search/songs?query=adele&page=0&limit=10]
[live:search] total=87, première chanson: WQhKX4KX "Skyfall" [Adele]
00:00 +1: live: resolve yields five mp4 bitrates
[live:resolve] requêtes: [GET https://backend2.listenfree.in/api/songs/WQhKX4KX]
[live:resolve] flux retenu: 320kbps (320 kbps, mp4)
[live:resolve] débits observés: {12, 48, 96, 160, 320} (audit §4: {12, 48, 96, 160, 320})
00:01 +2: live: range request returns 206 audio/mp4
[live:range] GET Range: bytes=0-1023 → 206, content-type: audio/mp4, accept-ranges: bytes, corps: 1024 octets
00:01 +3: All tests passed!
WALL_CLOCK_SECONDS=11.8
```

Observations :

- **3 tests PASS** sur données réelles ; **exactement 3 requêtes réseau**,
  toutes journalisées ci-dessus, toutes sur la première base
  (`backend2.listenfree.in`) — aucun repli de base, aucun 429, aucune
  itération au-delà de la première tentative.
- (a) Recherche : `total=87`, première chanson `WQhKX4KX "Skyfall" [Adele]` —
  ≥ 1 chanson avec id + nom non vides.
- (b) Résolution : conteneur `mp4`, meilleur débit retenu `320kbps` ; les
  **cinq** débits documentés à l'audit §4 — `{12, 48, 96, 160, 320}` — sont
  présents dans le `downloadUrl` réel de cette réponse (lus sur le corps
  enregistré de la même requête, zéro appel additionnel). La branche de
  tolérance (sous-ensemble) n'a donc pas été déclenchée.
- (c) Plage : `206 Partial Content`, `content-type: audio/mp4`,
  `accept-ranges: bytes`, corps de 1024 octets (la plage demandée seule,
  jamais le fichier entier de ~11 Mo).

## Suite complète

```powershell
flutter analyze   → No issues found!
flutter test      → 00:08 +103 ~3: All tests passed!
```

La suite complète reste verte : 103 tests passent, et le fichier vivant y
contribue par ses **3 sauts** (jamais par des « succès » à vide). Aucune
nouvelle dépendance ; aucun `flutter build`.

---

## Note de revue (2026-10-18, post-revue des tests vivants)

Après revue, la branche de tolérance « sous-ensemble » (qui n'assertait
l'égalité stricte des cinq débits que si `length >= 5`) a été **supprimée** :
`expect(bitrates, _documentedBitrates)` est désormais inconditionnelle. Le
constat de l'ensemble observé est toujours imprimé avant l'assertion (débogage
en cas d'échec). L'exécution consignée ci-dessus avait déjà exercé le chemin
strict — les cinq débits `{12, 48, 96, 160, 320}` observés, aucune branche de
tolérance déclenchée — les sorties verbatim restent donc valides. Deux autres
durcissements post-revue, non couverts par cette exécution : le corps de plage
est asserté `equals(1024)` (audit T18) et `limit=10` est asserté sur l'URL de
recherche (`kSearchPageSize`).
