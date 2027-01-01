// Contrat `ControlIcons` (spec retours 2026-10-25, P1 ; migration MingCute + Solar 2026-11-12) :
// TOUTES les icônes de contrôle vivent en `IconData` **const**. Le tree-shaker
// Flutter ne détecte que le pool de constantes du kernel — un symbole référencé
// uniquement dans un ternaire de `build()` est retiré de la police du build
// Windows (constaté : muet et répétition « 1 morceau » rendus vides).
// La déclaration `const IconData x = ControlIcons.y;` ci-dessous est elle-même
// la preuve de contexte const : sans const, ce fichier ne compile plus.
//
// Familles (usage réel mesuré chez AnyMusic, F-01/F-03/E-07) :
// - Solar Outline : transport (shuffle, repeat, repeatOne, previous, next)
// - Solar Outline : volume (volumeOn, volumeOff)
// - MingCute Fill : play/pause (poids visuel), dragHandle
// - SF Symbols (conservés, D9) : windowMinimize, windowMaximize, windowRestore, windowClose
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:solar_icons/solar_icons.dart';

void main() {
  test('glyphes de controle resolvent en contexte const', () {
    const IconData shuffle = ControlIcons.shuffle;
    expect(shuffle, SolarIconsOutline.shuffle);
    expect(ControlIcons.repeatAll, SolarIconsOutline.repeat);
    expect(ControlIcons.repeatOne, SolarIconsOutline.repeatOne);
    expect(ControlIcons.volumeOn, SolarIconsOutline.volumeLoud);
    expect(ControlIcons.volumeOff, SolarIconsOutline.volumeCross);
    expect(ControlIcons.play, MingCuteIcons.playFill);
    expect(ControlIcons.pause, MingCuteIcons.pauseFill);
    expect(ControlIcons.previous, SolarIconsOutline.skipPrevious);
    expect(ControlIcons.next, SolarIconsOutline.skipNext);
  });
}
