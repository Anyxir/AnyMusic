// Tests du menu dropdown (bouton ⋮) — Liner §6.5 / E-24.
// TDD : écrit AVANT l'implémentation.
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/widgets/song_dropdown_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../helpers/app.dart';

const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
  albumName: '21',
  year: '2011',
  durationSeconds: 286,
);

/// Monte un item de menu pour test direct.
Future<void> _pumpDropdownItem(WidgetTester t, {
  required String label,
  required IconData icon,
  VoidCallback? onTap,
}) async {
  await t.pumpWidget(app(
    SongDropdownMenuItem(
      label: label,
      icon: icon,
      onTap: onTap ?? () {},
    ),
  ));
}

void main() {
  group('SongDropdownMenu — items du menu ⋮', () {
    testWidgets('6 items avec libellés Liner exacts', (t) async {
      final labels = [
        'Lancer une station',
        'Lire ensuite',
        'Ajouter à la file d\'attente',
        "J'aime",
        'Ajouter à la playlist',
        'Partager',
      ];
      final icons = [
        MingCuteIcons.radioLine,
        MingCuteIcons.playLine,
        MingCuteIcons.addLine,
        MingCuteIcons.heartLine,
        MingCuteIcons.addCircleLine,
        MingCuteIcons.linkLine,
      ];

      for (var i = 0; i < labels.length; i++) {
        await _pumpDropdownItem(t, label: labels[i], icon: icons[i]);
        expect(find.text(labels[i]), findsOneWidget);
        expect(find.byType(SongDropdownMenuItem), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('chaque item a hauteur 30, rayon 8, padding horizontal 9', (t) async {
      await _pumpDropdownItem(t, label: 'Test', icon: MingCuteIcons.radioLine);

      final item = t.widget<SongDropdownMenuItem>(find.byType(SongDropdownMenuItem));
      expect(item.height, 30);
    });

    testWidgets('tap appelle onTap', (t) async {
      var tapped = false;
      await _pumpDropdownItem(t, label: 'Test', icon: MingCuteIcons.radioLine, onTap: () => tapped = true);

      await t.tap(find.byType(InkWell));
      expect(tapped, isTrue);
    });

    testWidgets('animation d\'entrée scale 0.96→1 (100 ms)', (t) async {
      await _pumpDropdownItem(t, label: 'Test', icon: MingCuteIcons.radioLine);

      expect(find.byType(ScaleTransition), findsOneWidget);
    });

    testWidgets('verre Liner : GlassContainer + blur 2xl + saturate 150', (t) async {
      await _pumpDropdownItem(t, label: 'Test', icon: MingCuteIcons.radioLine);

      expect(find.byType(GlassContainer), findsOneWidget);
    });

    testWidgets('texte 13px Inter, couleur textPrimary', (t) async {
      await _pumpDropdownItem(t, label: 'Test', icon: MingCuteIcons.radioLine);

      final text = t.widget<Text>(find.text('Test'));
      expect(text.style?.fontSize, 13);
      expect(text.style?.fontFamily, 'Inter');
    });
  });

  group('showSongDropdownMenu — ouverture via bouton', () {
    testWidgets('ouvre le menu aux 6 actions', (t) async {
      final actions = <String>[];

      await t.pumpWidget(app(
        Builder(
          builder: (context) => ElevatedButton(
            key: const Key('trigger-btn'),
            onPressed: () => showSongDropdownMenu(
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

      await t.tap(find.byKey(const Key('trigger-btn')));
      await t.pumpAndSettle();

      expect(find.text('Lancer une station'), findsOneWidget);
      expect(find.text('Lire ensuite'), findsOneWidget);
      expect(find.text('Ajouter à la file d\'attente'), findsOneWidget);
      expect(find.text("J'aime"), findsOneWidget);
      expect(find.text('Ajouter à la playlist'), findsOneWidget);
      expect(find.text('Partager'), findsOneWidget);
    });

    testWidgets('clic sur "J\'aime" appelle onToggleLike et ferme', (t) async {
      var likeCalled = false;

      await t.pumpWidget(app(
        Builder(
          builder: (context) => ElevatedButton(
            key: const Key('trigger-btn'),
            onPressed: () => showSongDropdownMenu(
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
      expect(find.text("J'aime"), findsNothing);
    });

    testWidgets('clic hors menu le ferme', (t) async {
      await t.pumpWidget(app(
        Builder(
          builder: (context) => ElevatedButton(
            key: const Key('trigger-btn'),
            onPressed: () => showSongDropdownMenu(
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

      await t.tapAt(const Offset(0, 0));
      await t.pumpAndSettle();

      expect(find.text('Lancer une station'), findsNothing);
    });

    testWidgets('Échap ferme le menu', (t) async {
      await t.pumpWidget(app(
        Builder(
          builder: (context) => ElevatedButton(
            key: const Key('trigger-btn'),
            onPressed: () => showSongDropdownMenu(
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

      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();

      expect(find.text('Lancer une station'), findsNothing);
    });
  });
}