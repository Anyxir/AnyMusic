// Test d'intégration : openSongRowMenu branche les 4 actions reelles sur
// les providers (Lot I). TDD : ecrit AVANT lib/shared/widgets/song_row_menu.dart.
//
// Verifie que le menu ouvert par la rangee declenche les VRAIES actions :
// file d'attente (playNext / addToQueue) observee sur playerControllerProvider.
// shellTest obligatoire : la composition joueur ouvre une base drift reelle
// (timers de flux), le wrapper demonte l'arbre et consomme les timers.
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

Widget _trigger() => appWithPlayer(
  Builder(
    builder: (context) => ElevatedButton(
      key: const Key('trigger-btn'),
      onPressed: () => openSongRowMenu(
        context,
        song: kSong,
        position: const Offset(200, 200),
        preferBelow: true,
      ),
      child: const Text('Ouvrir'),
    ),
  ),
);

/// Container reel du harnais (ProviderScope de la composition joueur).
ProviderContainer _container(WidgetTester t) => ProviderScope.containerOf(
  t.element(find.byKey(const Key('trigger-btn'))),
);

/// Ouverture du menu : animation bornee, jamais pumpAndSettle (les flux
/// drift replanifient des frames en continu).
Future<void> _openMenu(WidgetTester t) async {
  await t.tap(find.byKey(const Key('trigger-btn')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  group('Intégration : openSongRowMenu → actions reelles', () {
    shellTest('ouvre le menu aux 4 actions AnyMusic', (t) async {
      await t.pumpWidget(_trigger());

      await _openMenu(t);

      expect(find.text('Lire ensuite'), findsOneWidget);
      expect(find.text('Ajouter à la file d\'attente'), findsOneWidget);
      expect(find.text("J'aime"), findsOneWidget);
      expect(find.text('Ajouter à la playlist'), findsOneWidget);
      expect(find.text('Lancer une station'), findsNothing);
      expect(find.text('Partager'), findsNothing);
    });

    shellTest('"Lire ensuite" insere dans la file reelle du lecteur', (
      t,
    ) async {
      await t.pumpWidget(_trigger());

      await _openMenu(t);
      await t.tap(find.text('Lire ensuite'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));

      final queue = _container(t).read(playerControllerProvider).queue;
      expect(
        queue.map((s) => s.id),
        contains(kSong.id),
        reason: 'playNext reel → la file contient le morceau',
      );
    });

    shellTest('"Ajouter à la file" append a la file reelle', (t) async {
      await t.pumpWidget(_trigger());

      await _openMenu(t);
      await t.tap(find.text('Ajouter à la file d\'attente'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));

      final queue = _container(t).read(playerControllerProvider).queue;
      expect(queue.map((s) => s.id), contains(kSong.id));
    });

    shellTest('preferBelow:false ouvre le menu contextuel (clic droit)', (
      t,
    ) async {
      await t.pumpWidget(_trigger());

      final context = t.element(find.byKey(const Key('trigger-btn')));
      openSongRowMenu(
        context,
        song: kSong,
        position: const Offset(200, 200),
        preferBelow: false,
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));

      expect(find.text('Lire ensuite'), findsOneWidget);
    });
  });
}
