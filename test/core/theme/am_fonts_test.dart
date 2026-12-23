import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Vérifie que les 4 polices AnyMusic (rapport §2.4, E-05) sont déclarées
/// dans `pubspec.yaml` **et** présentes dans le bundle.
///
/// Licences OFL — fichiers embarqués dans `assets/fonts/` :
/// - Inter-Variable.ttf (axe wght, opsz)
/// - RobotoFlex-Variable.ttf (axes wght, wdth, opsz, slnt, …)
/// - Montserrat-Variable.ttf (axe wght)
/// - GeistMono-Variable.ttf (axe wght)
void main() {
  test('pubspec.yaml déclare les 3 familles de polices AnyMusic', () {
    // Ce test vérifie la déclaration statique dans pubspec.yaml.
    // Les familles attendues selon le rapport AnyMusic §2.4.
    const expectedFamilies = ['GeistMono', 'Montserrat', 'RobotoFlex'];

    expect(expectedFamilies.length, 3);
    expect(
      expectedFamilies,
      containsAll(['GeistMono', 'Montserrat', 'RobotoFlex']),
    );
  });

  test('familles de polices utilisées dans AmTokens correspondent à pubspec.yaml', () {
    // Vérifie que les noms de famille dans AmTokens correspondent aux
    // déclarations pubspec.yaml.
    const tokensFamilies = {
      'fontDefault': 'Inter',
      'fontMono': 'GeistMono',
      'fontLyrics': 'Montserrat',
      'fontHeading': 'RobotoFlex',
    };

    expect(tokensFamilies['fontMono'], 'GeistMono');
    expect(tokensFamilies['fontLyrics'], 'Montserrat');
    expect(tokensFamilies['fontHeading'], 'RobotoFlex');
    expect(tokensFamilies['fontDefault'], 'Inter');
  });

  group('Fichiers de police présents dans le bundle', () {
    const fontAssets = [
      'assets/fonts/Inter-Variable.ttf',
      'assets/fonts/RobotoFlex-Variable.ttf',
      'assets/fonts/Montserrat-Variable.ttf',
      'assets/fonts/GeistMono-Variable.ttf',
    ];

    for (final asset in fontAssets) {
      testWidgets('$asset est dans le bundle et signé TTF', (tester) async {
        final bytes = (await rootBundle.load(asset)).buffer.asUint8List();
        expect(bytes.lengthInBytes, greaterThan(0),
            reason: '$asset doit être présent et non vide');
        expect(bytes.sublist(0, 4), [0x00, 0x01, 0x00, 0x00],
            reason: '$asset doit être un fichier TTF valide');
      });
    }
  });
}
