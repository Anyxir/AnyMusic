// Contrat `ControlIcons` (spec retours 2026-10-25, P1) : TOUTES les icônes de
// contrôle vivent en `IconData` **const**. Le tree-shaker Flutter ne détecte
// que le pool de constantes du kernel — un symbole référencé uniquement dans
// un ternaire de `build()` est retiré de la police du build Windows (constaté
// : muet et répétition « 1 morceau » rendus vides). La déclaration
// `const IconData x = ControlIcons.y;` ci-dessous est elle-même la preuve de
// contexte const : sans const, ce fichier ne compile plus.
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_sficon/flutter_sficon.dart';

void main() {
  test('glyphes de controle resolvent en contexte const', () {
    const IconData shuffle = ControlIcons.shuffle;
    expect(shuffle, SFIcons.sf_shuffle);
    expect(ControlIcons.repeatAll, SFIcons.sf_repeat);
    expect(ControlIcons.repeatOne, SFIcons.sf_repeat_1);
    expect(ControlIcons.volumeOn, SFIcons.sf_speaker_wave_2_fill);
    expect(ControlIcons.volumeOff, SFIcons.sf_speaker_slash_fill);
    expect(ControlIcons.play, SFIcons.sf_play_fill);
    expect(ControlIcons.pause, SFIcons.sf_pause_fill);
    expect(ControlIcons.previous, SFIcons.sf_backward_fill);
    expect(ControlIcons.next, SFIcons.sf_forward_fill);
  });
}
