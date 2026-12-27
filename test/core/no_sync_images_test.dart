import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test("aucune image créée par toImageSync : l'app plantait sous Windows", () {
    final found = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File &&
            f.path.endsWith('.dart') &&
            f.readAsStringSync().contains('.toImageSync('))
          f.path,
    ];
    expect(found, isEmpty);
  });
}
