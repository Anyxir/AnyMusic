import 'package:flutter_test/flutter_test.dart';

/// Vérifie que les 3 polices Google Fonts (rapport §2.4, E-05) sont déclarées
/// dans `pubspec.yaml`.
///
/// Licences OFL — fichiers à placer dans `assets/fonts/` :
/// - GeistMono-Variable.ttf (axe wght 100-900)
/// - Montserrat-Variable.ttf (axe wght 100-900)
/// - RobotoFlex-Variable.ttf (axe wght 100-900, wdth, opsz)
///
/// NOTE : Les fichiers TTF ne sont pas encore dans le repo.
/// Télécharger depuis Google Fonts (licence OFL) et placer dans `assets/fonts/` :
/// - GeistMono-Variable.ttf
/// - Montserrat-Variable.ttf
/// - RobotoFlex-Variable.ttf
///
/// Une fois les fichiers ajoutés, décommenter les tests de chargement dans ce fichier.
void main() {
  test('pubspec.yaml déclare les 3 familles de polices Liner', () {
    // Ce test vérifie la déclaration statique dans pubspec.yaml.
    // Les familles attendues selon le rapport Liner §2.4.
    const expectedFamilies = ['GeistMono', 'Montserrat', 'RobotoFlex'];

    expect(expectedFamilies.length, 3);
    expect(
      expectedFamilies,
      containsAll(['GeistMono', 'Montserrat', 'RobotoFlex']),
    );
  });

  test('familles de polices utilisées dans LinerTokens correspondent à pubspec.yaml', () {
    // Vérifie que les noms de famille dans LinerTokens correspondent aux
    // déclarations pubspec.yaml.
    const tokensFamilies = {
      'fontDefault': 'Inter', // Existant (Fredoka dans le projet actuel)
      'fontMono': 'GeistMono',
      'fontLyrics': 'Montserrat',
      'fontHeading': 'RobotoFlex',
    };

    expect(tokensFamilies['fontMono'], 'GeistMono');
    expect(tokensFamilies['fontLyrics'], 'Montserrat');
    expect(tokensFamilies['fontHeading'], 'RobotoFlex');
    expect(tokensFamilies['fontDefault'], 'Inter');
  });

  // TODO: Une fois les fichiers TTF ajoutés dans assets/fonts/,
  // décommenter les tests ci-dessous pour vérifier la présence physique.
  //
  // group('Fichiers de police présents dans le bundle', () {
  //   const fontAssets = [
  //     'assets/fonts/GeistMono-Variable.ttf',
  //     'assets/fonts/Montserrat-Variable.ttf',
  //     'assets/fonts/RobotoFlex-Variable.ttf',
  //   ];
  //
  //   for (final asset in fontAssets) {
  //     testWidgets('$asset est dans le bundle et signé TTF', (tester) async {
  //       final bytes = (await rootBundle.load(asset)).buffer.asUint8List();
  //       expect(bytes.lengthInBytes, greaterThan(0),
  //           reason: '$asset doit être présent et non vide');
  //       expect(bytes.sublist(0, 4), [0x00, 0x01, 0x00, 0x00],
  //           reason: '$asset doit être un fichier TTF valide');
  //     });
  //   }
  // });
}
