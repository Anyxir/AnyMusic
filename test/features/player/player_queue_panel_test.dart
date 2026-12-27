// File d'attente : ordre réel de lecture, suggestions signalées, lecture,
// retrait et déplacement.
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/now_playing_panel.dart';
import 'package:anymusic/features/player/presentation/player_queue_panel.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

const _songs = [
  Song(id: 'AAA', title: 'Skyfall', artists: ['Adele']),
  Song(id: 'BBB', title: 'Set Fire', artists: ['Adele']),
  Song(id: 'CCC', title: 'Rolling', artists: ['Adele']),
  Song(id: 'AAA', title: 'Skyfall', artists: ['Adele']),
];

Future<ProviderContainer> _mount(
  WidgetTester t, {
  List<Song> songs = _songs,
  Widget child = const CustomScrollView(slivers: [PlayerQueueSliver()]),
}) async {
  await t.pumpWidget(
    appWithPlayer(
      Material(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 340, height: 580, child: child),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    t.element(find.byType(SizedBox).first),
  );
  await container.read(playerControllerProvider.notifier).setQueue(songs);
  await t.pump();
  return container;
}

List<String> _titles(WidgetTester t) => [
  for (final row in t.widgetList<PlayerQueueRow>(find.byType(PlayerQueueRow)))
    row.song.id,
];

void main() {
  shellTest('affiche la suite, y compris deux fois le même morceau', (t) async {
    await _mount(t);
    expect(_titles(t), ['BBB', 'CCC', 'AAA']);
    expect(t.takeException(), isNull);
  });

  shellTest('en aléatoire : l ordre affiché est celui qui sera joué', (
    t,
  ) async {
    final container = await _mount(t, songs: _songs.take(3).toList());
    final player = container.read(playerControllerProvider.notifier);
    player.setShuffle(true);
    await t.pump();
    final shown = _titles(t);
    expect(shown, hasLength(2));
    await player.next();
    await t.pump();
    expect(container.read(playerControllerProvider).song!.id, shown.first);
    expect(_titles(t), shown.skip(1));
  });

  shellTest('appui : lit ce titre ; croix : retire le bon doublon', (t) async {
    final container = await _mount(t);
    await t.tap(find.byKey(const Key('queue-row-remove')).last);
    await t.pump();
    expect(container.read(playerControllerProvider).queue.map((s) => s.id), [
      'AAA',
      'BBB',
      'CCC',
    ]);
    await t.tap(find.text('Rolling'));
    await t.pump();
    expect(container.read(playerControllerProvider).currentIndex, 2);
    expect(find.text('Rien à suivre pour le moment.'), findsOneWidget);
  });

  shellTest('glisser une ligne vers le bas la déplace', (t) async {
    final container = await _mount(t);
    final drag = await t.startGesture(
      t.getCenter(find.text('Set Fire')),
      kind: PointerDeviceKind.touch,
    );
    await t.pump(kLongPressTimeout + kPressTimeout);
    // Pas à pas, comme un doigt : une ligne de déplacement au total.
    for (var i = 0; i < 14; i++) {
      await drag.moveBy(const Offset(0, kQueueRowHeight / 14));
      await t.pump(const Duration(milliseconds: 30));
    }
    await drag.up();
    await t.pumpAndSettle();
    expect(container.read(playerControllerProvider).queue.map((s) => s.id), [
      'AAA',
      'CCC',
      'BBB',
      'AAA',
    ]);
  });

  shellTest('panneau « À l écoute » : la file est là, avec son compte', (
    t,
  ) async {
    await _mount(t, child: const NowPlayingPanel());
    await t.scrollUntilVisible(
      find.text("File d'attente"),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('now-playing-panel')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('3 titres'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
