// Garde d'architecture : la couche domaine reste pure.
//
// Tout fichier de lib/domain/ doit être du Dart pur : aucun package:http,
// aucun package:drift, aucun package:flutter. La violation est signalée avec
// le chemin du fichier fautif en `reason`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('aucun fichier de lib/domain/ n\'importe http, drift ou flutter', () {
    final files = Directory('lib/domain')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    for (final f in files) {
      final src = f.readAsStringSync();
      expect(src.contains("package:http/"), isFalse, reason: f.path);
      expect(src.contains('package:drift/'), isFalse, reason: f.path);
      expect(src.contains('package:flutter/'), isFalse, reason: f.path);
    }
  });
}
