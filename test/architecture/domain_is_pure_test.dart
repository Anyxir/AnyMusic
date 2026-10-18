// Garde d'architecture : la couche domaine reste pure.
//
// Tout fichier de lib/domain/ doit être du Dart pur : aucun package:http,
// aucun package:drift, aucun package:flutter, aucun media_kit (le contrat
// PlaybackEngine n'importe que du domaine — l'adaptateur vit dans
// lib/data/audio/). La violation est signalée avec le chemin du fichier
// fautif en `reason`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('aucun fichier de lib/domain/ n\'importe http, drift, flutter ou media_kit', () {
    final files = Directory('lib/domain')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    // Le contrat du moteur de lecture fait partie du domaine : sa présence
    // (et celle de ses modèles) est la preuve que le périmètre est couvert.
    expect(
      files.any((f) => f.path.endsWith('playback_engine.dart')),
      isTrue,
      reason: 'contrat PlaybackEngine absent de lib/domain/',
    );
    expect(
      files.any((f) => f.path.endsWith('player_state.dart')),
      isTrue,
      reason: 'modèle PlayerState absent de lib/domain/',
    );
    for (final f in files) {
      final src = f.readAsStringSync();
      expect(src.contains("package:http/"), isFalse, reason: f.path);
      expect(src.contains('package:drift/'), isFalse, reason: f.path);
      expect(src.contains('package:flutter/'), isFalse, reason: f.path);
      expect(src.contains('package:media_kit/'), isFalse, reason: f.path);
    }
  });
}
