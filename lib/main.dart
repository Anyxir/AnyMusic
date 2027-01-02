import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:anymusic/app/composition.dart';
import 'package:anymusic/app/am_background_source.dart';
import 'package:anymusic/app/router.dart';
import 'package:anymusic/app/last_session.dart';
import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/app/shell/desktop/am_floating_window_controls.dart';
import 'package:anymusic/app/shell/desktop/am_metrics.dart';
import 'package:anymusic/app/splash_gate.dart';
import 'package:anymusic/shared/widgets/am_page_background.dart';
import 'package:anymusic/app/window/am_window_config.dart';
import 'package:anymusic/app/window/window_fullscreen.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/app/window/window_title_bar.dart';
import 'package:anymusic/core/toast/am_toast.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/data/audio/media_kit_playback_engine.dart';
import 'package:anymusic/data/audio/media_kit_sound_analyzer.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/media/audio_service_handler.dart';
import 'package:anymusic/data/media/audio_service_port.dart';
import 'package:anymusic/data/media/flutter_media_session_port.dart';
import 'package:anymusic/data/persistence/checkpoint_writer.dart';
import 'package:anymusic/data/persistence/liked_artists_repository.dart';
import 'package:anymusic/data/persistence/playback_checkpoint.dart';
import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/data/covers/offline_videos.dart';
import 'package:anymusic/data/downloads/local_audio_importer.dart';
import 'package:anymusic/data/downloads/listen_free_quality_stream_source.dart';
import 'package:anymusic/data/import/import_wiring.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/remote/motion_artwork_client.dart';
import 'package:anymusic/data/repositories/music_catalog_repository_impl.dart';
import 'package:anymusic/data/repositories/stream_resolver_impl.dart';
import 'package:anymusic/data/window/noop_taskbar_port.dart';
import 'package:anymusic/data/window/taskbar_thumb_port.dart';
import 'package:audio_service/audio_service.dart';
import 'package:anymusic/features/downloads/lifecycle/auto_download_listener.dart';
import 'package:anymusic/features/downloads/lifecycle/download_keep_alive.dart';
import 'package:anymusic/features/downloads/lifecycle/download_toast_listener.dart';
import 'package:anymusic/features/player/canvas/canvas_controller.dart';
import 'package:anymusic/features/player/media_session_listener.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/playback_memory.dart';
import 'package:anymusic/features/mini_player/floating_mini_player.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/player_shortcuts.dart';
import 'package:anymusic/features/player/presentation/music_timeline.dart';
import 'package:anymusic/features/player/smart_shuffle.dart';
import 'package:anymusic/features/player/taskbar_listener.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/core/theme/glass_theme.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/data/downloads/local_file_sync.dart';
import 'package:anymusic/features/devices/device_link.dart';
import 'package:anymusic/features/player/discord_presence.dart';
import 'package:anymusic/sync/sync_feature.dart';
import 'package:anymusic/shared/widgets/smooth_wheel_scroll.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

/// Point d'entrée : composition des dépendances + scope de providers +
/// routeur unique + thème Liquid Glass.
///
/// La composition est délibérément ici (racine) : le vrai catalogue
/// `ListenFreeMusicCatalogRepository` — sur un `http.Client` créé une seule
/// fois et fermé avec le scope — est injecté dans le provider surchargeable
/// de la feature Recherche. La feature ne dépend que des contrats du
/// domaine, et les tests surchargent ce même provider par un faux (jamais
/// de réseau réel en test).
///
/// Phase D, tâche 2 : le lecteur est composé de la même manière —
/// [MediaKitPlaybackEngine] (moteur `media_kit`) derrière
/// `playbackEngineProvider`, `ListenFreeStreamResolver` derrière
/// `streamResolverProvider`. `MediaKit.ensureInitialized()` (via
/// [ensureMediaKitInitialized], idempotent) charge les bibliothèques natives
/// **une seule fois, avant** toute création de `Player` : appelé ici au
/// montage, avant `runApp`. Les tests ne passent jamais par `main()` —
/// ils surchargent les deux providers et n'instancient jamais `media_kit`.
///
/// Phase D, tâche 7 : le même montage rend accessibles les features
/// hors-ligne. Ordre des overrides (documentation du rapport T7) :
/// 1. **recherche** (catalogue réseau sur le client unique) ;
/// 2. **téléchargements** puis **résolveur local-d'abord** — deux overrides
///    étroitement ordonnés : le dépôt local est construit d'abord, le
///    résolveur qui le décore réutilise **la même instance** (les deux
///    proviennent de [buildDownloadOverrides]) ;
/// 3. **playlists** : dépôt Drift sur la base **fichier** ouverte via
///    [fileConnection] dans le dossier de stockage ([buildPlaylistWiring]) ;
/// 4. **synchronisation LAN** : moteur construit sur les **mêmes** dépôts
///    téléchargements/playlists déjà instanciés ([buildSyncOverrides]) — une
///    seule base, un seul index de fichiers ;
/// 5. **moteur audio** : [MediaKitPlaybackEngine], en dernier — indépendant
///    des autres (seul l'ordre interne de 2 est contraint).
/// **Liquid Glass** (tâche 1, refonte 2026-10-20) :
/// `WidgetsFlutterBinding.ensureInitialized()` **avant tout**, puis
/// `await LiquidGlassWidgets.initialize()` (préchauffage des shaders, I/O
/// disque — requiert le binding), puis `LiquidGlassWidgets.wrap(...)`
/// **au-dessus** du scope (`adaptiveQuality`,
/// `respectSystemAccessibility`, `brightnessResolver: Theme.maybeBrightnessOf`
/// pour que le verre suive le `ThemeMode` du `MaterialApp` sombre).
/// Les tests ne passent jamais par `main()` — le harnais les enveloppe avec
/// le même `wrap` en qualité `minimal` (zéro shader).
/// Les hôtes (client HTTP, dossier, base) vivent avant `runApp` : le
/// conteneur des providers est construit **à la main** ici (réveil AirPods,
/// spec D2/T7) et posé via `UncontrolledProviderScope` — il n'est jamais
/// démonté, donc jamais disposer : le client, le moteur et la base durent
/// tant que le processus, ce qui correspond à leur besoin.
///
/// `audio_service` 0.18 relance **ce même `main()`** dans un isolat
/// d'arrière-plan quand le service est créé sans processus (appui casque
/// après mort) — `DartEntrypoint.createDefault()`, route `/` : aucun
/// entrypoint séparé, le montage ci-dessous sert dans les deux rôles. Le
/// pragma documente ce rôle et protège contre tout élagage (spec D6).
@pragma('vm:entry-point')
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiquidGlassWidgets.initialize();
  ensureMediaKitInitialized();
  final httpClient = http.Client();
  final apiClient = ListenFreeApiClient(client: httpClient);
  final storageDirectory = await productionStorageDirectory();
  final downloads = buildDownloadWiring(
    apiClient: apiClient,
    networkResolver: ListenFreeStreamResolver(apiClient),
    storageDirectory: storageDirectory,
  );
  final motionArtwork = MotionArtworkClient(
    client: httpClient,
    maxWidth: defaultTargetPlatform == TargetPlatform.android ? 500 : 700,
  );
  final playlists = buildPlaylistWiring(
    database: AppDatabase(
      fileConnection(
        File('${storageDirectory.path}${Platform.pathSeparator}anymusic.db'),
      ),
    ),
  );
  final navigatorKey = GlobalKey<NavigatorState>();

  // Conteneur de providers monté à la main (réveil AirPods, spec D2/T7) :
  // le handler audio_service vit HORS du widget tree et doit partager le
  // MÊME conteneur que l'UI (le pont publie vers ses canaux, le contrôleur
  // est lu dedans). `ProviderScope` construirait son propre conteneur,
  // inaccessible depuis `main()` : on le construit ici et on pose
  // `UncontrolledProviderScope`, qui ne le démonte pas — durée de vie du
  // processus, jamais démonté en production (les `ref.onDispose` ne sont
  // donc jamais déclenchés : le client HTTP et le moteur durent tant que
  // le processus, ce qui correspond exactement à leur besoin).
  final withWindowTitleBar = Platform.isWindows;
  // Bureau : le chrome AnyMusic (fenêtre frameless, header 50 px, rail 58 px)
  // remplace la barre de titre verre et la coquille Liquid Glass.
  final amDesktop = Platform.isWindows;
  // En mode AnyMusic, le header dessiné par la coquille remplace la barre de
  // titre verre : celle-ci n'est plus posée au-dessus du routeur.
  final withLegacyTitleBar = withWindowTitleBar && !amDesktop;

  // windowManager doit être initialisé AVANT WindowManagerOps (qui s'enregistre
  // comme listener dans son constructeur).
  if (Platform.isWindows) {
    await windowManager.ensureInitialized();
  }

  final prefs = await SharedPreferences.getInstance();

  late final AnyAudioHandler androidHandler;
  final container = ProviderContainer(
    overrides: [
      searchRepositoryProvider.overrideWith((ref) {
        ref.onDispose(httpClient.close);
        return ListenFreeMusicCatalogRepository(apiClient);
      }),
      // Petite vidéo en boucle du morceau (plus légère sur le téléphone).
      canvasFinderProvider.overrideWithValue(motionArtwork.call),
      // Enregistrée avec les morceaux téléchargés.
      offlineVideosProvider.overrideWithValue(
        OfflineVideos(storageDirectory, httpClient, find: motionArtwork.find),
      ),
      // Lecture aléatoire intelligente : suggestions du même catalogue.
      suggestionSourceProvider.overrideWith(
        (ref) => CatalogSuggestions(ref.watch(searchRepositoryProvider)).call,
      ),
      ...downloads.overrides,
      if (defaultTargetPlatform == TargetPlatform.android || Platform.isWindows)
        localAudioImporterProvider.overrideWithValue(
          LocalAudioImporter(downloads.downloads, OfflineCovers.current!),
        ),
      ...playlists.overrides,
      // Artistes aimés : dépôt SharedPreferences réel derrière le contrat
      // domaine — sans lui, le provider domaine qui jette atteint l'UI
      // (PlaylistsGrid / fiche artiste → ErrorWidget gris en release).
      buildLikedArtistsOverride(),
      ...buildSyncOverrides(playlistRepo: playlists.playlists),
      // Lecture passée d'un appareil à l'autre, fichiers ajoutés à la main.
      peerServicesProvider.overrideWith((ref) => ref.watch(deviceLinkProvider)),
      localFileSyncProvider.overrideWithValue(
        LocalFileSync(downloads.downloads, OfflineCovers.current!, prefs),
      ),
      ...buildImportOverrides(httpClient: httpClient),
      soundAnalyzerProvider.overrideWith(
        (ref) => MediaKitSoundAnalyzer(
          downloads: ref.watch(downloadsRepositoryProvider),
          streams: ListenFreeQualityStreamSource(apiClient),
        ),
      ),
      playbackEngineProvider.overrideWith((ref) {
        final engine = MediaKitPlaybackEngine();
        ref.onDispose(engine.dispose);
        return engine;
      }),
      // Pont média système : SMTC Windows (inchangé, spec D9) ; sur
      // Android, la MediaSession d'`audio_service` derrière le même
      // contrat — choix fait AU MONTAGE, la logique ne voit que le
      // contrat (spec D3). La closure est paresseuse : le handler n'est
      // construit qu'après le conteneur, et ce port n'est lu qu'au
      // montage du pont (jamais en test).
      mediaSessionPortProvider.overrideWith(
        (ref) => defaultTargetPlatform == TargetPlatform.android
            ? AudioServicePort(androidHandler)
            : FlutterMediaSessionPort(),
      ),
      // Pont barre des tâches (ITaskbarList3 ThumbBar + titre de
      // fenêtre) : effet de bord best-effort, jamais une condition de
      // lecture. Sous Windows, le port réel ITaskbarList3 ; ailleurs le
      // port neutre — la barre des tâches n'existe pas hors Windows (sans
      // ce port, le placeholder qui lève cassait le premier rendu Android :
      // « fond gris » au démarrage, correction 2026-10-28).
      taskbarPortProvider.overrideWith(
        (ref) => Platform.isWindows ? TaskbarThumbPort() : NoopTaskbarPort(),
      ),
      // Couture de fenêtre (retour 2026-10-25) : lisible uniquement
      // quand la barre est posée — ailleurs le provider par défaut qui
      // jette tient la porte, et rien ne lit la barre. En mode AnyMusic, la
      // couture est lue par le **header** de la coquille (boutons de
      // fenêtre), pas par la barre héritée.
      if (Platform.isWindows)
        windowOpsProvider.overrideWithValue(WindowManagerOps()),
      // Mode bureau AnyMusic : la coquille frameless remplace le chrome
      // Liquid Glass (décision de plateforme, prise au montage).
      if (amDesktop) ...[
        amDesktopModeProvider.overrideWithValue(true),
        // Fond vivant : bureau seulement (batterie sur téléphone).
        ambientMotionProvider.overrideWithValue(true),
      ],
    ],
  );

  // Checkpoint de lecture (spec D4/D5) : les préférences sont lues UNE fois
  // plus haut, partagées par l'écrivain, la restauration au montage et le loader
  // du handler — les deux rôles de l'isolat (app au premier plan, service
  // de réveil) passent par ce même montage.
  // Handler audio_service unique de l'isole — Android uniquement (spec D9 :
  // Windows garde sa SMTC, aucun service). `AudioServiceActivity` réutilise
  // le moteur mis en cache par le réveil : UI et service partagent CE
  // conteneur, un seul `PlayerNotifier` commande le moteur (aucune passation
  // à faire, spec D10). Le réveil casque après mort du processus relance
  // `main()` tel quel dans un isolat d'arrière-plan (`createDefault`) : ce
  // même montage est alors le point d'entrée du service.
  //
  // Enregistrement AVANT `runApp` (spec D6) : les intentions casque sont
  // délivrées dès que le service existe. `androidStopForegroundOnPause:
  // false` (spec D7) : le service et sa notification survivent à la pause —
  // reprise sans `ForegroundServiceStartNotAllowedException` sur Android
  // 12+, et la notification du morceau en pause reste visible (comme
  // Spotify). `androidNotificationOngoing` est volontairement absent : le
  // package l'exige couplé à `stopForegroundOnPause: true`, l'inverse de
  // D7 — l'assert du constructeur l'interdit, et D7 garde déjà la
  // notification. La session audio (D8 : interruption -> pause,
  // becomingNoisy -> pause, jamais de reprise automatique) se configure
  // sans jamais bloquer le démarrage (best-effort).
  if (defaultTargetPlatform == TargetPlatform.android) {
    androidHandler = await AudioService.init(
      // `loadCheckpoint` (spec D5-1) : au réveil casque d'un processus mort,
      // la commande « play » reconstruit la file depuis ce point de reprise
      // — injection à la composition, jamais un appel plugin dans le handler.
      builder: () => AnyAudioHandler(
        container,
        loadCheckpoint: () async => PlaybackCheckpoint.load(prefs),
      ),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.anymusic.anymusic.channel.audio',
        androidNotificationChannelName: 'Lecture audio',
        androidStopForegroundOnPause: false,
      ),
    );
    unawaited(androidHandler.startAudioSession());
    keepDownloadsAlive(container);
  }

  // Checkpoint : l'écrivain observe le contrôleur (spec D4) — sans lui,
  // aucune transition n'est persistée et le prochain réveil n'a rien à
  // reconstruire. La restauration au montage (spec D5-2) reprend la file EN
  // PAUSE : jamais de lecture automatique à l'ouverture. Le gate du
  // contrôleur (`restoreFromCheckpointIfIdle`) la rend sûre même si un
  // réveil casque a déjà lancé la sienne — une seule reconstruction, une
  // seule `open()` (spec D10 : une lecture en cours n'est jamais touchée).
  // Non bloquante : le premier frame n'attend ni le disque ni le moteur.
  // Toutes les minutes, la position de lecture, les réglages d'apparence, la
  // page ouverte et la fenêtre sont réécrits : une coupure brutale ne perd
  // qu'une minute au plus.
  CheckpointWriter(
    container: container,
    prefs: prefs,
    autosaveEvery: const Duration(minutes: 1),
    onAutosave: () async {
      await container.read(lucidAppearanceProvider.notifier).flush();
      final context = navigatorKey.currentContext;
      if (context != null && context.mounted) {
        await saveLastPage(prefs, GoRouter.of(context));
      }
      if (Platform.isWindows) await saveLastWindow(prefs);
    },
  ).start();
  final checkpoint = PlaybackCheckpoint.load(prefs);
  if (checkpoint != null) {
    unawaited(
      container
          .read(playerControllerProvider.notifier)
          .restoreFromCheckpointIfIdle(checkpoint),
    );
  }

  // Fichiers ajoutés à la main : échangés au démarrage et à chaque retour
  // dans l'app, des deux côtés.
  void syncFiles() =>
      container.read(deviceLinkProvider).syncFiles(notify: true).ignore();
  syncFiles();
  AppLifecycleListener(onResume: syncFiles);

  rememberPlayback(container, prefs);
  if (discordAvailable) container.listen(discordPresenceProvider, (_, _) {});

  final lastPage = loadLastPage(prefs);

  // Arbre commun aux deux chemins de lancement ; le chemin Windows ajoute
  // la couture de fenêtre réelle et pose la barre de titre au-dessus du
  // routeur.
  Widget appTree() => LiquidGlassWidgets.wrap(
    adaptiveQuality: true,
    respectSystemAccessibility: true,
    brightnessResolver: Theme.maybeBrightnessOf,
    theme: buildAnymusicGlassTheme(),
    child: UncontrolledProviderScope(
      container: container,
      child: AutoDownloadListener(
        // Toasts de téléchargement (refonte T8) : le listener émet sur le
        // bus AnyMusic, le portail rend dans le builder du MaterialApp.
        child: DownloadToastListener(
          child: SyncInitializer(
            child: MediaSessionListener(
              child: TaskbarListener(
                child: AnymusicApp(
                  showSplash: true,
                  navigatorKey: navigatorKey,
                  initialLocation: lastPage?.$1,
                  pushedLocation: lastPage?.$2,
                  withWindowTitleBar: withLegacyTitleBar,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  if (Platform.isWindows) {
    // Barre de titre système masquée (retour 2026-10-25, P6) : la fenêtre
    // doit être prête AVANT le premier frame, sinon la barre native
    // clignote puis disparaît. `withWindowTitleBar: true` pose la barre en
    // verre et injecte `WindowManagerOps`.
    //
    // Bureau AnyMusic : les dimensions (1200×780, min 1100×705), le fond
    // transparent et l'absence de barre système sont posés **avant** le
    // premier frame — la fenêtre n'apparaît jamais avec l'ancienne taille
    // ni avec la barre native.
    await windowManager.waitUntilReadyToShow(
      amDesktop
          ? amWindowOptions()
          : const WindowOptions(
              titleBarStyle: TitleBarStyle.hidden,
              title: 'AnyMusic',
              center: true,
            ),
    );
    await restoreLastWindow(prefs);
    runApp(appTree());
  } else {
    // Chemin inchangé pour toutes les autres plateformes.
    runApp(appTree());
  }
}

/// Dossier de stockage de l'application : fichiers téléchargés
/// (`downloads.json` + `.mp4`) et base SQLite (`anymusic.db`), au même
/// endroit pour un seul dossier à sauvegarder — **espace privé de
/// l'application** (refonte 2026-10-20, §6) : jamais le stockage public,
/// jamais MediaStore.
///
/// Localisation via `path_provider` :
/// - Android → `/data/user/0/<package>/files/AnyMusic` (app-privé, invisible
///   du gestionnaire de fichiers et des autres apps, aucune permission de
///   stockage) ;
/// - Windows → dossier de support de l'application (sous `%USERPROFILE%`
///   partagé via Roaming/AppData au niveau OS), sous-dossier `AnyMusic`.
///
/// Il n'existe **aucun** repli : un hôte sans implémentation `path_provider`
/// ne peut pas proposer honnêtement un autre emplacement (écrire la base ou
/// les téléchargements ailleurs transformerait un problème d'environnement
/// en perte de données muette) — toute défaillance est remontée typée
/// [StorageInitializationException] et coupe le démarrage avec un message
/// lisible (voir [productionStorageDirectory]).
///
/// Créé au montage, de façon idempotente : `fileConnection` et le dépôt de
/// téléchargements l'attendent ouvert. Les tests n'appellent **pas** cette
/// fonction avec un hôte normal : ceux qui l'éprouvent vérifient l'échec
/// typé, les autres injectent un dossier temporaire.
///
/// Le plugin `path_provider` ne dépend pas du code applicatif : un hôte sans
/// plugin (canal manquant) ou un système de fichiers qui refuse la création
/// du dossier rend le démarrage impossible, car le stockage privé est une
/// condition de lancement. L'échec est remonté **typé**
/// ([StorageInitializationException], cause originale conservée avec sa
/// trace), lisible dans les journaux de crash, au lieu d'une
/// `MissingPluginException` brute dont le message (« No implementation
/// found … ») ne dit rien d'AnyMusic.
Future<Directory> productionStorageDirectory() async {
  Directory directory;
  try {
    final support = await getApplicationSupportDirectory();
    directory = Directory('${support.path}${Platform.pathSeparator}AnyMusic');
    if (!directory.existsSync()) directory.createSync(recursive: true);
  } on MissingPluginException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      StorageInitializationException(error),
      stackTrace,
    );
  } on IOException catch (error, stackTrace) {
    Error.throwWithStackTrace(
      StorageInitializationException(error),
      stackTrace,
    );
  }
  return directory;
}

/// Échec de mise en place du stockage privé au démarrage : cause originale
/// dans [cause], message complet dans tout rapport de crash.
///
/// Typage de la défaillance de [productionStorageDirectory] uniquement : la
/// doctrine « exactement deux error handlers » reste en vigueur — ceci n'est
/// pas un troisième handler, c'est une failure de bootstrap restée typée.
final class StorageInitializationException implements Exception {
  const StorageInitializationException(this.cause);

  /// Erreur originelle (plugin absent, système de fichiers refusant…).
  final Object cause;

  @override
  String toString() =>
      'StorageInitializationException : AnyMusic ne peut pas démarrer sans son '
      'stockage privé (téléchargements + base). Cause : $cause';
}

/// Application AnyMusic — un seul routeur ([AnymusicRouter.create]) derrière
/// `MaterialApp.router`, thème sombre/doré posé une fois pour toutes.
///
/// [showSplash] porte le SplashGate **production only** : `main()` le passe
/// à `true`, le harnais de test ne le fait jamais (les tests doivent rester
/// déterministes — pas de Timer de 600 ms dans les tests d'app complète ;
/// la porte est montée dans le `builder` de `MaterialApp`, contexte sous
/// `AnimatedTheme` (framework garantit Theme.of) avec le `MediaQuery` de la
/// `View` au-dessus — donc jetons et reduced-motion y sont lisibles).
class AnymusicApp extends StatefulWidget {
  const AnymusicApp({
    super.key,
    this.initialLocation,
    this.pushedLocation,
    this.showSplash = false,
    this.navigatorKey,
    this.withWindowTitleBar = false,
  });

  /// Chemin de départ du routeur ; `'/'` = accueil. Sert surtout aux tests
  /// (deep link direct).
  final String? initialLocation;

  /// Page rouverte par-dessus [initialLocation] : le retour y ramène.
  final String? pushedLocation;

  /// Splash in-app au premier démarrage — production seulement.
  final bool showSplash;

  /// Clé du `Navigator` racine, servie au routeur (deep links, pile).
  /// Nulle en test — alors le `Navigator` reste le sien.
  final GlobalKey<NavigatorState>? navigatorKey;

  /// Barre de titre Windows au-dessus du routeur (retour 2026-10-25, P6).
  /// Posée UNIQUEMENT par le gate `Platform.isWindows` de `main()` ;
  /// `false` partout ailleurs — les tests montent l'app sans la barre, et
  /// le provider `windowOpsProvider` qui jette n'est alors jamais lu.
  final bool withWindowTitleBar;

  @override
  State<AnymusicApp> createState() => _AnymusicAppState();
}

class _AnymusicAppState extends State<AnymusicApp> {
  // Une seule instance de routeur pour toute la vie du widget : la créer dans
  // `build()` réinitialiserait la position de navigation à chaque rebuild.
  late final GoRouter _router = AnymusicRouter.create(
    desktop: ProviderScope.containerOf(
      context,
      listen: false,
    ).read(amDesktopModeProvider),
    initialLocation: widget.initialLocation ?? '/',
    navigatorKey: widget.navigatorKey,
  );

  @override
  void initState() {
    super.initState();
    if (widget.pushedLocation case final page?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_router.push(page));
      });
    }
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'AnyMusic',
      debugShowCheckedModeBanner: false,
      theme: buildAnymusicTheme(AnymusicAppearance.standard),
      routerConfig: _router,
      // Exigence de `liquid_glass_widgets` sous MaterialApp : l'app doit
      // fournir un `Material(type: transparency)` — un `Scaffold` opaque
      // ferait planter le rendu du verre au-dessus du fond. Ce Material
      // n'est interposé qu'ici, au-dessus de TOUT — barre de titre
      // comprise : ses `IconButton` ont besoin de ce Material (un InkWell
      // sans Material plante au rendu). En production (`showSplash`), le
      // SplashGate prend place au-dessus du contenu routé.
      builder: (context, child) {
        // _RootAmBackground monté à la racine : Stack derrière l'arbre routé
        final routedTree = widget.withWindowTitleBar
            ? _WindowTitleFadeScaffold(
                content: widget.showSplash && child != null
                    ? SplashGate(child: child)
                    : child ?? const SizedBox.shrink(),
              )
            : Material(
                type: MaterialType.transparency,
                child: widget.showSplash ? SplashGate(child: child!) : child,
              );
        return Consumer(
          // Portail des toasts AnyMusic (E-19..E-21) : viewport `top-44`,
          // max 3, remplacement par id stable — au-dessus du contenu routé
          // et du chrome de fenêtre.
          builder: (context, ref, _) => LucidAppearanceScope(
            appearance: ref.watch(lucidAppearanceProvider),
            child: AmToastPortal(
              bus: ref.watch(amToastBusProvider),
              // Molette fluide pour toutes les listes de l'app.
              child: SmoothWheelScroll(
                child: MiniPlayerHost(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: _RootAmBackground(router: _router),
                      ),
                      Positioned.fill(
                        child: WindowFullscreenKeys(
                          child: PlayerShortcuts(child: routedTree),
                        ),
                      ),
                      // Chrome de fenêtre AnyMusic en superposition : les contrôles
                      // (réduire / agrandir ↔ restaurer / fermer) font partie de la
                      // fenêtre, pas de la coquille — ils doivent survivre aux routes
                      // de haut niveau qui démontent `AmDesktopShell` (la barre
                      // disparaissait en ouvrant un détail, bug 2026-11-18).
                      const Positioned(
                        top: amWindowPillTop,
                        right: amWindowPillRight,
                        child: AmFloatingWindowControls(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Écorce Windows : barre de titre + contenu routé.
///
/// Aucun fondu d'animation (retour 2026-11-18) : réduire, fermer et
/// agrandir sont des opérations natives Windows, jouées par le système.
class _WindowTitleFadeScaffold extends StatelessWidget {
  const _WindowTitleFadeScaffold({required this.content});

  final Widget? content;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const WindowTitleBar(),
          Expanded(child: content ?? const SizedBox.shrink()),
        ],
      ),
    );
  }
}

/// Fond AnyMusic monté à la racine du routeur : suit `amRouteCoverUrlProvider`
/// selon la localisation courante et rend un `AmPageBackground`.
///
/// Utilise un `GoRouterStateNotifier` (provider) pour éviter le rebuild
/// pendant la phase de build causé par `ListenableBuilder` sur le delegate.
class _RootAmBackground extends ConsumerWidget {
  const _RootAmBackground({required this.router});

  final GoRouter router;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = ref.watch(_goRouterLocationProvider(router));
    return AmPageBackground(
      coverUrl: ref.watch(amRouteCoverUrlProvider(location)),
      // Lucid : la pochette du morceau en cours habille toute l'app.
      ambientUrl: ref.watch(
        playerControllerProvider.select((s) => s.song?.coverUrl),
      ),
    );
  }
}

/// Provider qui expose la localisation courante du router sans déclencher
/// de rebuild pendant la phase de build.
final _goRouterLocationProvider = Provider.family<String, GoRouter>((
  ref,
  router,
) {
  // On écoute les changements de route via le stream du router
  final asyncLocation = ref.watch(_goRouterLocationStreamProvider(router));
  return asyncLocation.value ?? visibleLocation(router);
});

/// Stream provider qui émet la localisation à chaque changement de route.
final _goRouterLocationStreamProvider = StreamProvider.family<String, GoRouter>(
  (ref, router) {
    final controller = StreamController<String>.broadcast();
    // GoRouterDelegate extends ChangeNotifier, on peut l'écouter directement
    void listener() {
      if (!controller.isClosed) {
        controller.add(visibleLocation(router));
      }
    }

    router.routerDelegate.addListener(listener);
    ref.onDispose(() {
      router.routerDelegate.removeListener(listener);
      controller.close();
    });
    // Émission initiale
    controller.add(visibleLocation(router));
    return controller.stream;
  },
);
