# Spec : lecture hors application + réveil a froid depuis les AirPods (Android)

- **Date :** 2026-10-28
- **Statut :** approuvee par l'utilisateur (approche `audio_service`), plan
  10 taches redige — **implementation commitee T1 a T10** sur
  `refonte-liquid-glass`, verification emulateur passee (voir « Statut de
  la livraison »)
- **Statut a la livraison :** implementee (voir plus bas)

## Question de depart

Sur Android, l'utilisateur ferme l'application, met ses AirPods et appuie sur le
bouton de lecture : **de la musique doit demarrer en arriere-plan**, exactement
comme Spotify, avec la playlist entiere rappellee — pas seulement le morceau
courant. L'ecran ne doit pas s'ouvrir tout seul ; une notification de controle
médias (avec boutons precedent/suivant) doit apparaitre.

## Intention

Le lecteur devient un **service audio Android** veritable : il survit a la mort
de l'application, gere ses propres commandes systeme (boutons casque,
notification) et se **relance tout seul** depuis un instantane sur disque de la
file d'attente. Le contrôleur Dart reste la source unique de verite de la
lecture : le service l'execute, il ne le duplique pas.

## Succes

- Appuyer sur le bouton play des AirPods alors que l'application est **tuee**
  (processus Android elimine) demarre la lecture de la playlist sauvegardee en
  arriere-plan, sans ouvrir l'ecran.
- Pendant toute la lecture hors-application, la notification de controle affiche
  le morceau courant et permet play/pause/suivant/precedent ; le bouton casque
  fait de meme.
- La playlist entiere (file d'attente, index, position, modes) est restauree,
  pas seulement le titre courant.
- Windows conserve exactement son comportement actuel (SMTC via
  `flutter_media_session`) : aucun regression, aucun changement de contrat.
- `flutter analyze` sans probleme ; suite complete verte ; formatage applique ;
  rien de casse en cours de route.

## Non-objectifs

- Aucun ecran ni activite Android ne doit s'ouvrir automatiquement.
- Pas d'interface de parametrage dediee (permission de notification demandee a
  la premiere lecture).
- Pas d'iOS/macOS ici (aucun appareil de test ; le contrat reste ouvert pour
  plus tard).
- Pas de changement du contrat domaine `MediaSessionPort` (il est deja correct :
  metadata ET commandes).

## Contexte

- Le lecteur est un `PlayerNotifier` unique (`lib/features/player/player_controller.dart`)
  pilotant un `PlayerState` immuable (queue, index, position, repeat, shuffle),
  avec moteur et resolveur injectes (`playbackEngineProvider`,
  `streamResolverProvider`) : ces providers sont deja la couture de test et de
  composition.
- La session systeme actuelle passe par le contrat **pur** `MediaSessionPort`
  (`lib/features/player/media_session_bridge.dart`) et une seule implementation
  de production `FlutterMediaSessionPort`
  (`lib/data/media/flutter_media_session_port.dart`) : metadata/etat vers le
  systeme, commandes systeme de retour en broadcast. Le port est
  **bidirectionnel par conception**.
- Le contrat `PlayerNotifier` possede deja le pont systeme ->
  contôleur (`onSystemCommand` : play/pause/suivant/precedent/seek).
- Aucun service ni receiver Android n'existe dans le manifeste ; le MediaSession
  actuel vit tant bien que mal dans le widget racine, donc il meurt avec
  l'application.

## Approches considerees

1. **Service Kotlin ecrit a la main** (ForegroundService + MediaSession +
   MediaButtonReceiver + pont vers Flutter) : controle total, mais ~400 lignes
   Kotlin a maintenir, pont isole/ordres de grandeur, et tout le schema de
   persistance/relance a reinventer. Rejete (complexite, pas de test possible
   ici).
2. **Relance directe de l'activite** (l'appui casque relance `MainActivity`) :
  bloquee par la restriction Android 12+ sur les lancements d'activites depuis
  l'arriere-plan. Rejete.
3. **`audio_service` (0.18.x)** : le package standard, maintenu, qui fournit le
   service foreground (`foregroundServiceType="mediaPlayback"`), le
   MediaSession, le `MediaButtonReceiver`, la relance apres mort du processus
   (isole d'arriere-plan Dart) et la generation de la notification. Choisi par
   l'utilisateur.

## Decisions

### D1. `audio_service` comme couche service Android — retenu

`audio_service` fournit exactement le perimetre qui manque : service foreground
mediaPlayback, MediaSession, receiver de boutons, relance apres mort de
processus via un isole Dart d'arriere-plan, notification de controle. Le package
est stable (0.18.19) et le standard de l'ecosysteme.

### D2. Le contôleur reste source unique ; le handler l'execute — retenu

`AnyAudioHandler` (nouveau, `lib/data/media/audio_service_handler.dart`)
implemente `AudioHandler` (play/pause/seek/skip/stop/etat) en **deleguant au
contrat `PlayerNotifier`** deja en place (`onSystemCommand` +
`playerControllerProvider`) : aucun deuxieme etat de lecture, aucune logique
dupliquee. Le handler publie aussi `mediaItem` + `playbackState` pour que la
notification reste a jour. Il est construit **sans dependre du widget tree**,
puisque l'isole d'arriere-plan n'a pas de `ProviderScope` d'application.

### D3. Le port Android est remplace, le contrat domaine est conserve — retenu

`MediaSessionPort` (contrat pur) ne change pas. Sur Android, l'implementation
devient `AudioServicePort` (nouveau, `lib/data/media/audio_service_port.dart`)
qui traduit `setTrack`/`setPlaybackState`/`clearTrack` vers les champs
`mediaItem`/`playbackState` du handler, et fait le retour inverse : les
callbacks du handler (play/pause/seek/skip/stop) sont republies dans
`MediaSessionPort.commands`, deja consomme par le contôleur via
`onSystemCommand`. Aucun changement dans `MediaSessionListener` ni dans le
contôleur. Sur Windows, `FlutterMediaSessionPort` (SMTC) reste en place —
choix de l'implementation par plateforme au montage, pas de `if (Platform)`
dans la logique.

### D4. Persistance : un instantane de file unique, ecrit par le service — retenu

Un `PlaybackCheckpoint` (nouveau, `lib/data/persistence/playback_checkpoint.dart`)
serialize `List<Song>` (queue), index, position, repeat, shuffle, et l'instant
`updatedAt`. Stockage SharedPreferences (`audio_queue_v1`), cle et versionnee
(une seule valeur JSON, ecrite **une fois par transition** : changement de
morceau, de file, pause, arret **et seek** — pas a chaque tick de position ;
un seek suivi d'un kill du processus doit restaurer la position visee, sinon
le critere « position restauree » ment). Le service arriere-plan l'ecrit et le
lit ; il est la source du replay. Pas de base Drift ici : une valeur legere,
revocable, sans migration a prevoir.

*(Revue par le builder, point 6 : le seek manquait dans la liste des moments
d'ecriture.)*

### D5. Reconstruction depuis l'instantane : au réveil casque ET au
### relancement de l'app — retenu (étendu par Q3)

L'instantane (`PlaybackCheckpoint`) est la source de toute reconstruction de
file, **deux chemins confondus** (decision Q3) :

1. **Réveil casque** — Android relance le service (appui casque, processus
   tué) : l'isole d'arriere-plan construit `AnyAudioHandler`, qui lit le
   checkpoint, reconstruit la queue dans le `PlayerState` (vide si absent),
   ouvre le morceau courant via le **meme resolveur de flux** (injection
   explicite dans l'isole d'arriere-plan, pas de provider global), puis
   applique la commande recue (play).
2. **Relancement simple de l'app** (sans casque, service déjà mort) : au
   montage, l'isole d'app **relit le checkpoint** et restaure la file du
   contrôleur (index + position), en **pause** — jamais de lecture automatique
   a l'ouverture (l'utilisateur a fermé l'app, il decide quand reprendre).
   C'est le meme `PlaybackCheckpoint` et la meme logique de reconstruction,
   appelee par un autre hote : le code de lecture est unique, seule
   l'initiation differe.

Dans les deux cas, sans checkpoint valide (vide, corrompu, morceau
irresoluble) on **ne fabrique rien** : file vide, aucun crash. La permission
`POST_NOTIFICATIONS` (Android 13+) est demandee une seule fois, a la premiere
lecture, via `audio_service` — jamais au lancement.

### D6. Manifeste + point d'entree — retenu

- `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`
  (SDK 34+), `POST_NOTIFICATIONS` ajoutes au manifeste.
- Service `com.ryanheise.audioservice.AudioService` avec
  `foregroundServiceType="mediaPlayback"`, et `MediaButtonReceiver` pour
  `MEDIA_BUTTON`.
- `MainActivity` herite de `AudioServiceActivity` (requis par le package).
- `AudioService.init(...)` est appele dans `main()` **avant** `runApp`, avec
  l'isole d'arriere-plan declare (`@pragma('vm:entry-point')`).

### D7. `androidStopForegroundOnPause: false` — retenu (revise apres revue)

Contrairement a ce que la spec initiale posait (defaut `true`, « comme
Spotify »), la documentation audio_service est formelle : avec le defaut, un
retour au foreground depuis l'arriere-plan (bouton casque, ecran eteint,
pause puis reprise) peut lever `ForegroundServiceStartNotAllowedException` sur
Android 12+. Le repli documente sans prompt d'optimisation batterie (refuse
ici : pas de UI de parametrage) est `androidStopForegroundOnPause: false` :
le service et sa notification restent au foreground meme en pause. C'est aussi
le comportement Spotify (la notification du morceau en pause reste visible).

### D8. Focus audio et interruptions — portee minimale retenue

« Comme Spotify » implique au minimum : une appelerie ou une notif qui prend
l'audio **met en pause**, et la deconnexion Bluetooth des AirPods **met en
pause** (jamais de lecture qui se poursuit sur le haut-parleur). Wiring
`audio_session` (deja transitive) dans le handler : interruptions ->
pause/relance selon le type, `becomingNoisy` -> pause. Le ducking (baisse de
volume sur notif) et la reprise automatique apres interruption ne sont PAS
dans le perimetre (visee plus tard).

### D9. Windows inchange — retenu

`FlutterMediaSessionPort` reste l'implementation Windows ; `AudioService` est
initialise uniquement sur Android (`defaultTargetPlatform`). La suite de tests
existe deja sur le contrat pur et sur le contôleur : elle continue de tourner
sans plugin ni plateforme.

### D10. Reprise d'état à la réouverture pendant la lecture — retenu (Q1)

Decision Q1 : quand l'app est rouverte **pendant que le service joue
encore**, l'isole d'app **adopte l'etat du service** au lieu de repartir de
zero. Sans cette passation, on aurait deux mondes qui se battent : un
`PlayerNotifier` vierge dans l'app + un moteur media_kit en arriere-plan —
deux lecteurs sur l'audio, et un checkpoint ecrase par une file vide.

Regle de passation (une seule source de maitrise a la fois) :
- **tant que l'app est fermee**, le service (isole d'arriere-plan) est
  maitre : il lit/ecrit le checkpoint et pilote le moteur ;
- **a l'ouverture de l'app**, l'isole d'app devient maitre : elle adopte la
  queue, l'index, la position et le mode (repeat/shuffle) depuis le
  checkpoint, **reprend la lecture en cours** sans coupure audible (meme
  position, pas de re-ouverture qui saute), puis le service lui cede la main
  — son moteur d'arriere-plan est dispose **dans un ordre regle** (jamais
  deux moteurs actifs sur l'audio) ;
- l'ecrivain du checkpoint suit la maitrise : service tant que l'app est
  fermee, app apres adoption (un seul ecrivain, jamais deux qui se marchent
  dessus).

*Point de vigilance pour le plan : l'isole d'app qui adopte une file
« en lecture » doit republier l'etat au contôleur sans re-resoudre le flux ni
re-ouvrir le moteur a zero (sinon coupure audible). C'est le vrai travail de
la tache de passation ; le spike (tache 1) doit le couvrir explicitement.*

## Risques et mitigations

1. **media_kit n'a JAMAIS ete prouve sur Android** (risque principal) : le
   moteur est FFI (libmpv) + canaux de plateforme ; rien ne garantit le
   demarrage hors du moteur d'application, et la lecture Android d'AnyMusic
   n'a encore ete verifiee sur aucun appareil (preuve reportee par decision
   anterieure). Le perimetre « background wake » pose donc une **preuve de
   base en deux etapes** : (a) media_kit lit une URL en foreground sur un
   host Android, puis (b) il la lit dans l'isole d'arriere-plan
   audio_service. *Mitigation : chaque etape est une tache de gate du plan ;
   si (a) echoue, le sujet devient « lecture Android » et non « reveal a
   froid », et le plan s'arrete la ; si (a) passe mais (b) echoue, la porte
   `PlaybackEngine` permet de basculer le seul chemin Android sur
   `just_audio` sans toucher au contôleur.*
2. **Durcissement audio Android 17** : la seule image d'essai disponible est
   Android 17 (API 37), qui introduit de nouvelles restrictions de
   arriere-plan audio (`cmd audio set-enable-hardening`) non couvertes par la
   documentation audio_service actuelle. *Mitigation : le spike se joue sur
   cette image et documente le comportement reel ; si le durcissement casse
   le reveal, c'est un fait de plan (et non une surprise en production).*
   **Versions a garantir (decision Q2) :** l'acceptation formelle se joue sur
   l'AVD Android 17 (la seule dispo ici) — minSdk du projet en dessous,
   targetSdk/compileSdk au niveau Flutter. Le comportement AirPods reels + la
   lecture sur telephone physique restent une **validation utilisateur
   secondaire**, pas une porte du plan.
3. **Deux MediaSession concurrents** : `flutter_media_session` et
   `audio_service` se disputent la session Android. *Mitigation : D3 — sur
   Android, seul `AudioServicePort` est monte ; `FlutterMediaSessionPort`
   n'est plus instancie sur cette plateforme (choix au montage, testable).*
4. **Double definition de l'etat de lecture** : risque de derivе contôleur vs
   service. *Mitigation : D2 — le handler n'a aucun etat propre ; il delegate et
   reflete. Le spike verifie qu'un `play/pause` casque modifie bien le
   `PlayerState` publie par le contôleur.*
5. **Deux moteurs actifs / checkpoint ecrase a la reouverture** : l'isole
   d'app qui redemarre pendant que le service joue encore. *Mitigation : D10 —
   passation reglee (un seul maitre, un seul ecrivain, disposal ordonne du
   moteur d'arriere-plan), couverte explicitement par la tache de passation.*
6. **Consommation batterie / notification persistante** : avec
   `androidStopForegroundOnPause: false` (D7), le service reste au foreground
   meme en pause — le cout est assume au profit de la fiabilite de la reprise.
   *Mitigation : verifie sur l'AVD (duree de vie, absence de ForegroundService
   crash).*
5. **Checkpoint obslete** : morceau supprime de la bibliotheque ou flux
   resolvable plus. *Mitigation : D5 — un echec de resolution au réveil ferme
   le service proprement au lieu de planter ; l'utilisateur relancera depuis
   l'application.*

## Portee des tests

- `PlaybackCheckpoint` : allers-retours JSON (queue, index, position, modes),
  cle/version, checkpoint absent/corrompu -> vide, ecriture coalescee (une
  ecriture par transition, pas par tick). Tests pur Dart.
- `AudioServicePort` : `setTrack`/`setPlaybackState` traduisent vers le handler
  ; commandes handler -> `MediaSessionPort.commands` ; echec du plugin -> avale
  (contrat best-effort, comme `FlutterMediaSessionPort`). Test avec un handler
  factice.
- `AnyAudioHandler` : play/pause/skip/seek deleguent au contrôleur ; le
  checkpoint est ecrit a chaque transition ; le réveil sans checkpoint ferme le
  service. Test en arbre de providers fakes (pas de plugin).
- **Restauration au relancement simple (D5-2)** : un checkpoint valide est
  relue au montage de l'app et restaure la file en pause ; un checkpoint
  absent/corrompu laisse une file vide, aucun crash. Test en arbre de providers.
- **Passation à la réouverture (D10)** : le contrôleur adopte queue/index/
  position/modes depuis le checkpoint **sans re-ouvrir le moteur** (une seule
  `open()`, pas de coupure), et l'ecrivain du checkpoint bascule service -> app.
  Test avec un faux moteur qui compte les `open()`.
- Un test d'integration de **réveil** (processus simule : handler reconstruit
  depuis checkpoint) couvre le chemin critique sans hardware.
- **Spike (tache 1)** : manuel sur **l'AVD Android 17** (decision Q2), steps
  documentes dans le rapport de plan ; hors CI. Le comportement AirPods reels
  est une validation utilisateur secondaire, pas une porte.

## Questions tranchees (2026-10-28, commanditaire)

- **Q1 — reprise d'état à la réouverture** : l'isole d'app **adopte l'état du
  service** (option A, recommandée). **D10**.
- **Q2 — matériel / versions Android** : l'acceptation se joue sur l'**AVD
  Android 17** (`input keyevent` pour les boutons media, verif notification et
  FGS) ; lecture AirPods reels = validation utilisateur secondaire, hors porte
  du plan. **Risques 1-2**.
- **Q3 — restauration au relancement simple (sans casque)** : **oui**, le
  checkpoint est relu au montage de l'app et restaure la file **en pause**
  (jamais de lecture auto a l'ouverture). **D5-2**.

## Question ouverte

### iOS

Le meme `AudioHandler` pourrait servir `audio_session` + MPNowPlaying, mais
aucun appareil de test ici. Visee explicite : plus tard.

## Statut de la livraison

**T1 (spike media_kit en isolat d'arriere-plan) — VERDICT : PASSE** (2026-10-28,
AVD `anymusic` API 37 / Android 17, spike `tool/spike_background_audio.dart`,
APK release, non committé).

Prouves :
- **media_kit s'initialise et JOUE dans l'isole d'arriere-plan** (processus
  `3855` demarre à froid par le service, sans aucune UI) : libs natives
  `media_kit_libs_android_audio attached` + `libmediakitandroidhelper.so ok`,
  `MediaKit.ensureInitialized()` dans `main()` re-appelle en arriere-plan ;
  `[SPIKE] play() isole=#681628086` (isole **different** du premier plan
  `#1025575123`) ; track audio `piid:151 u/pid:10235/3855 state:started
  usage=USAGE_MEDIA 44100`.
- **Durcissement Android 17 : non bloquant** pour le FGS mediaPlayback : track
  `mutedState:none` stable apres 12 s (delai de grace), `isForeground=true
  types=0x00000002`, aucun `AudioHardening ... muted` apres la lecture de
  fond. Les logs `AudioHardening muted` observes concernent des instants SANS
  FGS foreground — le service mediaPlayback (D6/D7) est ce qui exempte la
  lecture.
- **Routage bouton média (actif) : OK** — `keyevent 85` routé vers la session
  d'un service vivant (`KEYCODE_MEDIA_PLAY_PAUSE` → `MEDIA_SESSION_CALLBACK` →
  play en arriere-plan). `play/pause` casque modifie bien l'etat (spec risque).

**Bascule just_audio : NON requise** — media_kit est retenu comme moteur du
chemin arriere-plan.

**Open item transporte vers T10 (routage, NON un probleme media_kit)** :
demontrer le reseau « bouton média → eveil d'un app **totalement mort** » n'a
pas pu se faire fidèlement sous adb sur cet emulateur (pas de `adb root` pour
SIGKILL une app en FGS sans `stopped` ; `force-stop`/`pm clear` mettent
`stopped=true` qui bloque les receivers manifestes ; `am kill` exige l'absence
de FGS donc l'app n'etait plus le dernier media actif). Le mecanisme existe —
`MediaResumeListener`/`ResumeMediaBrowser` (SystemUI) **a essaye** de se
connecter au `AudioService` au bouton media quand le service vivait, echouant
sur `No children` (le spike n'expose aucun contenu navigable). Consequence de
conception pour T3/T9 : le handler doit exposer une **racine navigable + la
file** (children) pour que la reprise systeme trouve a quoi jouer. La
verification de bout en bout reseau mort→reprise se fait en **T10** avec le
vrai handler, puis validation secondaire sur telephone reel + AirPods (Q2).

### Commits (T2 a T10, `refonte-liquid-glass`)

- T2 `23e739c` — dependance `audio_service` + `MainActivity`
  `FlutterFragmentActivity` (porte de la MediaSession) ;
- T3 `fb2daaf` — `AnyAudioHandler` : delegation au contrôleur, aucune copie
  d'etat de lecture ;
- T4 `46e02c1` — `PlaybackCheckpoint` : instantane JSON versionne v1, formes
  illisibles → `null`, jamais d'exception ;
- T5 `db292a1` — `CheckpointWriter` : une ecriture par transition (dont seek,
  D4 revise), jamais par tick ;
- T6 `1bf04b7` — `restoreFromCheckpoint` : file, index, position, modes, en
  pause (D5-2) ;
- T7 `4398548` + `e9b47d6` — focus audio D8 (interruption → pause, jamais de
  reprise auto) ; `AudioServicePort` : notification a jour + commandes
  republiees vers le pont (D3) ;
- T8 `5354ea1` — `AudioService.init` avant `runApp` : service foreground D7,
  entrypoint arriere-plan (pragma `vm:entry-point`, D6) ;
- T9 `d3aa17a` — montage du checkpoint + reconstruction au reveil casque
  (D5/D10) : gate mono-instance `restoreFromCheckpointIfIdle` (montage et
  reveil partagent une seule reconstruction, une seule `open()`), intention
  `play` appliquee apres reconstruction **et** chargement ;
- T10 `48e1064` — correctif constate a la verification : media_kit ignore le
  seek envoye pendant le chargement du flux — la position de reprise est
  desormais reappliquee des que le moteur publie `ready` (annulee si une
  commande utilisateur prend le relais).

Portee verifiee en test (792 verts / 3 skips ; analyze sans objet) :
delegation du handler, publication notification, checkpoint ecrit/relu,
restauration en pause au montage, reveil `play()` → restauration → lecture,
course montage/reveil (une seule `open()`), D10 (une lecture en cours n'est
jamais re-ouverte ni rechargee), re-application du seek de reprise.

### Verification emulateur (T10, AVD `anymusic` API 37, APK release)

- **Lecture + notification (D3/D7)** : session `PLAYING` avec metadata
  (`Skyfall, Adele`) ; mise au fond : la lecture continue ; notification
  `transport` **FOREGROUND_SERVICE** postee sur le channel
  `com.anymusic.anymusic.channel.audio`.
- **Boutons casque (D2)** : `keyevent 85` en arriere-plan → `PAUSED`, puis
  reprise `PLAYING` a 53,7 s (jamais de reprise a zero).
- **Relance de l'app (D5-2)** : file et morceau adopts **en pause** (aucun
  `state:started`, bouton « Lire »), position restauree a 0:59, reprise
  publiee a 67,8 s apres le correctif `48e1064`.

### Q2 résolu — deuxieme symptome (reveil « app morte → bouton casque »)

**Cause racine (H-A) :** au reveil a froid, le `click` systeme est delivre
pendant que le `PlayerState` est en `loading` (reconstruction du checkpoint
en cours, pas encore de morceau). `onCommand(play)` ne voyait que
`paused` → l'intention etait ignoree et perdue ; le controle passait ensuite
en `paused` sans jamais relancer.

**Correctif (3 fichiers, sans regressions) :**
1. `lib/features/player/player_controller.dart` — `togglePlayPause()`
   traite `PlayerStatus.loading` en memorisant `_playIntent = true` (reprise
   differée, appliquée des que le moteur publie `ready`).
2. `lib/features/player/media_session_listener.dart` — `_handleCommand`
   accepte `play` quand le statut est `paused`, `loading` ou `completed`
   (au lieu de `paused` seulement).
3. `lib/data/media/audio_service_handler.dart` — instrumentation temporaire
   retiree (etat propre).

**Preuve (emulateur AVD `anymusic` API 37, APK release) :**
- `am crash` (processus mort) + `input keyevent 85` → processus relancé
  (pid reveillé par `com.ryanheise.audioservice.MediaButtonReceiver`) +
  `state=PlaybackState {state=PLAYING(3), position=...}` : la musique
  repart en lecture, l'ecran reste sur le launcher (D5-1).

**Validation restante (Q2) :** revalidation sur **telephone reel + AirPods**
(decision spec) — le mecanisme et l'ordre de reconstruction sont prouves sur
l'AVD, le comportement bouton physique reel reste une validation secondaire.

**Point bloquant par conception OS (2026-11-05, retour terrain) : le
force-stop.** Apres un « Forcer l'arret » manuel (ou un redemarrage du
telephone tant que l'app n'a pas ete relancee une fois), Android met le
package en etat `stopped=true` et **bloque tous les broadcasts implicites**
— y compris `MEDIA_BUTTON` vers notre `MediaButtonReceiver`. Aucun manifeste
ni code ne peut contourner cela : c'est un choix de securite de l'OS
(« ne jamais relancer automatiquement une app force-stoppee »).
Constat terrain : apres force-stop, le bouton AirPods « ne detecte meme pas
AnyMusic » (le broadcast n'atteint pas le package) ; app ouverte, le meme
bouton repond play/pause. Diagnostic confirme : etat `stopped`, pas un bug
applicatif.

**Procedure de validation utilisateur correcte (Q2) :**
1. Ouvrir AnyMusic **une fois** (remet `stopped=false` — obligatoire apres
   un force-stop ou un reboot) ;
2. lire un morceau ;
3. fermer l'app **par swipe** (multitache) — jamais « Forcer l'arret » ;
4. eteindre l'ecran / verrouiller ;
5. appui **play** sur les AirPods → la lecture doit reprendre en arriere-plan
   (notification + son), sans ouvrir l'ecran (D5-1).

Si l'etape 5 echoue avec l'app simplement swipee (pas force-stoppee), alors
creuser avec le telephone branche en adb : `logcat` au moment de l'appui
(filtrer `MediaButtonReceiver|AudioService|MediaSessionService`) et
`dumpsys media_session` (verifier `mediaButtonReceiver=MBR {...}` et non
`null`).

