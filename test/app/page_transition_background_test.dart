// Le fond de l'app reste visible pendant tout changement de page : ni aplat noir de la transition Material, ni second fond qui
// démarre sans pochette.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anymusic/shared/widgets/lucid_backdrop.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../helpers/app.dart';

/// Couleur du coin haut gauche, où aucune page ne peint de contenu.
Future<Color> _corner(WidgetTester t) async {
  final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
  final bytes = await t.runAsync(() async {
    final image = await layer.toImage(const Rect.fromLTWH(0, 0, 4, 4));
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data;
  });
  final Uint8List px = bytes!.buffer.asUint8List();
  return Color.fromARGB(px[3], px[0], px[1], px[2]);
}

void main() {
  for (final (target, desktop) in [
    for (final path in ['/player', '/playlist/x', '/artist/x'])
      for (final desktop in [false, true]) (path, desktop),
  ]) {
    final device = desktop ? 'bureau' : 'téléphone';
    shellTest('$device : le fond tient de /library à $target et retour', (
      t,
    ) async {
      t.view.physicalSize = desktop
          ? const Size(1300, 850)
          : const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        appAtWithOverrides('/library', [if (desktop) ...amDesktopOverrides()]),
      );
      await t.pump(const Duration(seconds: 2));
      final before = await _corner(t);
      expect(before.r, greaterThan(0.08), reason: 'lueur dorée du thème');

      final router = GoRouter.of(
        t.element(find.byKey(const Key('shell-content'))),
      );
      Future<void> check(String step) async {
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 50));
          final now = await _corner(t);
          expect(now.r, closeTo(before.r, 0.03), reason: '$step, image $i');
        }
        expect(find.byType(LucidBackdrop), findsOneWidget);
      }

      router.push(target);
      await check('aller');
      router.pop();
      await check('retour');
    });
  }
}
