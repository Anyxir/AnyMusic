// Clavier ouvert sur téléphone : la page va jusqu'au clavier (la hauteur du
// mini-lecteur et des onglets n'est pas retirée en plus) et les feuilles de
// saisie restent entièrement visibles.
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

const _screen = Size(360, 740);
const _keyboard = 295.0;
const _keyboardTop = 740 - _keyboard;

void main() {
  Future<void> open(WidgetTester t, String location) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = _screen;
    addTearDown(t.view.reset);
    await t.pumpWidget(appAt(location));
    await t.pumpAndSettle();
    final container = ProviderScope.containerOf(
      t.element(find.byKey(const Key('shell-content'))),
    );
    await container
        .read(playerControllerProvider.notifier)
        .playSong(const Song(id: 's', title: 'Titre', artists: ['Artiste']));
    await t.pumpAndSettle();
  }

  Future<void> showKeyboard(WidgetTester t) async {
    t.view.viewInsets = const FakeViewPadding(bottom: _keyboard);
    await t.pumpAndSettle();
  }

  shellTest('la page descend jusqu au clavier, mini-lecteur compris', (
    t,
  ) async {
    await open(t, '/search');
    final content = find.byKey(const Key('shell-content'));
    final before = t.getRect(content);
    expect(
      before.bottom,
      closeTo(t.getRect(find.byKey(const Key('mini-player'))).top, 16),
    );

    await showKeyboard(t);
    expect(t.getRect(content).bottom, _keyboardTop);
    expect(
      t
          .getRect(find.text('Cherchez un titre, un artiste ou une playlist.'))
          .bottom,
      lessThanOrEqualTo(_keyboardTop),
    );

    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(t.getRect(content), before);
    expect(t.takeException(), isNull);
  });

  shellTest('importer : feuille visible au-dessus du clavier, icône centrée', (
    t,
  ) async {
    await open(t, '/playlists');
    await t.tap(find.byKey(const Key('playlists-import')));
    await t.pumpAndSettle();
    await showKeyboard(t);

    final field = find.widgetWithText(TextField, 'https://...');
    final button = find.widgetWithText(FilledButton, 'Importer');
    expect(t.getRect(field).top, greaterThan(0));
    expect(t.getRect(button).bottom, lessThanOrEqualTo(_keyboardTop));
    expect(button.hitTestable(), findsOneWidget);
    final icon = find.descendant(
      of: field,
      matching: find.byIcon(MingCuteIcons.linkLine),
    );
    expect(
      t.getCenter(icon).dy,
      closeTo(t.getCenter(field).dy, 1),
      reason: 'icône du lien au milieu du champ',
    );
    expect(t.takeException(), isNull);
  });

  shellTest('créer : nom et boutons visibles au-dessus du clavier', (t) async {
    await open(t, '/playlists');
    await t.tap(find.byKey(const Key('playlists-create')));
    await t.pumpAndSettle();
    await showKeyboard(t);

    final field = find.byKey(const Key('playlist-name-field'));
    final confirm = find.byKey(const Key('playlist-name-confirm'));
    expect(t.getRect(field).top, greaterThan(0));
    expect(t.getRect(confirm).bottom, lessThanOrEqualTo(_keyboardTop));
    expect(field.hitTestable(), findsOneWidget);
    expect(confirm.hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
