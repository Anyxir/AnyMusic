// Bibliothèque Liner (rapport §7.2, E-26) : en-tête avec recherche 32×220
// et bascule grille/liste persistée (`liner_library_view_mode`).
//
// Bureau : l'en-tête Liner s'ouvre et filtre les deux sections. Mobile :
// disposition existante, inchangée.
import 'dart:ui' show Tristate;

import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget libraryApp({bool desktop = true}) =>
      appAtWithOverrides('/library', [if (desktop) ...linerDesktopOverrides()]);

  shellTest('bureau : l\'en-tête Liner est présent (recherche + bascule)', (
    t,
  ) async {
    await t.pumpWidget(libraryApp());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('liner-library-header')), findsOneWidget);
    expect(find.byKey(const Key('liner-search-field')), findsOneWidget);
    expect(find.byKey(const Key('liner-library-grid')), findsOneWidget);
    expect(find.byKey(const Key('liner-library-list')), findsOneWidget);

    // Champ de recherche : 32 × 220 (rapport §6.6).
    final size = t.getSize(find.byKey(const Key('liner-search-field')));
    expect(size.height, 32);
    expect(size.width, 220);
    expect(t.takeException(), isNull);
  });

  shellTest('mobile : aucun en-tête Liner', (t) async {
    await t.pumpWidget(libraryApp(desktop: false));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('liner-library-header')), findsNothing);
    expect(t.takeException(), isNull);
  });

  shellTest('la recherche filtre les sections', (t) async {
    await t.pumpWidget(libraryApp());
    await t.pumpAndSettle();

    // Sans donnée, la recherche ne casse rien : l'état vide reste honnête.
    await t.enterText(find.byKey(const Key('liner-search-field')), 'zzz');
    await t.pumpAndSettle();

    expect(find.byKey(const Key('library-empty')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('la bascule grille/liste est persistée', (t) async {
    await t.pumpWidget(libraryApp());
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('liner-library-grid')));
    await t.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(linerLibraryViewModeKey), 'grid');

    // La sémantique annonce l'état actif (jamais la couleur seule).
    final semantics = t.getSemantics(
      find.byKey(const Key('liner-library-grid')),
    );
    expect(semantics.flagsCollection.isSelected, Tristate.isTrue);
    expect(t.takeException(), isNull);
  });
}
