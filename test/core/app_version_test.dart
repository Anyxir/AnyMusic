import 'dart:io';

import 'package:anymusic/core/app_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la version affichée est celle du pubspec', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(
      pubspec,
      contains(RegExp('^version: $kAppVersion\\+', multiLine: true)),
    );
  });
}
