// Câblage media_kit (nouvelle vague 2026-10-23) : le `Player` natif doit
// porter un titre de configuration — c'est lui que Windows expose dans le
// mélangeur / la barre des tâches (SMTC). Sans titre, l'app y figure sous le
// nom du binaire (« anymusic.exe ») ou reste muette.
//
// Le Player n'est jamais instancié en test (libmpv natif, discipline du
// fichier moteur : seul `media_kit_playback_engine.dart` importe media_kit) :
// cette garde lit le source, comme `just_audio_gating_test` lit le pubspec.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _enginePath = 'lib/data/audio/media_kit_playback_engine.dart';

void main() {
  test('le Player media_kit est créé avec le titre AnyMusic', () {
    final source = File(_enginePath).readAsStringSync();

    expect(
      source,
      contains("PlayerConfiguration(title: 'AnyMusic')"),
      reason:
          'le Player doit recevoir PlayerConfiguration(title: AnyMusic) : '
          "c'est ce titre que le mélangeur Windows et le pont média exposent",
    );
    expect(
      source,
      isNot(contains('Player()')),
      reason:
          "un Player() sans configuration laisserait le mélangeur sans nom "
          "(l'apparence « anymusic.exe » ou rien du tout)",
    );
  });
}
