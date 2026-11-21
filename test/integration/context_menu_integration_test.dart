// Test d'intégration : showSongContextMenu ouvre le menu contextuel (Lot E).
// TDD : vérifie l'ouverture réelle via showMenu + Overlay.
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
  albumName: '21',
  year: '2011',
  durationSeconds: 286,
);

void main() {
  group('Intégration : showSongContextMenu → menu contextuel', () {
    testWidgets('ouvre le menu avec 6 actions Liner', (t) async {
      final actions = <String>[];

      await t.pumpWidget(app(
        Builder(
          builder: (context) => ElevatedButton(
            key: const Key('trigger-btn'),
            onPressed: () => showSongContextMenu(
              context: context,
              song: kSong,
              position: const Offset(200, 200),
              onStartStation: () => actions.add('station'),
              onPlayNext: () => actions.add('play_next'),
              onAddToQueue: () => actions.add('add_queue'),
              onToggleLike: () => actions.add('like'),
              onAddToPlaylist: () => actions.add('add_playlist'),
              onShare: () => actions.add('share'),
            ),
            child: const Text('Ouvrir menu'),
          ),
        ),
      ));

      // Clic sur le bouton déclencheur
      await t.tap(find.byKey(const Key('trigger-btn')));
      await t.pumpAndSettle();

      // Le menu popup devrait être ouvert avec les 6 items
      expect(find.text('Lancer une station'), findsOneWidget);
      expect(find.text('Lire ensuite'), findsOneWidget);
      expect(find.text('Ajouter à la file d\'attente'), findsOneWidget);
      expect(find.text("J'aime"), findsOneWidget);
      expect(find.text('Ajouter à la playlist'), findsOneWidget);
      expect(find.text('Partager'), findsOneWidget);
    });

    testWidgets('clic sur "J\'aime" appelle onToggleLike et ferme le menu', (t) async {
      var likeCalled = false;

      await t.pumpWidget(app(
        Builder(
          builder: (context) => ElevatedButton(
            key: const Key('trigger-btn'),
            onPressed: () => showSongContextMenu(
              context: context,
              song: kSong,
              position: const Offset(200, 200),
              onStartStation: () {},
              onPlayNext: () {},
              onAddToQueue: () {},
              onToggleLike: () => likeCalled = true,
              onAddToPlaylist: () {},
              onShare: () {},
            ),
            child: const Text('Ouvrir menu'),
          ),
        ),
      ));

      await t.tap(find.byKey(const Key('trigger-btn')));
      await t.pumpAndSettle();

      await t.tap(find.text("J'aime"));
      await t.pumpAndSettle();

      expect(likeCalled, isTrue);
      // Menu fermé après action
      expect(find.text("J'aime"), findsNothing);
    });

    testWidgets('clic hors menu le ferme', (t) async {
      await t.pumpWidget(app(
        Builder(
          builder: (context) => ElevatedButton(
            key: const Key('trigger-btn'),
            onPressed: () => showSongContextMenu(
              context: context,
              song: kSong,
              position: const Offset(200, 200),
              onStartStation: () {},
              onPlayNext: () {},
              onAddToQueue: () {},
              onToggleLike: () {},
              onAddToPlaylist: () {},
              onShare: () {},
            ),
            child: const Text('Ouvrir menu'),
          ),
        ),
      ));

      await t.tap(find.byKey(const Key('trigger-btn')));
      await t.pumpAndSettle();

      expect(find.text('Lancer une station'), findsOneWidget);

      // Clic hors menu (coin 0,0)
      await t.tapAt(const Offset(0, 0));
      await t.pumpAndSettle();

      expect(find.text('Lancer une station'), findsNothing);
    });

    testWidgets('Échap ferme le menu', (t) async {
      await t.pumpWidget(app(
        Builder(
          builder: (context) => ElevatedButton(
            key: const Key('trigger-btn'),
            onPressed: () => showSongContextMenu(
              context: context,
              song: kSong,
              position: const Offset(200, 200),
              onStartStation: () {},
              onPlayNext: () {},
              onAddToQueue: () {},
              onToggleLike: () {},
              onAddToPlaylist: () {},
              onShare: () {},
            ),
            child: const Text('Ouvrir menu'),
          ),
        ),
      ));

      await t.tap(find.byKey(const Key('trigger-btn')));
      await t.pumpAndSettle();

      expect(find.text('Lancer une station'), findsOneWidget);

      // Simuler touche Échap via RawKeyboard
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();

      expect(find.text('Lancer une station'), findsNothing);
    });
  });
}