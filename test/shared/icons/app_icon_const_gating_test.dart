import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chaque AppIcon de lib/ référence un IconData const (pas d\'appel ni interpolation)', () {
    final offenders = <String>[];

    // Regex pour trouver AppIcon( ... ) - capture le premier argument jusqu'à la première virgule de niveau 0
    final appIconPattern = RegExp(r'AppIcon\(([^,()]+(?:\([^)]*\)[^,()]*)*)');

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      final lines = entity.readAsLinesSync();
      final content = lines.join('\n');

      for (final match in appIconPattern.allMatches(content)) {
        final firstArg = match.group(1)!.trim();
        // L'argument doit être une référence simple (ex: MingCuteIcons.musicLine, ControlIcons.play)
        // Pas d'appel de fonction (pas de '('), pas d'interpolation (pas de '$')
        if (firstArg.contains('(') || firstArg.contains('\$')) {
          // Calculer la ligne
          final beforeMatch = content.substring(0, match.start);
          final lineNumber = beforeMatch.split('\n').length;
          offenders.add('$path:$lineNumber: AppIcon($firstArg)');
        }
      }
    }

    // Pour l'instant, le compteur est 0 (migration pas commencée) -> test vert vacuairement
    // L'assert `isNotEmpty` sera ajouté en tâche 4 (premier lot qui crée des sites)
    // Motivation : incident Windows du 25/10, glyphe retiré de la police shakee,
    // preuve statique demandée (spec décision 0).
    expect(
      offenders,
      isEmpty,
      reason:
          'AppIcon avec argument non-const détecté :\n${offenders.join('\n')}',
    );
  });
}
