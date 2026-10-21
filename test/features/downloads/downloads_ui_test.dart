// Tests widget de la feature téléchargements (Phase D, tâche 4 — exigence 6) :
// bouton par morceau (états idle / téléchargement / succès / échec, cible
// ≥ 44 px, sémantique) et écran de gestion (liste, suppression, espace
// utilisé, état vide explicite). Largeurs 360 / 800 / 1440 px sans
// débordement, `disableAnimations` honoré, jetons du design system seule
// source de style.
//
// Montage = production : vrai thème AnyMusic, dépôt surchargé par un faux
// (aucun fichier réel, aucun réseau).
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_button.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository, kTrack;

const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

Widget _harness(DownloadRepository repository, Widget child) => ProviderScope(
  overrides: [downloadsRepositoryProvider.overrideWithValue(repository)],
  child: app(child),
);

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
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'tap : téléchargement lancé, état downloading affiché puis succès',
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

        expect(
          find.text('Téléchargement…'),
          findsOneWidget,
          reason: 'état downloading explicite',
        );
        final button = t.widget<TextButton>(
          find.byKey(const Key('download-button')),
        );
        expect(
          button.onPressed,
          isNull,
          reason: 'bouton neutralisé pendant le transfert',
        );

        release = true;
        await t.pumpAndSettle();

        expect(
          find.text('Téléchargé'),
          findsOneWidget,
          reason: 'état succès explicite',
        );
        expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
        expect(repository.downloads, [kSong]);
        expect(t.takeException(), isNull);
      },
    );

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
}
