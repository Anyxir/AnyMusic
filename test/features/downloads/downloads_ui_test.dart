// Tests widget de la feature téléchargements (Phase D, tâche 4 + T5 refonte
// 2026-10-20) : bouton par morceau (cinq états : idle / téléchargement avec
// barre + pourcentage + annulation / file queued / succès avec suppression /
// échec avec message lisible, cible ≥ 44 px, sémantique) et écran de gestion
// (liste, suppression, espace utilisé, état vide explicite). Largeurs
// 360 / 800 / 1440 px sans débordement, `disableAnimations` honoré, jetons du
// design system seule source de style.
//
// Montage = production : vrai thème AnyMusic, dépôt surchargé par un faux
// (aucun fichier réel, aucun réseau).
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_button.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../../shared/find_icon.dart';

import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';

import 'package:anymusic/features/player/player_controller.dart';
import '../player/fake_playback_engine.dart' show FakePlaybackEngine;
import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository, kSongB, kTrack, kTrackB;

const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

Widget _harness(DownloadRepository repository, Widget child) => ProviderScope(
  overrides: [
    downloadsRepositoryProvider.overrideWithValue(repository),
    // La page lance la lecture des titres.
    playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
    // Le menu ⋮ demande si le morceau est déjà aimé.
    playlistsControllerProvider.overrideWith(_NoPlaylists.new),
  ],
  child: app(child),
);

class _NoPlaylists extends PlaylistsNotifier {
  @override
  PlaylistsState build() => const PlaylistsState();
}

void main() {
  group('bouton de téléchargement', () {
    testWidgets(
      'état initial : libellé « Télécharger », rôle button, cible ≥ 44 px',
      (t) async {
        await t.pumpWidget(
          _harness(FakeDownloadRepository(), const DownloadButton(song: kSong)),
        );

        final label = find.text('Télécharger');
        expect(label, findsOneWidget);
        expect(
          t.getSize(find.byKey(const Key('download-button'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'cible tactile ≥ 44 px',
        );
        final semantics = t.getSemantics(
          find.byKey(const Key('download-button-semantics')),
        );
        expect(
          semantics.flagsCollection.isButton,
          isTrue,
          reason: 'rôle button',
        );
        expect(
          semantics.label,
          contains('Skyfall'),
          reason: 'libellé = action + morceau',
        );
        // Jetons de mesure (correction de la revue T5, tâche 7) : l'icône
        // d'action lit sa taille dans les jetons, jamais une constante.
        final tokens = AnymusicTokens.of(
          t.element(find.byKey(const Key('download-button'))),
        );
        final actionIcon = t.widget<AppIcon>(
          find
              .descendant(
                of: find.byKey(const Key('download-button')),
                matching: find.byType(AppIcon),
              )
              .first,
        );
        expect(actionIcon.fontSize, tokens.iconAction);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'tap : état downloading explicite (barre + annulation), puis succès',
      (t) async {
        // Dépôt dont le téléchargement ne se termine jamais tout seul : le
        // test contrôle la libération.
        var release = false;
        final repository = FakeDownloadRepository()
          ..onDownloadAsync = (song, {cancelToken, onProgress}) async {
            while (!release) {
              await Future<void>.delayed(Duration.zero);
            }
            return const Ok<DownloadedTrack, Failure>(kTrack);
          };
        await t.pumpWidget(
          _harness(repository, const DownloadButton(song: kSong)),
        );

        await t.tap(find.byKey(const Key('download-button')));
        await t.pump();

        // Aucun Content-Length publié : barre indéterminée + annulation, et
        // l'ancien bouton a disparu — jamais deux cibles superposées.
        expect(
          find.byKey(const Key('download-progress-bar')),
          findsOneWidget,
          reason: 'barre de progression de l’état downloading',
        );
        expect(
          find.byKey(const Key('download-cancel')),
          findsOneWidget,
          reason: 'annulation toujours disponible pendant le transfert',
        );
        expect(
          find.byKey(const Key('download-button')),
          findsNothing,
          reason: 'l’ancienne cible « Télécharger » n’est plus affichée',
        );
        final cancelSemantics = t.getSemantics(
          find.byKey(const Key('download-cancel-semantics')),
        );
        expect(cancelSemantics.flagsCollection.isButton, isTrue);
        expect(
          cancelSemantics.label,
          'Annuler le téléchargement de Skyfall',
          reason: 'libellé = action + morceau (jamais la couleur seule)',
        );

        release = true;
        await t.pumpAndSettle();

        expect(
          find.text('Téléchargé'),
          findsOneWidget,
          reason: 'état succès explicite',
        );
        expect(findIcon(MingCuteIcons.checkCircleLine), findsOneWidget);
        expect(repository.downloads, [kSong]);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'progression réelle : « 42 % » et barre calée sur la fraction',
      (t) async {
        final gate = Completer<void>();
        final repository = FakeDownloadRepository()
          ..onDownloadAsync = (song, {cancelToken, onProgress}) async {
            // Progression lue via select : la publication passe par le
            // contrôleur (throttle), l'UI n'invente jamais un pourcentage.
            onProgress?.call(
              const DownloadProgress(receivedBytes: 420, totalBytes: 1000),
            );
            await gate.future;
            return const Ok<DownloadedTrack, Failure>(kTrack);
          };
        await t.pumpWidget(
          _harness(repository, const DownloadButton(song: kSong)),
        );

        await t.tap(find.byKey(const Key('download-button')));
        await t.pump();

        expect(
          find.text('42 %'),
          findsOneWidget,
          reason: 'pourcentage affiché (au changement de pourcent)',
        );
        expect(
          t
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('download-progress-bar')),
              )
              .value,
          closeTo(0.42, 0.001),
          reason: 'barre calée sur fraction reçue/total',
        );
        // Hauteur de la barre : jeton mesuré, jamais une constante locale
        // (correction de la revue T5, tâche 7).
        expect(
          t
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('download-progress-bar')),
              )
              .minHeight,
          AnymusicTokens.of(
            t.element(find.byKey(const Key('download-progress-bar'))),
          ).progressBarHeight,
        );

        gate.complete();
        await t.pumpAndSettle();
        expect(find.text('Téléchargé'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'annulation : appelle cancelDownload, retour à idle, jamais failed',
      (t) async {
        final repository = FakeDownloadRepository()
          ..onDownloadAsync = (song, {cancelToken, onProgress}) async {
            while (cancelToken?.isCancelled != true) {
              await Future<void>.delayed(Duration.zero);
            }
            return const Err<DownloadedTrack, Failure>(
              DownloadFailure(DownloadFailureReason.cancelled),
            );
          };
        await t.pumpWidget(
          _harness(repository, const DownloadButton(song: kSong)),
        );

        await t.tap(find.byKey(const Key('download-button')));
        await t.pump();
        expect(find.byKey(const Key('download-cancel')), findsOneWidget);

        await t.tap(find.byKey(const Key('download-cancel')));
        await t.pumpAndSettle();

        expect(
          find.text('Télécharger'),
          findsOneWidget,
          reason: 'une annulation remet à idle',
        );
        expect(
          find.textContaining('annulé'),
          findsNothing,
          reason: 'aucun échec publié pour une annulation volontaire',
        );
        expect(repository.downloads, [kSong]);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('file : le morceau en queue affiche « En attente »', (t) async {
      final gate = Completer<void>();
      final repository = FakeDownloadRepository()
        ..onDownloadAsync = (song, {cancelToken, onProgress}) async {
          await gate.future;
          return const Ok<DownloadedTrack, Failure>(kTrack);
        };
      await t.pumpWidget(
        _harness(repository, const DownloadButton(song: kSongB)),
      );
      final container = ProviderScope.containerOf(
        t.element(find.byType(DownloadButton)),
      );

      // File à deux morceaux : kSong transfert courrant, kSongB en queue.
      // File à deux morceaux : kSong transfert courant, kSongB en queue.
      container.read(downloadsControllerProvider.notifier).downloadAll([
        kSong,
        kSongB,
      ]);
      await t.pump();

      expect(
        find.text('En attente'),
        findsOneWidget,
        reason: 'état queued explicite',
      );

      gate.complete();
      await t.pumpAndSettle();
    });

    testWidgets('état downloaded : mention + suppression possible', (t) async {
      final repository = FakeDownloadRepository()..tracks = const [kTrack];
      await t.pumpWidget(
        _harness(
          repository,
          const DownloadButton(song: kSong, showRemove: true),
        ),
      );
      final container = ProviderScope.containerOf(
        t.element(find.byType(DownloadButton)),
      );
      await container.read(downloadsControllerProvider.notifier).load();
      await t.pump();

      expect(find.text('Téléchargé'), findsOneWidget);
      expect(
        find.byKey(const Key('download-remove')),
        findsOneWidget,
        reason: 'suppression accessible depuis l’état téléchargé',
      );

      await t.tap(find.byKey(const Key('download-remove')));
      await t.pumpAndSettle();

      expect(repository.removes, [kSong.id]);
      expect(find.text('Télécharger'), findsOneWidget, reason: 'retour à idle');
    });

    testWidgets('échec : message lisible + réessai', (t) async {
      var fail = true;
      final repository = FakeDownloadRepository()
        ..onDownload = (song) => fail
            ? const Err<DownloadedTrack, Failure>(
                StreamFailure(StreamFailureReason.network),
              )
            : const Ok<DownloadedTrack, Failure>(kTrack);
      await t.pumpWidget(
        _harness(repository, const DownloadButton(song: kSong)),
      );

      await t.tap(find.byKey(const Key('download-button')));
      await t.pumpAndSettle();

      expect(
        find.textContaining('réseau'),
        findsWidgets,
        reason: 'message lisible issu de la table de la feature',
      );
      fail = false;
      await t.tap(find.byKey(const Key('download-button')));
      await t.pumpAndSettle();

      expect(
        find.text('Téléchargé'),
        findsOneWidget,
        reason: 'le réessai réussit',
      );
      expect(t.takeException(), isNull);
    });

    for (final size in const [(360, 640), (800, 900), (1440, 900)]) {
      testWidgets('largeur ${size.$1} px : bouton sans débordement', (t) async {
        t.view.physicalSize = Size(size.$1.toDouble(), size.$2.toDouble());
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);

        await t.pumpWidget(
          _harness(FakeDownloadRepository(), const DownloadButton(song: kSong)),
        );

        expect(find.byKey(const Key('download-button')), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'aucun débordement');
      });
    }

    testWidgets('sous Windows : cibles ≥ 44 px (bouton et suppressions)', (
      t,
    ) async {
      // Condition de production visée (relecture T5, mineur #6) : sous
      // Windows la densité compacte rabaisse un `minimumSize` de 44 px à
      // 36 px mesurés — sous Android (défaut des tests) le thème imposerait
      // déjà `padded` et masquerait la régression.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        // État idle : le bouton « Télécharger ».
        await t.pumpWidget(
          _harness(FakeDownloadRepository(), const DownloadButton(song: kSong)),
        );
        expect(
          t.getSize(find.byKey(const Key('download-button'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'cible ≥ 44 px sous Windows (densité compacte)',
        );

        // État téléchargé : la suppression.
        final repository = FakeDownloadRepository()..tracks = const [kTrack];
        await t.pumpWidget(
          _harness(
            repository,
            const DownloadButton(song: kSong, showRemove: true),
          ),
        );
        final container = ProviderScope.containerOf(
          t.element(find.byType(DownloadButton)),
        );
        await container.read(downloadsControllerProvider.notifier).load();
        await t.pump();
        expect(
          t.getSize(find.byKey(const Key('download-remove'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'suppression ≥ 44 px sous Windows',
        );
        expect(t.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('sous Windows : annulation de l\'état downloading ≥ 44 px', (
      t,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final gated = FakeDownloadRepository()
          ..onDownloadAsync = (song, {cancelToken, onProgress}) async {
            while (cancelToken?.isCancelled != true) {
              await Future<void>.delayed(Duration.zero);
            }
            return const Err<DownloadedTrack, Failure>(
              DownloadFailure(DownloadFailureReason.cancelled),
            );
          };
        await t.pumpWidget(_harness(gated, const DownloadButton(song: kSong)));
        await t.tap(find.byKey(const Key('download-button')));
        await t.pump();
        expect(
          t.getSize(find.byKey(const Key('download-cancel'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'annulation ≥ 44 px sous Windows (densité compacte)',
        );

        // Achève le transfert (annulation) : aucun timer ni future résiduel.
        await t.tap(find.byKey(const Key('download-cancel')));
        await t.pumpAndSettle();
        expect(
          find.text('Télécharger'),
          findsOneWidget,
          reason: 'annulation effective : retour à idle',
        );
        expect(t.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('reduced motion : aucune animation en attente', (t) async {
      await t.pumpWidget(
        _harness(
          FakeDownloadRepository(),
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: DownloadButton(song: kSong),
          ),
        ),
      );

      expect(t.hasRunningAnimations, isFalse);
      expect(t.takeException(), isNull);
    });
  });

  group('écran de gestion', () {
    testWidgets('dépôt vide : état vide explicite, aucun contenu inventé', (
      t,
    ) async {
      await t.pumpWidget(
        _harness(FakeDownloadRepository(), const DownloadsScreen()),
      );
      // L'écran lit le disque au montage : la publication d'état et le
      // rebuild sont deux temps.
      await t.pump();

      expect(find.byKey(const Key('downloads-empty')), findsOneWidget);
      expect(find.byKey(const Key('downloads-item')), findsNothing);
      expect(
        find.textContaining('0 o'),
        findsOneWidget,
        reason: 'espace affiché, jamais omis',
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('liste : titre, artiste, taille, suppression et espace total', (
      t,
    ) async {
      final repository = FakeDownloadRepository()..tracks = const [kTrack];
      await t.pumpWidget(_harness(repository, const DownloadsScreen()));
      final container = ProviderScope.containerOf(
        t.element(find.byType(DownloadsScreen)),
      );
      await container.read(downloadsControllerProvider.notifier).load();
      await t.pump();

      expect(find.byKey(const Key('downloads-item')), findsOneWidget);
      expect(find.text('Skyfall'), findsOneWidget);
      expect(find.textContaining('Adele'), findsOneWidget);
      expect(find.textContaining('320kbps'), findsOneWidget);
      expect(
        find.byKey(const Key('downloads-bytes')),
        findsOneWidget,
        reason: 'espace utilisé affiché',
      );

      await t.tap(find.byKey(const Key('downloads-remove')));
      await t.pumpAndSettle();

      expect(repository.removes, [kTrack.id]);
      expect(
        find.byKey(const Key('downloads-empty')),
        findsOneWidget,
        reason: 'retrait → état vide explicite',
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('menu de rangée E-24 : bouton ⋮, actions réelles', (
      t,
    ) async {
      final repository = FakeDownloadRepository()..tracks = const [kTrack];
      await t.pumpWidget(_harness(repository, const DownloadsScreen()));
      final container = ProviderScope.containerOf(
        t.element(find.byType(DownloadsScreen)),
      );
      await container.read(downloadsControllerProvider.notifier).load();
      await t.pump();

      final menu = find.byKey(const Key('song-tile-menu'));
      expect(menu, findsOneWidget, reason: 'un ⋮ par téléchargement');

      await t.tap(menu);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Lire ensuite'), findsOneWidget);
      expect(find.text('Ajouter à la file d\'attente'), findsOneWidget);
      expect(find.text("J'aime"), findsOneWidget);
      expect(find.text('Ajouter à la playlist'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('sous Windows : suppression de la liste ≥ 44 px', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final repository = FakeDownloadRepository()..tracks = const [kTrack];
        await t.pumpWidget(_harness(repository, const DownloadsScreen()));
        final container = ProviderScope.containerOf(
          t.element(find.byType(DownloadsScreen)),
        );
        await container.read(downloadsControllerProvider.notifier).load();
        await t.pump();

        expect(
          t.getSize(find.byKey(const Key('downloads-remove'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'suppression de la carte ≥ 44 px sous Windows',
        );
        expect(t.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('pression : la suppression est enveloppée AmPressScale', (
      t,
    ) async {
      final repository = FakeDownloadRepository()..tracks = const [kTrack];
      await t.pumpWidget(_harness(repository, const DownloadsScreen()));
      final container = ProviderScope.containerOf(
        t.element(find.byType(DownloadsScreen)),
      );
      await container.read(downloadsControllerProvider.notifier).load();
      await t.pump();

      final remove = find.byKey(const Key('downloads-remove'));
      // `AmPressScale` enveloppe l'`IconButton` : l'`AnimatedScale` est
      // un ANCÊTRE de la cible (clé portée par le bouton).
      final scale = t.widget<AnimatedScale>(
        find.ancestor(of: remove, matching: find.byType(AnimatedScale)).first,
      );
      expect(
        scale.scale,
        1,
        reason: 'repos : aucune compression (E-17 active:scale-0.96)',
      );
      expect(scale.duration, isNot(Duration.zero));
    });

    testWidgets('échec de suppression : rendu en bandeau, jamais silencieux', (
      t,
    ) async {
      // Relecture T5 (important #4) étendue aux téléchargements par
      // homogénéité : le contrôleur publie un échec global de gestion dont
      // la liste reste intacte — sans bandeau, ce retrait raté serait
      // silencieux, alors que les playlists rendent déjà le leur.
      final repository = FakeDownloadRepository()
        ..tracks = const [kTrack]
        ..onRemove = (_) => const Err<bool, Failure>(
          DownloadFailure(DownloadFailureReason.storage),
        );
      await t.pumpWidget(_harness(repository, const DownloadsScreen()));
      final container = ProviderScope.containerOf(
        t.element(find.byType(DownloadsScreen)),
      );
      await container.read(downloadsControllerProvider.notifier).load();
      await t.pump();

      await t.tap(find.byKey(const Key('downloads-remove')));
      await t.pumpAndSettle();

      expect(
        find.byKey(const Key('downloads-item')),
        findsOneWidget,
        reason: 'un échec de retrait ne masque pas la liste',
      );
      expect(
        find.byKey(const Key('downloads-failure')),
        findsOneWidget,
        reason: 'échec rendu en bandeau, jamais silencieux',
      );
      expect(
        find.textContaining('stockage'),
        findsWidgets,
        reason: 'message lisible issu de la table de la feature',
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('échec de lecture : message lisible', (t) async {
      final repository = FakeDownloadRepository()
        ..onList = () => const Err<List<DownloadedTrack>, Failure>(
          DownloadFailure(DownloadFailureReason.storage),
        );
      await t.pumpWidget(_harness(repository, const DownloadsScreen()));
      final container = ProviderScope.containerOf(
        t.element(find.byType(DownloadsScreen)),
      );
      await container.read(downloadsControllerProvider.notifier).load();
      await t.pump();

      expect(find.byKey(const Key('downloads-error')), findsOneWidget);
      expect(
        find.textContaining('stockage'),
        findsWidgets,
        reason: 'message lisible issu de la table de la feature',
      );
      expect(t.takeException(), isNull);
    });

    for (final size in const [(360, 640), (800, 900), (1440, 900)]) {
      testWidgets('largeur ${size.$1} px : écran sans débordement', (t) async {
        t.view.physicalSize = Size(size.$1.toDouble(), size.$2.toDouble());
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);

        final repository = FakeDownloadRepository()..tracks = const [kTrack];
        await t.pumpWidget(_harness(repository, const DownloadsScreen()));
        final container = ProviderScope.containerOf(
          t.element(find.byType(DownloadsScreen)),
        );
        await container.read(downloadsControllerProvider.notifier).load();
        await t.pump();

        expect(find.byKey(const Key('downloads-item')), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'aucun débordement');
      });
    }
  });

  group('file et honnêteté de l écran (refonte T8, étape D)', () {
    /// Dépôt dont le premier transfert peut être **retenu** par le test —
    /// la file est visible de façon déterministe (le reste du parcours est
    /// fidèle : chaque morceau renvoie SA propre piste, jamais celle d'un
    /// autre).
    FakeDownloadRepository gatedRepository(Completer<void> gate) =>
        FakeDownloadRepository()
          ..onDownloadAsync = (song, {cancelToken, onProgress}) async {
            await gate.future;
            return song.id == kSong.id
                ? Ok<DownloadedTrack, Failure>(kTrack)
                : Ok<DownloadedTrack, Failure>(kTrackB);
          };

    testWidgets(
      'file active : indicateur traités/demandés + annulation, sans liste '
      'chargée',
      (t) async {
        final gate = Completer<void>();
        await t.pumpWidget(
          _harness(gatedRepository(gate), const DownloadsScreen()),
        );
        final container = ProviderScope.containerOf(
          t.element(find.byType(DownloadsScreen)),
        );
        unawaited(
          container.read(downloadsControllerProvider.notifier).downloadAll([
            kSong,
            kSongB,
          ]),
        );
        await t.pump();

        // Indicateur réel : traités / demandés, jamais de pourcentage
        // inventé ; visible même quand le dépôt n'a rien publié.
        expect(find.byKey(const Key('downloads-queue')), findsOneWidget);
        expect(
          t.widget<Text>(find.byKey(const Key('downloads-queue-status'))).data,
          'File de téléchargement : 0 sur 2',
        );

        // Annulation : le transfert courant s'arrête, la file se lève,
        // l'indicateur disparaît (jamais un indicateur résiduel).
        await t.tap(find.byKey(const Key('downloads-queue-cancel')));
        gate.complete();
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('downloads-queue')),
          findsNothing,
          reason: 'file levée → indicateur disparu',
        );
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'annulation de la file : rôle button et cible ≥ 44 px sous Windows',
      (t) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          final gate = Completer<void>();
          await t.pumpWidget(
            _harness(gatedRepository(gate), const DownloadsScreen()),
          );
          final container = ProviderScope.containerOf(
            t.element(find.byType(DownloadsScreen)),
          );
          unawaited(
            container.read(downloadsControllerProvider.notifier).downloadAll([
              kSong,
              kSongB,
            ]),
          );
          await t.pump();

          final semantics = t.getSemantics(
            find.byKey(const Key('downloads-queue-cancel-semantics')),
          );
          expect(
            semantics.flagsCollection.isButton,
            isTrue,
            reason: 'rôle button',
          );
          expect(
            t
                .getSize(find.byKey(const Key('downloads-queue-cancel')))
                .shortestSide,
            greaterThanOrEqualTo(44),
            reason: 'cible d annulation ≥ 44 px sous Windows',
          );

          gate.complete();
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets(
      'tuiles de gestion : SongTile complète, qualité · taille, note de '
      'stockage privé',
      (t) async {
        final repository = FakeDownloadRepository()..tracks = const [kTrack];
        await t.pumpWidget(_harness(repository, const DownloadsScreen()));
        final container = ProviderScope.containerOf(
          t.element(find.byType(DownloadsScreen)),
        );
        await container.read(downloadsControllerProvider.notifier).load();
        await t.pump();

        // La tuile commune porte pochette (repli), métadonnées et durée —
        // jamais un tile fait main.
        final item = find.byKey(const Key('downloads-item'));
        expect(item, findsOneWidget);
        expect(
          find.descendant(
            of: item,
            matching: find.byKey(const Key('song-tile')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: item, matching: find.byType(SongTile)),
          findsOneWidget,
        );
        // Qualité · taille réelle du disque, jamais réinventée.
        final tileContent = t.widget<Text>(
          find.descendant(of: item, matching: find.textContaining('320kbps')),
        );
        expect(tileContent.data, contains('4 ko'));
        // Note de stockage privé : l'écran se l'affiche, jamais un
        // disclaimer fantôme.
        expect(
          t.widget<Text>(find.byKey(const Key('downloads-private-note'))).data,
          'Les fichiers restent dans l’espace privé de l’application.',
        );
        expect(t.takeException(), isNull);
      },
    );
  });
}
