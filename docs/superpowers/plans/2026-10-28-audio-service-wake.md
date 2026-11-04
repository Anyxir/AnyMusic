# Réveil AirPods / lecture hors-application (audio_service) — Plan d'implémentation

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Sur Android, appuyer sur le bouton play des AirPods alors que l'app est tuée relance la playlist entière en arrière-plan (notification de contrôle + service foreground), la file se restaure aussi au relancement simple de l'app — Windows inchangé.

**Architecture:** `audio_service` fournit le service foreground mediaPlayback, le MediaSession, le `MediaButtonReceiver` et la relance après mort de processus via un isolat Dart d'arrière-plan. Le contrôleur `PlayerNotifier` reste **source unique** de l'état de lecture : le handler `AudioHandler` délègue, il ne duplique rien. Un `PlaybackCheckpoint` (SharedPreferences, JSON versionné) est la source unique de reconstruction de file, lu par l'isole d'arrière-plan au réveil casque **et** par l'isole d'app au relancement simple (en pause). Le port `MediaSessionPort` (contrat pur) ne change pas ; côté Android une implémentation `AudioServicePort` le route vers le handler.

**Tech Stack:** Dart/Flutter, `audio_service ^0.18.19`, Riverpod 3.x, SharedPreferences, media_kit (moteur existant, inchangé).

**Spec:** `docs/superpowers/specs/2026-10-28-audio-service-wake-design.md` (approuvée 2026-10-28 — décisions D1–D10). Le plan argue de la spec ; les deux voyagent ensemble.

## Global Constraints

- **Aucun changement Windows** : `FlutterMediaSessionPort` (SMTC) reste l'implémentation Windows ; le comportement Windows est **identique** (D9). La suite de tests existante (734) doit rester verte.
- **Contrat domaine pur intouché** : `MediaSessionPort`, `PlaybackEngine`, `PlayerState`, `Song` ne changent **pas** de signature. La garde `test/architecture/domain_is_pure_test.dart` doit passer.
- **Pas de UI de paramétrage** : `POST_NOTIFICATIONS` est demandé une fois, à la **première lecture** (via audio_service), jamais au lancement (D5). Aucun prompt d'optimisation batterie (D7).
- **`androidStopForegroundOnPause: false`** (D7) : le service et sa notification restent au foreground même en pause.
- **Un seul écrivain du checkpoint à la fois** (D10) : service tant que l'app est fermée, app après adoption.
- **Jamais de lecture automatique à l'ouverture de l'app** (D5-2) : le relancement simple restaure la file **en pause**.
- **Commits en français sans accent**, TDD (rouge prouvé → vert), `flutter analyze` sans objet, `dart format .` appliqué, `flutter test` complet vert avant chaque commit.
- **Ordre des tâches** : le spike (T1) est une **porte** — si media_kit refuse en isolat d'arrière-plan, on bascule le seul chemin Android sur `just_audio` (même contrat `PlaybackEngine`) sans toucher au contrôleur ; on n'avance pas au-delà de T1 tant que la porte n'est pas passée.

## Review Focus

- **media_kit en isolat d'arrière-plan (T1)** : rien ne garantit qu'un `Player` FFI media_kit démarre hors du moteur d'application. *Attendu : lecture audible dans l'isole d'arrière-plan audio_service sur l'AVD.* Test : spike manuel T1 (hors CI).
- **Android 17 audio hardening (T1)** : la seule AVD dispo impose de nouvelles restrictions de fond. *Attendu : la lecture en arrière-plan survit au durcissement, ou on documente l'échec.* Test : spike T1.
- **Deux moteurs actifs / checkpoint écrasé à la réouverture (T9/D10)** : app rouverte pendant que le service joue. *Attendu : la file est adoptée sans coupure audible, un seul moteur actif, le checkpoint n'est pas écrasé par un état vide.* Test : T9 (faux moteur qui compte `open()`).
- **Checkpoint corrompu/vidé (T4)** : préférence absente, JSON illisible, forme v1. *Attendu : `null`/vide, jamais d'exception au montage, jamais de lecture fantôme.* Test : T4.
- **Double MediaSession (T7)** : `flutter_media_session` et `audio_service` se disputent la session Android. *Attendu : sur Android seul `AudioServicePort` est monté ; aucun conflit.* Test : T7 (choix au montage).

---

### Task 1: Spike — media_kit joue dans l'isole d'arrière-plan (PORTE) — ✅ TERMINE (PASSE)

**Files:**
- Create: `tool/spike_background_audio.dart` (script jetable, hors `lib/`, non committé à la fin)
- Test: manuel sur AVD (hors CI) — voir steps.

**Interfaces:**
- Consomme: `audio_service` (AudioService.init + AudioHandler), `media_kit` (Player).
- Produit: verdict écrit `docs/superpowers/specs/2026-10-28-audio-service-wake-design.md` §Statut (« spike OK » ou « bascule just_audio »). Aucun code produit n'est conservé.

- [ ] **Step 1: Écrire le script spike**

Script `tool/spike_background_audio.dart` : `AudioService.init` avec un handler minimal qui, sur `play`, crée un `Player` media_kit et ouvre une URL de test ; `@pragma('vm:entry-point')` pour l'isole d'arrière-plan.

- [ ] **Step 2: Lancer sur l'AVD, tuer le processus, appuyer play**

`flutter run` sur AVD, lancer la lecture, `adb shell am force-stop`, puis `adb shell input keyevent 85` (KEYCODE_MEDIA_PLAY_PAUSE). Observer : la musique reprend **après** mort du processus.

- [ ] **Step 3: Vérifier le durcissement Android 17**

`adb shell cmd audio set-enable-hardening` (état) ; répéter le réveil. Documenter le comportement réel.

- [x] **Step 4: Écrire le verdict dans la spec + décider**

Si media_kit joue : « spike OK », on continue. Sinon : « bascule just_audio » (T3/T5 remplacent l'adaptateur Android par `just_audio` derrière `PlaybackEngine`), et on ajuste le plan.

> **Verdict (2026-10-28) : spike OK — on continue.** media_kit init + joue en
> isolat d'arrière-plan (preuves en §Statut de la spec) ; durcissement Android
> 17 non bloquant (FGS mediaPlayback exempté) ; bascule just_audio non requise.
> Open item routage « app morte → réveil » reporté T10 (voir spec).

---

### Task 2: Dépendance + manifeste + MainActivity — ✅ TERMINE (commit `23e739c`)

**Files:**
- Modify: `pubspec.yaml` (ajouter `audio_service: ^0.18.19` en `dependencies`)
- Modify: `android/app/src/main/AndroidManifest.xml`
- Modify: `android/app/src/main/kotlin/**/MainActivity.kt` (hériter `AudioServiceActivity`)
- Test: `flutter analyze` + build de compilation (`flutter build apk --debug` passe).

**Interfaces:**
- Produit: `AudioService.init` appelable dans `main()` ; permission/service/receiver déclarés.

- [ ] **Step 1: Ajouter la dépendance**

`audio_service: ^0.18.19` dans `dependencies` de `pubspec.yaml`, commentaire : service foreground mediaPlayback Android (spec D1).

- [ ] **Step 2: Déclarer permissions + service + receiver dans le manifeste**

Permissions `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `POST_NOTIFICATIONS` ; service `com.ryanheise.audioservice.AudioService` avec `android:foregroundServiceType="mediaPlayback"` et `android:exported="true"` ; receiver `com.ryanheise.audioservice.MediaButtonReceiver` filtrant `android.intent.action.MEDIA_BUTTON` (spec D6).

- [ ] **Step 3: MainActivity hérite de AudioServiceActivity**

Changer la super-classe de `MainActivity` en `com.ryanheise.audioservice.AudioServiceActivity` (spec D6, requis par le package ; **chemin verifie dans le pub cache 0.18.19** — `io.flutter.plugins...` est inexistant).

- [x] **Step 4: Vérifier la compilation**

`flutter build apk --debug` → BUILD SUCCESSFUL (le service n'est pas encore initialisé côté Dart, mais il compile et lie).

---

### Task 3: `AnyAudioHandler` — délégation au contrôleur (sans service réel, testable) — ✅ TERMINE (commit `fb2daaf`)

**Files:**
- Create: `lib/data/media/audio_service_handler.dart`
- Test: `test/data/media/audio_service_handler_test.dart`

**Interfaces:**
- Consomme: `PlayerNotifier` (méthodes `playSong`/`setQueue`/`next`/`previous`/`togglePlayPause`/`seekTo`), `PlaybackCheckpoint` (T4), contrôleur Riverpod (construction sans widget tree).
- Produit: `class AnyAudioHandler extends BaseAudioHandler` — méthodes `play()`/`pause()`/`skipToNext()`/`skipToPrevious()`/`seek(Duration)`/`stop()` qui **délèguent** au notifier ; champs `mediaItem`/`playbackState` publiés pour la notification.

- [ ] **Step 1: Écrire le test de délégation (rouge)**

Test : un `AnyAudioHandler` monté sur un faux `PlayerNotifier` (via ProviderContainer avec moteur/résolveur fakes) — `handler.play()` appelle `togglePlayPause` du notifier ; `handler.skipToNext()` appelle `next()` ; `handler.seek(d)` appelle `seekTo(d)` ; `pause()` appelle `togglePlayPause`. Le handler n'a **aucun état de lecture propre**.

- [ ] **Step 2: Vérifier le rouge**

`flutter test test/data/media/audio_service_handler_test.dart` → FAIL (classe inexistante).

- [ ] **Step 3: Implémenter `AnyAudioHandler extends BaseAudioHandler`**

Dans `lib/data/media/audio_service_handler.dart` : chaque méthode `AudioHandler` traduit en appel du notifier injecté ; `mediaItem`/`playbackState` sont poussés à chaque transition pour la notification. Aucun état de lecture dupliqué.

- [ ] **Step 4: Vérifier le vert**

`flutter test test/data/media/audio_service_handler_test.dart` → PASS.

- [ ] **Step 5: Commit**

`git add lib/data/media/audio_service_handler.dart test/data/media/audio_service_handler_test.dart && git commit -m "..."`.

---

### Task 4: `PlaybackCheckpoint` — instantané JSON versionné — ✅ TERMINE (commit `46e02c1`)

**Files:**
- Create: `lib/data/persistence/playback_checkpoint.dart`
- Test: `test/data/persistence/playback_checkpoint_test.dart`

**Interfaces:**
- Consomme: `Song`, `PlayerState` (queue, currentIndex, position, repeatMode, shuffle), SharedPreferences (injecté).
- Produit: `class PlaybackCheckpoint` — `static const String kPrefKey = 'audio_queue_v1'` ; `Map<String, Object?> toJson()` / `static PlaybackCheckpoint? fromJson(Map<String, Object?>)` ; `Future<void> save(...)` ; `static PlaybackCheckpoint? load(SharedPreferences)` ; `int version = 1`. Champs : `List<Song> queue`, `int currentIndex`, `Duration position`, `RepeatMode repeatMode`, `bool shuffle`, `int updatedAt`.

- [ ] **Step 1: Écrire les tests (rouge)**

Aller-retour JSON complet (queue, index, position, modes) ; checkpoint absent → `null` ; JSON corrompu / forme sans `version` → `null` ; ancienne forme → `null` ; `save` écrit UNE valeur JSON sous `kPrefKey` ; `load` relit égal.

- [ ] **Step 2: Vérifier le rouge**

`flutter test test/data/persistence/playback_checkpoint_test.dart` → FAIL.

- [ ] **Step 3: Implémenter `PlaybackCheckpoint`**

Serialisation JSON versionnée ; chaque `Song` est réduit à ses champs de domaine (id, title, artists, albumName, durationSeconds, coverUrl, year, artistIds) — `resolvedStream` n'est **pas** persisté (re-résolu au réveil). `fromJson` refuse toute forme != version 1.

- [ ] **Step 4: Vérifier le vert**

`flutter test test/data/persistence/playback_checkpoint_test.dart` → PASS.

- [ ] **Step 5: Commit**

---

### Task 5: Écriture du checkpoint à chaque transition — ✅ TERMINE (commit `db292a1`)

**Files:**
- Modify: `lib/data/media/audio_service_handler.dart` (ou un petit service `lib/data/persistence/checkpoint_writer.dart` si plus propre)
- Test: `test/data/media/audio_service_handler_test.dart` (étendu)

**Interfaces:**
- Consommet: `PlaybackCheckpoint` (T4), état publié par le contrôleur.
- Produit: le checkpoint est écrit à **chaque transition** : changement de morceau, changement de file, pause, **seek** (spec D4) — pas à chaque tick de position.

- [ ] **Step 1: Test d'écriture coalescée (rouge)**

Un faux `SharedPreferences` compte les écritures ; on déclenche 3 transitions (play, seek, pause) → exactement 3 écritures ; une séquence de ticks de position → **zéro** écriture.

- [ ] **Step 2: Vérifier le rouge** → FAIL.

- [ ] **Step 3: Implémenter l'écoute des transitions → `save()`**

Le handler (ou le writer) s'abonne aux transitions du contrôleur et appelle `PlaybackCheckpoint.save` une fois par transition. Le seek est inclus (spec D4).

- [ ] **Step 4: Vérifier le vert** → PASS. **Commit.**

---

### Task 6: Restauration au relancement simple (D5-2, en pause) — ✅ TERMINE (commit `1bf04b7`)

**Files:**
- Modify: `lib/features/player/player_controller.dart` (ajouter `Future<void> restoreFromCheckpoint(PlaybackCheckpoint)`)
- Test: `test/features/player/player_controller_test.dart` (étendu) + `test/data/persistence/...`

**Interfaces:**
- Consommet: `PlaybackCheckpoint` (T4), `PlayerNotifier.setQueue`.
- Produit: `Future<void> restoreFromCheckpoint(PlaybackCheckpoint checkpoint)` — reconstruit la file via `setQueue`, positionne, **sans play** (pause). Un checkpoint vide/absent ne fait rien.

- [ ] **Step 1: Test (rouge)**

Un checkpoint avec 2 morceaux, index 1, position 42 s → après `restoreFromCheckpoint`, `state.queue` a 2 morceaux, `currentIndex == 1`, `status == paused`, `position == 42s`, et le moteur n'a reçu **aucun** `play()`.

- [ ] **Step 2: Vérifier le rouge** → FAIL.

- [ ] **Step 3: Implémenter `restoreFromCheckpoint`**

Reconstruction via le chemin `setQueue` existant, puis `seekTo(position)`, sans relancer la lecture.

- [ ] **Step 4: Vérifier le vert** → PASS. **Commit.**

---

### Task 7: `AudioServicePort` + choix au montage (D3) — ✅ TERMINE (commit `e9b47d6`)

**Files:**
- Create: `lib/data/media/audio_service_port.dart`
- Modify: `lib/app/composition.dart` (`buildAudioOverrides` ou choix dans `main.dart`)
- Test: `test/data/media/audio_service_port_test.dart`

**Interfaces:**
- Consommet: `AnyAudioHandler` (T3), `MediaSessionPort` (contrat pur inchangé).
- Produit: `class AudioServicePort implements MediaSessionPort` — `setTrack`/`setPlaybackState`/`clearTrack` traduisent vers `mediaItem`/`playbackState` du handler ; `commands` republie les callbacks du handler en `MediaSessionCommand`. Sur Android ce port remplace `FlutterMediaSessionPort` **au montage** (pas de `if (Platform)` dans la logique).

- [ ] **Step 1: Test (rouge)**

Un `AudioServicePort` sur un faux handler : `setTrack` met à jour `mediaItem` ; un callback `play` du handler émet `MediaSessionCommand(play)` ; échec du plugin → avalé (best-effort, comme `FlutterMediaSessionPort`).

- [ ] **Step 2: Vérifier le rouge** → FAIL.

- Scope D8 (focus audio minimal): the handler also subscribes to `audio_session`
  (already transitive) — an interruption (call/notification taking audio) calls
  `pause()`; `becomingNoisy` (AirPods Bluetooth disconnect) calls `pause()`.
  Never ducking, never auto-resume.

- [ ] **Step 3: Implémenter `AudioServicePort`**

- [ ] **Step 4: Vérifier le vert** → PASS.

- [ ] **Step 5: Brancher le choix au montage**

Dans `main.dart` : sur Android (`defaultTargetPlatform == TargetPlatform.android`), `mediaSessionPortProvider.overrideWith((ref) => AudioServicePort(handler))` ; ailleurs `FlutterMediaSessionPort` (inchangé). **Commit.**

---

### Task 8: `AudioService.init` + isole d'arrière-plan (D6) — ✅ TERMINE (commit `5354ea1`)

**Files:**
- Modify: `lib/main.dart` (`AudioService.init` avant `runApp`, sur Android uniquement)
- Test: `flutter analyze` + build ; behavior sur AVD.

**Interfaces:**
- Consommet: `AnyAudioHandler` (T3), manifeste (T2).
- Produit: `AudioService.init` avec `androidStopForegroundOnPause: false` (D7), `@pragma('vm:entry-point')` pour l'isole d'arrière-plan qui reconstruit le handler depuis le checkpoint (T9).

- [ ] **Step 1: Initialiser AudioService dans `main()` (Android uniquement)**

Avant `runApp`, sous gate `defaultTargetPlatform == TargetPlatform.android`, appeler `AudioService.init` avec le config `androidStopForegroundOnPause: false`.

- [ ] **Step 2: Vérifier analyze + build**

`flutter analyze` sans objet ; `flutter build apk --debug` SUCCESS.

- [ ] **Step 3: Commit.**

---

### Task 9: Passation à la réouverture (D10) + réveil casque dans l'isole d'arrière-plan — ✅ TERMINE (commit `d3aa17a`)

**Files:**
- Modify: `lib/main.dart` (adoption au montage côté app)
- Modify: `lib/data/media/audio_service_handler.dart` (réveil dans l'isole d'arrière-plan lit le checkpoint + applique play)
- Test: `test/data/media/audio_service_handler_test.dart` + `test/features/player/player_controller_test.dart`

**Interfaces:**
- Consommet: tout ce qui précède.
- Produit: deux chemins de reconstruction (**même** code, hôte différent) — (1) réveil casque : le service lit le checkpoint, reconstruit, **joue** ; (2) réouverture d'app : le conteneur adopte la file **sans ré-ouvrir le moteur** (une seule `open()`, pas de coupure) et l'écrivain du checkpoint observe déjà le contrôleur partagé.

> **Réconciliation (recherche T8/T9)** : il n'y a qu'**un seul isolat** — `AudioServiceActivity` réutilise le moteur Flutter mis en cache, donc UI et service partagent le **même** `ProviderContainer` et le **même** `PlayerNotifier`. La « passation » D10 se réduit à : le montage ne restaure que si la file est vide (une lecture en cours — adoptée par ce conteneur — n'est jamais dérangée, une seule `open()`). La course montage ↔ réveil est close par le gate mono-instance `restoreFromCheckpointIfIdle` du contrôleur (une seule reconstruction, la même `open()`), et l'intention `play` du bouton casque attend la reconstruction (`checkpointRestoration`) puis survit au chargement (`_whenSettled`) avant d'être appliquée.

- [x] **Step 1: Test de reprise sans coupure (rouge)**

Un faux moteur compte les `open()` ; on adopte un checkpoint en lecture → **exactement une** `open()`, pas de `play()` supplémentaire si déjà en lecture, la position est conservée. + course montage ↔ réveil (une seule `open()`), + réveil `play()` sur file vide (restore puis lecture), + intention play survivant au chargement, + garde-source du montage `main()`.

- [x] **Step 2: Vérifier le rouge** → FAIL (2 fichiers non compilants + garde-source en échec).

- [x] **Step 3: Implémenter la passation + le réveil arrière-plan.**

- [x] **Step 4: Vérifier le vert** → PASS. **Commit** `d3aa17a`.

---

### Task 10: Gates finaux + builds + vérification émulateur — ✅ TERMINE

**Files:**
- aucun (vérification) — sauf correctif constaté (voir plus bas)

- [x] **Step 1: Suite complète + analyze + format**

`flutter test` : **792 verts / 3 skips, 0 échec** ; `flutter analyze` sans objet ; `dart format .` 0 modifié.

- [x] **Step 2: Builds**

`flutter build windows --release` → `√ Built build\windows\x64\runner\Release\anymusic.exe`. `flutter build apk --release` → `√ Built build\app\outputs\flutter-apk\app-release.apk (84.8MB)`.

- [x] **Step 3: Vérification émulateur** (AVD `anymusic`, API 37, APK release)

- lecture en avant-plan : MediaSession `PLAYING`, metadata `Skyfall, Adele` ;
- mise au fond : la lecture continue, notification `transport` **FOREGROUND_SERVICE** postée (D7) sur le channel `com.anymusic.anymusic.channel.audio` ;
- bouton système (`keyevent 85`) en arrière-plan : `PAUSED`, puis reprise `PLAYING` à 53,7 s (jamais de reprise à zéro) ;
- `force-stop` puis `keyevent 85` : **rien ne se réveille** — limitation adb documentée depuis T1 (état `stopped`) ; le réveil « app morte → bouton casque » reste à valider sur téléphone réel + AirPods (Q2) ;
- relance de l'app : file et morceau **adoptés en pause** (D5-2, aucun `state:started`, bouton « Lire »), position restaurée à 0:59 puis reprise publiée à 67,8 s (après le correctif ci-dessous).

**Correctif constaté (commit `48e1064`)** : la vérification a prouvé que le vrai moteur (media_kit) **ignore ou écrase le seek envoyé pendant le chargement** — la position repartait de zéro malgré le seek demandé par `restoreFromCheckpoint`. Le contrat `PlayerNotifier` mémorise désormais la position de reprise et la **ré-applique dès que le moteur publie `ready`** (annulée si une commande utilisateur prend le relais pendant le chargement) — TDD, 3 tests.

**Correctif 2e symptôme (réveil en pause → PLAYING) — après `48e1064` :**
Au reveil a froid, le `click` systeme est delivre pendant que le `PlayerState`
est en `loading` (checkpoint encore en reconstruction). `onCommand(play)`
ignorait tout statut != `paused`, donc l'intention etait perdue. Corrigé par :
1. `togglePlayPause()` traite `PlayerStatus.loading` en memorisant
   `_playIntent = true` (reprise differée, appliquée dès `ready`).
2. `_handleCommand` accepte `play` en `paused`/`loading`/`completed`.
Preuve AVD : `am crash` + `keyevent 85` → `state=PLAYING(3)` (pas de
reprise à zéro, écran reste sur le launcher).

**Retour terrain (2026-11-05, téléphone réel Android 16/17) — force-stop :**
après un « Forcer l'arrêt » manuel, le package passe en état `stopped=true`
et Android bloque tous les broadcasts implicites (`MEDIA_BUTTON`) : le
bouton AirPods « ne détecte même pas AnyMusic ». Ce n'est PAS un bug
applicatif — app ouverte, le même bouton répond play/pause. Procédure de
validation Q2 correcte : ouvrir l'app une fois (remet `stopped=false`),
lire, fermer **par swipe** (jamais force-stop), écran éteint, appui play
AirPods → reprise en arrière-plan. Si ça échoue malgré tout, brancher le
téléphone en adb et lire `logcat` + `dumpsys media_session` au moment de
l'appui.

- [x] **Step 4: Mettre à jour le statut de la spec + commit final.**
