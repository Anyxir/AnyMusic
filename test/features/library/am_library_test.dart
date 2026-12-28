// Bibliothèque AnyMusic (rapport §7.2, E-26) : en-tête avec recherche 32×220
// et bascule grille/liste persistée (`am_library_view_mode`).
//
// Bureau : l'en-tête AnyMusic s'ouvre et filtre les deux sections. Mobile :
// disposition existante, inchangée.
import 'dart:ui' show Tristate;

import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/lucid_song_table.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget libraryApp({bool desktop = true}) =>
      appAtWithOverrides('/library', [if (desktop) ...amDesktopOverrides()]);

  shellTest('bureau : l\'en-tête AnyMusic est présent (recherche + bascule)', (
    t,
  ) async {
    await t.pumpWidget(libraryApp());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('am-library-header')), findsOneWidget);
    expect(find.byKey(const Key('am-search-field')), findsOneWidget);
    expect(find.byKey(const Key('am-library-grid')), findsOneWidget);
    expect(find.byKey(const Key('am-library-list')), findsOneWidget);

    // Champ de recherche : 32 × 220 (rapport §6.6).
    final size = t.getSize(find.byKey(const Key('am-search-field')));
    expect(size.height, 32);
    expect(size.width, 220);
    expect(t.takeException(), isNull);
  });

  shellTest('mobile : aucun en-tête AnyMusic', (t) async {
    await t.pumpWidget(libraryApp(desktop: false));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('am-library-header')), findsNothing);
    expect(t.takeException(), isNull);
  });

  shellTest('la recherche filtre les sections', (t) async {
    await t.pumpWidget(libraryApp());
    await t.pumpAndSettle();

    // Sans donnée, la recherche ne casse rien : l'état vide reste honnête.
    await t.enterText(find.byKey(const Key('am-search-field')), 'zzz');
    await t.pumpAndSettle();

    expect(find.byKey(const Key('library-empty')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('la bascule grille/liste est persistée', (t) async {
    await t.pumpWidget(libraryApp());
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('am-library-grid')));
    await t.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(amLibraryViewModeKey), 'grid');

    // La sémantique annonce l'état actif (jamais la couleur seule).
    final semantics = t.getSemantics(
      find.byKey(const Key('am-library-grid')),
    );
    expect(semantics.flagsCollection.isSelected, Tristate.isTrue);
    expect(t.takeException(), isNull);
  });
  for (final grid in [false, true]) {
    shellTest('bureau : titres en ${grid ? 'cartes' : 'tableau'} Lucid, le '
        'clic lit la section', (t) async {
      t.view.physicalSize = const Size(1440, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(libraryApp());
      await t.pumpAndSettle();
      final container = ProviderScope.containerOf(
        t.element(find.byType(LibraryScreen)),
      );
      final playlists = container.read(playlistsControllerProvider.notifier);
      for (final id in ['a', 'b']) {
        await playlists.toggleLike(
          Song(id: id, title: 'Titre $id', artists: const ['Artiste']),
        );
      }
      if (grid) await t.tap(find.byKey(const Key('am-library-grid')));
      await t.pumpAndSettle();

      final items = find.descendant(
        of: find.byType(LibraryScreen),
        matching: find.byType(grid ? LucidMediaCard : LucidSongRow),
      );
      expect(items, findsNWidgets(2));
      expect(
        find.descendant(
          of: find.byType(LibraryScreen),
          matching: find.byType(SongTile),
        ),
        findsNothing,
      );
      await t.tap(items.last);
      await t.pump(const Duration(milliseconds: 100));
      final player = container.read(playerControllerProvider);
      expect(player.queue, hasLength(2));
      expect(player.currentIndex, 1);
      expect(t.takeException(), isNull);
    });
  }
}
