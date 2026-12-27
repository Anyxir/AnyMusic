// Test d'intégration : openSongRowMenu branche les 4 actions reelles sur
// les providers (Lot I). TDD : ecrit AVANT lib/shared/widgets/song_row_menu.dart.
//
// Verifie que le menu ouvert par la rangee declenche les VRAIES actions :
// file d'attente (playNext / addToQueue) observee sur playerControllerProvider.
// shellTest obligatoire : la composition joueur ouvre une base drift reelle
// (timers de flux), le wrapper demonte l'arbre et consomme les timers.
import 'dart:async';

import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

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
        anchor: const Rect.fromLTWH(200, 200, 40, 40),
      ),
      child: const Text('Ouvrir'),
    ),
  ),
);

/// Container reel du harnais (ProviderScope de la composition joueur).
ProviderContainer _container(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byKey(const Key('trigger-btn'))));

/// Ouverture du menu : animation bornee, jamais pumpAndSettle (les flux
/// drift replanifient des frames en continu).
Future<void> _openMenu(WidgetTester t) async {
  await t.tap(find.byKey(const Key('trigger-btn')));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  group('Intégration : openSongRowMenu → actions reelles', () {
    shellTest('ouvre le menu aux 5 actions AnyMusic', (t) async {
      await t.pumpWidget(_trigger());

      await _openMenu(t);

      expect(find.text('Lire ensuite'), findsOneWidget);
      expect(find.text('Ajouter à la file d\'attente'), findsOneWidget);
      expect(find.text("J'aime"), findsOneWidget);
      expect(find.text('Ajouter à la playlist'), findsOneWidget);
      expect(find.text('Télécharger'), findsOneWidget);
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

    shellTest('un titre aimé propose de le retirer', (t) async {
      await t.pumpWidget(_trigger());
      final playlists = _container(t)
          .read(playlistsControllerProvider.notifier);
      await playlists.toggleLike(kSong);
      await t.pump(const Duration(milliseconds: 50));
      expect(playlists.isLiked(kSong), isTrue);

      await _openMenu(t);
      expect(find.text("J'aime"), findsNothing);
      await t.tap(find.text('Retirer des favoris'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));

      expect(playlists.isLiked(kSong), isFalse);
      expect(find.byKey(const Key('song-menu')), findsNothing);
    });

    shellTest('« Ajouter à la playlist » ouvre la feuille', (t) async {
      await t.pumpWidget(_trigger());

      await _openMenu(t);
      await t.tap(find.text('Ajouter à la playlist'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));

      expect(find.byKey(const Key('song-menu')), findsNothing);
      expect(find.byType(GlassModalSheet), findsOneWidget);
    });

    shellTest('clic à côté et Échap ferment le menu', (t) async {
      await t.pumpWidget(_trigger());

      await _openMenu(t);
      await t.tapAt(const Offset(5, 5));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('song-menu')), findsNothing);

      await _openMenu(t);
      expect(find.byKey(const Key('song-menu')), findsOneWidget);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('song-menu')), findsNothing);
    });
  });

  group('Placement contre l ancre (écran 800 × 600)', () {
    const w = 264.0;
    const h = 237.0;
    for (final (name, anchor, origin) in const [
      (
        'bouton : dessous, bords gauches alignés',
        Rect.fromLTWH(200, 100, 40, 40),
        Offset(200, 144),
      ),
      (
        'bouton à droite : bords droits alignés',
        Rect.fromLTWH(740, 100, 40, 40),
        Offset(780 - w, 144),
      ),
      (
        'bouton en bas : au-dessus',
        Rect.fromLTWH(200, 540, 40, 40),
        Offset(200, 536 - h),
      ),
      (
        'clic droit : au pointeur',
        Rect.fromLTWH(300, 250, 0, 0),
        Offset(300, 250),
      ),
      (
        'clic droit dans le coin : replié vers l intérieur',
        Rect.fromLTWH(790, 590, 0, 0),
        Offset(790 - w, 590 - h),
      ),
    ]) {
      shellTest(name, (t) async {
        await t.pumpWidget(_trigger());
        final context = t.element(find.byKey(const Key('trigger-btn')));
        unawaited(openSongRowMenu(context, song: kSong, anchor: anchor));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));

        expect(
          t.getRect(find.byKey(const Key('song-menu'))),
          origin & songMenuSize,
        );
        expect(songMenuSize, const Size(w, h));
        expect(t.takeException(), isNull);
      });
    }
  });
}
