// Téléchargement titre par titre : l'icône des rangées, l'entrée du menu ⋮,
// la page « Téléchargements » dans la coquille Lucid, et le message de fin.
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/toast/am_toast.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:anymusic/features/downloads/presentation/song_download_action.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:anymusic/shared/widgets/lucid_song_table.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../player/fake_playback_engine.dart' show FakePlaybackEngine;
import 'downloads_controller_test.dart'
    show FakeDownloadRepository, kSongB, kTrack, kTrackB;

void main() {
  testWidgets('icône : télécharger, anneau annulable, échec, coche', (t) async {
    final repository = FakeDownloadRepository();
    var gate = Completer<Result<DownloadedTrack, Failure>>();
    DownloadCancelToken? token;
    void Function(DownloadProgress)? progress;
    repository.onDownloadAsync = (song, {cancelToken, onProgress}) {
      token = cancelToken;
      progress = onProgress;
      return gate.future;
    };
    await t.pumpWidget(
      ProviderScope(
        overrides: [downloadsRepositoryProvider.overrideWithValue(repository)],
        child: app(Center(child: SongDownloadAction(song: kSongB))),
      ),
    );
    final button = find.byKey(const Key('song-download'));
    String tooltip() => t.widget<IconButton>(button).tooltip!;
    final container = ProviderScope.containerOf(t.element(button));

    expect(tooltip(), startsWith('Télécharger'));
    await t.tap(button);
    await t.pump();
    progress!(const DownloadProgress(receivedBytes: 40, totalBytes: 100));
    await t.pump(const Duration(seconds: 1));
    expect(
      t
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      0.4,
    );

    await t.tap(button);
    expect(token!.isCancelled, isTrue);
    gate.complete(
      const Err(DownloadFailure(DownloadFailureReason.cancelled)),
    );
    await t.pumpAndSettle();
    expect(tooltip(), startsWith('Télécharger'));

    gate = Completer()
      ..complete(const Err(DownloadFailure(DownloadFailureReason.unknown)));
    await t.tap(button);
    await t.pumpAndSettle();
    expect(tooltip(), startsWith('Échec : réessayer'));

    repository.tracks = [kTrackB];
    await container.read(downloadsControllerProvider.notifier).load();
    gate = Completer()..complete(Ok(kTrackB));
    await t.tap(button);
    await t.pumpAndSettle();
    expect(tooltip(), 'Disponible hors ligne');
  });

  for (final width in const [620.0, 1100.0]) {
    shellTest('page Lucid, $width px : tableau, suppression', (t) async {
      t.view.physicalSize = Size(width, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final repository = FakeDownloadRepository()..tracks = const [kTrack];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            downloadsRepositoryProvider.overrideWithValue(repository),
            playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
          ],
          child: app(const LucidShellScope(child: DownloadsScreen())),
        ),
      );
      await t.pump();
      await t.pump(const Duration(seconds: 1));

      expect(find.byType(LucidSongRow), findsOneWidget);
      expect(find.byKey(const Key('downloads-play')), findsOneWidget);
      expect(find.textContaining('320kbps'), findsOneWidget);
      expect(find.textContaining('1 titre'), findsOneWidget);

      await t.tap(find.byKey(const Key('downloads-remove')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(repository.removes, [kTrack.id]);
      expect(find.byKey(const Key('downloads-empty')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  // Bogue du 2026-12-25 : texte rouge souligné de jaune, le portail n'ayant
  // ni Material ni Scaffold au-dessus de lui.
  testWidgets('message : jamais le style d alerte de Flutter', (t) async {
    final bus = AmToastBus();
    await t.pumpWidget(
      MaterialApp(
        builder: (context, child) => AmToastPortal(bus: bus, child: child!),
        home: const SizedBox(),
      ),
    );
    var opened = 0;
    bus.emit(
      AmToastEvent(
        id: 'a',
        message: 'Téléchargement terminé.',
        description: 'Skyfall · Adele',
        leading: const ColoredBox(color: Colors.black),
        action: AmToastAction(label: 'Ouvrir', onTap: () => opened++),
      ),
    );
    await t.pumpAndSettle();
    final text = t.widget<RichText>(
      find.descendant(
        of: find.text('Téléchargement terminé.'),
        matching: find.byType(RichText),
      ),
    );
    final style = text.text.style!;
    expect(style.decoration ?? TextDecoration.none, TextDecoration.none);
    expect(style.color, isNot(const Color(0xD0FF0000)));

    await t.tap(find.text('Ouvrir'));
    await t.pumpAndSettle();
    expect(opened, 1);
    expect(find.byType(AmToastCard), findsNothing, reason: 'agir le ferme');
  });
}
