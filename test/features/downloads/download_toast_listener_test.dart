// Tests de l'écouteur racine des notifications de téléchargement (refonte
// 2026-10-20, plan T8 étape F ; refonte Liner E-19..E-21) :
// [DownloadToastListener] observe le contrôleur de téléchargements et
// EMET sur le [linerToastBusProvider] — c'est le [LinerToastPortal]
// (viewport `top-44`, max 3, remplacement par id stable) qui rend les fins
// et échecs. Plus de `GlassToast.show` ni d'entrée d'Overlay.
//
// Contrat (décisions 2026-10-20) :
// - une toast de **succès** à la fin d'un téléchargement direct (diff
//   `downloading → downloaded`, le rafraîchissement du dépôt précédant la
//   publication du succès) ;
// - une toast d'**échec** par échec (jamais forgée sur l'annulation) ;
// - la **file** : NE UNE SEULE toast à son achèvement complet (pas une par
//   morceau) ; chaque échec isolé garde sa toast ; l'annulation de la file
//   (ou d'un téléchargement) ne toast JAMAIS ;
// - JAMAIS de toast sur progression ou mise en file.
// L'id de toast est stable : une nouvelle émission REMPLACE la précédente
// (politique « une seule à la fois », portail Liner).
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/toast/liner_toast.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/lifecycle/download_toast_listener.dart';
import 'package:anymusic/core/theme/glass_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Song kSongA = Song(id: 'AAA111', title: 'Skyfall', artists: ['Adele']);
const Song kSongB = Song(id: 'BBB222', title: 'Set Fire', artists: ['Adele']);

/// Dépôt factice piloté par le test : le résultat de [download] est remis
/// en attente d'une complétion (`complete`), et la progression peut être
/// publiée sans finir le transfert.
class ScriptedDownloadRepository implements DownloadRepository {
  /// Sortie de download : Ok / Err / en attente (compléteur ouvert).
  final Map<String, Completer<Result<DownloadedTrack, Failure>>> _pending = {};

  /// Émissions de progression déclenchées volontairement par le test.
  final List<void Function()> _progressHooks = [];

  /// Transferts dont le jeton a été annulé pendant leur exécution.
  final Map<String, DownloadCancelToken> tokens = {};

  @override
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  }) async {
    final completer = Completer<Result<DownloadedTrack, Failure>>();
    _pending[song.id] = completer;
    if (cancelToken != null) tokens[song.id] = cancelToken;
    _progressHooks.add(() {
      if (cancelToken?.isCancelled ?? false) return;
      onProgress?.call(
        const DownloadProgress(receivedBytes: 256, totalBytes: 1024),
      );
    });
    final result = await completer.future;
    _pending.remove(song.id);
    return result;
  }

  /// Le dépôt réagit à l'annulation du jeton de [id] : le transfert est
  /// soldé en échec « cancelled » — comme le vrai dépôt local.
  Future<void> resolveCancelled(String id) async {
    _pending[id]!.complete(
      Err<DownloadedTrack, Failure>(
        DownloadFailure(DownloadFailureReason.cancelled),
      ),
    );
  }

  /// Publie une progression sans terminer le transfert.
  void emitProgress() {
    final run = List.of(_progressHooks);
    _progressHooks.clear();
    for (final hook in run) {
      hook();
    }
  }

  /// Termine [id] en succès.
  void completeSong(String id) {
    _pending[id]!.complete(
      Ok<DownloadedTrack, Failure>(
        DownloadedTrack(
          id: id,
          title: 'x',
          artists: const [],
          localPath: '/tmp/$id.mp4',
          qualityLabel: '320kbps',
          bytes: 1024,
        ),
      ),
    );
  }

  /// Termine [id] en échec.
  void failSong(String id) {
    _pending[id]!.complete(
      Err<DownloadedTrack, Failure>(
        DownloadFailure(DownloadFailureReason.unknown),
      ),
    );
  }

  @override
  Future<Result<DownloadedTrack?, Failure>> find(String id) async =>
      const Ok<DownloadedTrack?, Failure>(null);

  @override
  Future<Result<List<DownloadedTrack>, Failure>> list() async =>
      const Ok<List<DownloadedTrack>, Failure>([]);

  @override
  Future<Result<int, Failure>> bytesUsed() async => const Ok<int, Failure>(0);

  @override
  Future<Result<bool, Failure>> remove(String id) async =>
      const Ok<bool, Failure>(true);
}

void main() {
  Future<void> drainToasts(WidgetTester tester) async {
    // Une toast vit 3 s (minuteur du portail) : laisser les timers finir
    // pour ne rien masquer du test suivant.
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }

  /// Montage : wrap verre (même harnais que les écrans) + MaterialApp ; le
  /// listener émet sur le bus et le [LinerToastPortal] — monté comme dans
  /// le `builder` de l'app — rend les toasts.
  Future<void> mount(
    WidgetTester tester, {
    required ProviderContainer container,
  }) async {
    final bus = container.read(linerToastBusProvider);
    await tester.pumpWidget(
      LiquidGlassWidgets.wrap(
        theme: buildAnymusicGlassTheme(quality: GlassQuality.minimal),
        brightnessResolver: Theme.maybeBrightnessOf,
        child: UncontrolledProviderScope(
          container: container,
          child: DownloadToastListener(
            child: MaterialApp(
              // Portail monté comme dans le `builder` de l'app (contexte
              // sous Directionality/MediaQuery du MaterialApp).
              builder: (context, child) => LinerToastPortal(
                bus: bus,
                child: child ?? const SizedBox.shrink(),
              ),
              home: const Scaffold(body: Text('écran')),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('succès direct : une toast de fin, rien avant la fin', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = ScriptedDownloadRepository();
    final container = ProviderContainer(
      overrides: [downloadsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await mount(tester, container: container);

    // Transfert en cours : faite progresser, AUCUNE toast ne doit sortir.
    unawaited(
      container.read(downloadsControllerProvider.notifier).downloadSong(kSongA),
    );
    await tester.pump();
    repository.emitProgress();
    await tester.pump();
    expect(find.textContaining('Téléchargement'), findsNothing);

    // Fin de transfert : le dépôt se rafraîchit puis publie le succès —
    // la toast arrive exactement là.
    repository.completeSong(kSongA.id);
    await tester.pumpAndSettle();
    expect(find.text('Téléchargement terminé.'), findsOneWidget);
    // Portail Liner (E-21) : la carte sort du viewport `top-44`, pas du
    // bas de l'écran comme l'ancienne toast du package.
    expect(find.byType(LinerToastCard), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(LinerToastCard)).dy,
      44,
      reason: 'viewport E-21 : top-44',
    );
    await drainToasts(tester);
  });

  testWidgets('échec typé : une toast d échec, jamais de succès', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = ScriptedDownloadRepository();
    final container = ProviderContainer(
      overrides: [downloadsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await mount(tester, container: container);

    unawaited(
      container.read(downloadsControllerProvider.notifier).downloadSong(kSongA),
    );
    await tester.pump();
    repository.failSong(kSongA.id);
    await tester.pumpAndSettle();

    expect(find.text('Échec du téléchargement.'), findsOneWidget);
    expect(find.text('Téléchargement terminé.'), findsNothing);
    await drainToasts(tester);
  });

  testWidgets('deux toasts en concurrence : la nouvelle REMPLACE la précédente '
      '(une seule à la fois, jamais empilées)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = ScriptedDownloadRepository();
    final container = ProviderContainer(
      overrides: [downloadsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await mount(tester, container: container);

    // Deux téléchargements directs concurrents (hors file : le diff du
    // listener reste `downloading → downloaded/failed`, `queue == null`).
    unawaited(
      container.read(downloadsControllerProvider.notifier).downloadSong(kSongA),
    );
    await tester.pump();
    unawaited(
      container.read(downloadsControllerProvider.notifier).downloadSong(kSongB),
    );
    await tester.pump();

    // Fin du premier : une toast de succès s'affiche.
    repository.completeSong(kSongA.id);
    await tester.pumpAndSettle();
    expect(find.text('Téléchargement terminé.'), findsOneWidget);

    // Échec du second pendant que la toast de succès vit encore : le
    // portail REMPLACE l'entrée au même id stable — jamais deux toasts
    // empilées pour la feature.
    repository.failSong(kSongB.id);
    await tester.pumpAndSettle();
    expect(
      find.text('Téléchargement terminé.'),
      findsNothing,
      reason: 'la toast remplacée est retirée par le portail au même id',
    );
    expect(find.text('Échec du téléchargement.'), findsOneWidget);
    await drainToasts(tester);
  });

  testWidgets('file de 2 en succès : UNE SEULE toast, jamais une par morceau', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final repository = ScriptedDownloadRepository();
    final container = ProviderContainer(
      overrides: [downloadsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await mount(tester, container: container);

    unawaited(
      container.read(downloadsControllerProvider.notifier).downloadAll(const [
        kSongA,
        kSongB,
      ]),
    );
    await tester.pump();

    // Premier morceau fini (file toujours active) : aucune toast
    // individuelle ne doit sortir.
    repository.completeSong(kSongA.id);
    await tester.pumpAndSettle();
    expect(find.textContaining('Téléchargement'), findsNothing);

    // Fin de file : UNE toast pour les deux.
    repository.completeSong(kSongB.id);
    await tester.pumpAndSettle();
    expect(find.text('Téléchargements terminés : 2 morceaux.'), findsOneWidget);
    expect(find.text('Téléchargement terminé.'), findsNothing);
    await drainToasts(tester);
  });

  testWidgets('mise en file et annulation : jamais une toast', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = ScriptedDownloadRepository();
    final container = ProviderContainer(
      overrides: [downloadsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await mount(tester, container: container);

    unawaited(
      container.read(downloadsControllerProvider.notifier).downloadAll(const [
        kSongA,
        kSongB,
      ]),
    );
    await tester.pump();
    expect(find.textContaining('Téléchargement'), findsNothing);

    // Annulation : le transfert courant et la file retombent à idle —
    // l'utilisateur agit lui-même, l'écran ne lui annonce rien.
    container.read(downloadsControllerProvider.notifier).cancelQueue();
    await tester.pump();
    expect(
      repository.tokens[kSongA.id]?.isCancelled ?? false,
      isTrue,
      reason: 'le jeton du transfert courant a bien été annulé',
    );
    // Le dépôt réagit à l'annulation comme le vrai dépôt local : le
    // transfert soldé « cancelled », la file retombe ensuite.
    unawaited(repository.resolveCancelled(kSongA.id));
    await tester.pumpAndSettle();
    final state = container.read(downloadsControllerProvider);
    expect(state.queue, isNull, reason: 'la file annulée n est plus affichée');
    expect(state.statusOf(kSongA.id), SongDownloadStatus.idle);
    expect(state.statusOf(kSongB.id), SongDownloadStatus.idle);
    expect(find.textContaining('Téléchargement'), findsNothing);
    await drainToasts(tester);
  });
}
