// Tests du panneau file d'attente (Liner §6.8 / E-29).
// TDD : écrit AVANT l'implémentation.
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/player_queue_panel.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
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

/// Harnais : faux moteur + contrôleur réel + file d'attente fournie.
List<Override> _harnessOverrides() {
  final engine = FakePlaybackEngine();
  return [
    playbackEngineProvider.overrideWithValue(engine),
  ];
}

void main() {
  group('PlayerQueuePanel — panneau file d\'attente (E-29)', () {
    testWidgets('affiche la file avec hauteur 68px par ligne', (t) async {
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

      // 4 lignes = 4 × 68px
      expect(find.byType(PlayerQueueRow), findsNWidgets(4));
    });

    testWidgets('ligne courante marquée (icône pauseFill via AppIcon)', (t) async {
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

      // Ligne 1 (_b) a l'icône pauseFill via AppIcon (vérifier présence AppIcon avec cet iconData)
      final appIcons = find.byWidgetPredicate((w) => w is AppIcon && w.icon == MingCuteIcons.pauseFill);
      expect(appIcons, findsOneWidget);
    });

    testWidgets('tap sur une ligne appelle onPlayAt', (t) async {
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
                currentIndex: 0,
                onRemove: (index) {},
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) => playedAt = index,
              ),
            ),
          ),
        ),
      ));

      await t.tap(find.text('Set Fire')); // _b
      expect(playedAt, 1);
    });

    testWidgets('bouton retrait (✕) appelle onRemove', (t) async {
      var removed = -1;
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
                onRemove: (index) => removed = index,
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) {},
              ),
            ),
          ),
        ),
      ));

      // Tap sur le bouton de retrait (icône closeLine) de la 3e ligne (index 2)
      final closeIcons = find.byWidgetPredicate((w) => w is AppIcon && w.icon == MingCuteIcons.closeLine);
      expect(closeIcons, findsNWidgets(4));
      await t.tap(closeIcons.at(2));
      expect(removed, 2);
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
                currentIndex: 0,
                onRemove: (index) {},
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) {},
              ),
            ),
          ),
        ),
      ));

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
                currentIndex: 0,
                onRemove: (index) {},
                onReorder: (int oldIndex, int newIndex) {},
                onPlayAt: (index) {},
              ),
            ),
          ),
        ),
      ));

      expect(find.byType(ReorderableDragStartListener), findsNWidgets(3));
    });
  });
}