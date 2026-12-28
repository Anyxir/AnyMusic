// Changer la largeur du panneau garde les bonnes lettres : même image qu'un
// affichage ouvert directement à cette largeur.
import 'dart:ui' as ui;

import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

const _key = Key('capture');

Widget _view(ValueNotifier<double> width) => appWithPlayer(
  Material(
    child: Center(
      child: RepaintBoundary(
        key: _key,
        child: ValueListenableBuilder(
          valueListenable: width,
          builder: (_, value, child) =>
              SizedBox(width: value, height: 300, child: child),
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: LyricsView(
              fontSize: 24,
              lyrics: SongLyrics(
                synced: true,
                lines: [
                  for (final (i, text) in const [
                    'Un ciel gris',
                    'WWW iii lll',
                    'MMM ... jjj',
                  ].indexed)
                    LyricLine(
                      start: Duration(seconds: i * 5),
                      text: text,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

Future<Uint8List> _pixels(WidgetTester t) async {
  // Les planches de lettres se dessinent hors du temps simulé.
  for (var i = 0; i < 12; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await t.pump(const Duration(milliseconds: 200));
  }
  final box = t.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  final bytes = await t.runAsync(() async {
    final image = await box.toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

void main() {
  shellTest('redimensionner garde les lettres', (t) async {
    // La police de test dessine le même carré pour toutes les lettres.
    await t.runAsync(() async {
      for (final font in const ['Outfit', 'Inter']) {
        final loader = FontLoader(font)
          ..addFont(rootBundle.load('assets/fonts/$font-Variable.ttf'));
        await loader.load();
      }
    });
    final width = ValueNotifier<double>(360);
    addTearDown(width.dispose);
    await t.pumpWidget(_view(width));
    final before = await _pixels(t);
    width.value = 420;
    final resized = await _pixels(t);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(_view(width));
    final direct = await _pixels(t);

    expect(before.any((v) => v != 0), isTrue, reason: 'rien de dessiné');
    var different = 0;
    for (var i = 0; i < direct.length; i++) {
      if ((direct[i] - resized[i]).abs() > 24) different++;
    }
    expect(different, lessThan(direct.length ~/ 500));
  });
}
