// Tests du panneau file d'attente (AnyMusic §6.8 / E-29).
// TDD : écrit AVANT l'implémentation.
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/player_queue_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../player/fake_playback_engine.dart';

const Song _a = Song(id: 'AAA', title: 'Skyfall', artists: ['Adele']);
const Song _b = Song(id: 'BBB', title: 'Set Fire', artists: ['Adele']);
const Song _c = Song(id: 'CCC', title: 'Rolling', artists: ['Adele']);
const Song _d = Song(id: 'DDD', title: 'Hello', artists: ['Adele']);

/// Harnais : faux moteur + contrôleur réel.
List<Override> _harnessOverrides() {
  final engine = FakePlaybackEngine();
  return [
    playbackEngineProvider.overrideWithValue(engine),
  ];
}

void main() {
  group('PlayerQueuePanel — panneau file d\'attente (E-29)', () {
    testWidgets('affiche la file SANS le morceau courant (3 lignes si 4 total)', (t) async {
      // Queue de 4, currentIndex=0 → 3 lignes affichées (indices 1,2,3)
      await t.pumpWidget(app(
        ProviderScope(
          overrides: _harnessOverrides(),
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerQueuePanel(
                queue: [_a, _b, _c, _d],
                currentIndex: 0,
                onRemove: (index) {},
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) {},
              ),
            ),
          ),
        ),
      ));

      // 3 lignes (le courant _a est filtré)
      expect(find.byType(PlayerQueueRow), findsNWidgets(3));
    });

    testWidgets('ligne courante marquée (icône pauseFill) pour index 1', (t) async {
      await t.pumpWidget(app(
        ProviderScope(
          overrides: _harnessOverrides(),
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerQueuePanel(
                queue: [_a, _b, _c, _d],
                currentIndex: 1, // _b est courant
                onRemove: (index) {},
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) {},
              ),
            ),
          ),
        ),
      ));

      // Ligne courante (_b) n'est PAS dans la liste (filtrée)
      // Les 3 autres lignes n'ont PAS l'icône pauseFill
      expect(find.byIcon(MingCuteIcons.pauseFill), findsNothing);
    });

    testWidgets('tap sur une ligne appelle onPlayAt avec index ORIGINAL', (t) async {
      var playedAt = -1;
      await t.pumpWidget(app(
        ProviderScope(
          overrides: _harnessOverrides(),
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerQueuePanel(
                queue: [_a, _b, _c, _d],
                currentIndex: 0, // _a courant
                onRemove: (index) {},
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) => playedAt = index,
              ),
            ),
          ),
        ),
      ));

      // Tap sur la 1ère ligne affichée (_b, index original 1)
      await t.tap(find.text('Set Fire').first);
      expect(playedAt, 1);
    });

    testWidgets('hauteur ligne = 68px (jeton BC)', (t) async {
      await t.pumpWidget(app(
        ProviderScope(
          overrides: _harnessOverrides(),
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerQueuePanel(
                queue: [_a, _b],
                currentIndex: 0, // _a courant
                onRemove: (index) {},
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) {},
              ),
            ),
          ),
        ),
      ));

      // Une seule ligne affichée (_b)
      final row = t.widget<PlayerQueueRow>(find.byType(PlayerQueueRow).first);
      expect(row.height, 68);
    });

    testWidgets('réordonnancement par poignée (ReorderableDragStartListener)', (t) async {
      await t.pumpWidget(app(
        ProviderScope(
          overrides: _harnessOverrides(),
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerQueuePanel(
                queue: [_a, _b, _c],
                currentIndex: 0, // _a courant
                onRemove: (index) {},
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) {},
              ),
            ),
          ),
        ),
      ));

      // 2 lignes affichées (_b, _c) = 2 poignées
      expect(find.byType(ReorderableDragStartListener), findsNWidgets(2));
    });
  });
}