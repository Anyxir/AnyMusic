// Garde-source des icônes (vague 2026-10-23, commanditaire : « oui, remplacer
// toutes les icônes par flutter_sficon ») : AUCUN `Icons.*` de Material ne
// survit dans `lib/` — toute icône passe par `SFIcon(SFIcons.*)`, y compris
// dans les paramètres d'autres widgets (`prefixIcon:`, `icon:`…).
//
// Comme `media_kit_wiring_test`, cette garde lit le source : aucune icône
// native n'est instanciée en test. Le TDD est respecté : ce test est d'abord
// rouge (les 58 sites Material existent), vert une fois le remplacement fait.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('aucun Icons.* Material ne subsiste dans lib/', () {
    final offenders = <String>[];
    // `(?<![A-Za-z])` : « Icons. » seulement en position de nom complet —
    // « SFIcons. » (flutter_sficon) n'est PAS un jeton Material.
    final materialSymbol = RegExp(r'(?<![A-Za-z])Icons\.');
    // Le widget `Icon(` de Material ne doit pas revenir non plus : toute
    // icône se rend par `SFIcon(` (le préfixe « prefixIcon( » d'un autre
    // nom n'est pas concerné — borne à gauche exigée).
    final materialWidget = RegExp(r'(?<![A-Za-z])Icon\(');

    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (materialSymbol.hasMatch(lines[i]) ||
            materialWidget.hasMatch(lines[i])) {
          offenders.add('$path:${i + 1}: ${lines[i].trim()}');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'Toutes les icônes sont remplacées par SFIcon(SFIcons.*) '
          '— sites Material restants :\n${offenders.join('\n')}',
    );
  });
}
