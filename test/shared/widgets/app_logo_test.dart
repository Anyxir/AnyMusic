// Tests du composant AppLogo (tâche 2, plan refonte Liquid Glass 2026-10-20).
// TDD : tests écrits AVANT lib/shared/widgets/app_logo.dart.
//
// Couverture : asset présent dans le bundle (signature PNG), rendu à la
// taille demandée avec un `cacheWidth` calé sur le device pixel ratio,
// sémantique « AnyMusic », clip arrondi tiré des jetons, repli si l'asset
// est absent. Aucun montage de l'app complète : harnais `pumpGlass`
// (thème + vrais jetons, verre minimal).
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../find_icon.dart';

import 'package:flutter_mingcute/flutter_mingcute.dart';

AnymusicTokens tokensOfStandardTheme() =>
    buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;

void main() {
  group('asset du logo', () {
    testWidgets(
      "assets/images/logo.png est présent dans le bundle et signé PNG",
      (tester) async {
        final Uint8List bytes = (await rootBundle.load(AppLogo.assetName))
            .buffer
            .asUint8List();
        expect(bytes.lengthInBytes, greaterThan(0));
        // Signature PNG : 89 50 4E 47 0D 0A 1A 0A — le repli (errorBuilder)
        // ne doit jamais masquer un asset manquant en silence : le test
        // attrape un déplacement du fichier ici même.
        expect(bytes.sublist(0, 6), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A]);
      },
    );
  });

  group('plafond de décodage (fix revue T10, spec §10)', () {
    test('decodeWidthFor : size × ratio, plafonné aux pixels sources', () {
      // Cas nominaux : la formule suit la taille affichée.
      expect(AppLogo.decodeWidthFor(size: 72, ratio: 1.0), 72);
      expect(AppLogo.decodeWidthFor(size: 72, ratio: 2.0), 144);
      expect(AppLogo.decodeWidthFor(size: 48, ratio: 2.5), 120);
      // Plafond : au-delà des 1254 px sources (splash sur écran haute
      // densité), sur-échantillonner ne servirait qu'à la mémoire du cache.
      expect(
        AppLogo.decodeWidthFor(size: 512, ratio: 3.0),
        AppLogo.sourcePixels,
        reason: 'jamais de décodage au-delà de la source',
      );
      expect(
        AppLogo.decodeWidthFor(size: 1024, ratio: 2.0),
        AppLogo.sourcePixels,
      );
    });
  });

  group('tailles agrandies (identité, agrandissement 2026-10-24)', () {
    test('les tailles d’identité sont bien celles décidées (logo agrandi)', () {
      expect(AppLogo.sizeInline, 32, reason: 'en-tête de l’app');
      expect(AppLogo.sizeRail, 36, reason: 'rail de navigation');
      expect(AppLogo.sizeTile, 64, reason: 'états vides / tuiles d’artwork');
      expect(AppLogo.sizeSplash, 168, reason: 'splash d’ouverture');
    });

    testWidgets('par défaut (slot d’en-tête) : rendu à sizeInline', (
      tester,
    ) async {
      await pumpGlass(tester, const Center(child: AppLogo()));
      expect(
        tester.getSize(find.byType(AppLogo)).shortestSide,
        AppLogo.sizeInline,
        reason: 'le logo par défaut suit la taille d’en-tête agrandie',
      );
    });
  });

  group('rendu', () {
    testWidgets('décode assets/images/logo.png à la taille demandée', (
      tester,
    ) async {
      // Parent lâche (c'est le contexte d'usage réel du logo — splash,
      // en-têtes) : le contract d'AppLogo est de mesurer `size` exact.
      await pumpGlass(tester, const Center(child: AppLogo(size: 72)));

      await tester.pumpAndSettle();

      // L'asset demandé est bien le logo, enveloppé par cacheWidth :
      // ResizeImage(w) décode (w)px — jamais les 1254px sources (spec §10).
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image;
      expect(provider, isA<ResizeImage>());
      final double ratio = MediaQuery.devicePixelRatioOf(
        tester.element(find.byType(AppLogo)),
      );
      expect((provider as ResizeImage).width, (72 * ratio).round());
      final assetImage = provider.imageProvider as AssetImage;
      expect(assetImage.assetName, 'assets/images/logo.png');

      expect(tester.getSize(find.byType(AppLogo)).shortestSide, 72);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'sous un parent serré : logo clampé et centré, jamais pas overflow',
      (tester) async {
        // home => contraintes tight du viewport : l'Image interne doit rester
        // au carré de `size`.
        await pumpGlass(tester, const AppLogo(size: 72));
        await tester.pumpAndSettle();
        expect(tester.getSize(find.byType(Image)).shortestSide, 72);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('sémantique « AnyMusic » sur l\'image', (tester) async {
      await pumpGlass(tester, const AppLogo(size: 48));

      final semantics = tester.getSemantics(find.byType(Image));
      expect(semantics.label, 'AnyMusic');
    });

    testWidgets('clip arrondi issu des jetons (pas d\'un rayon en dur)', (
      tester,
    ) async {
      await pumpGlass(tester, const AppLogo(size: 72));

      final clip = tester.widget<ClipRRect>(find.byType(ClipRRect));
      expect(
        clip.borderRadius,
        BorderRadius.circular(tokensOfStandardTheme().radiusSm),
      );
    });

    // Chemin de repli : un asset inexistant déclenche l'errorBuilder (icône
    // de note, même sémantique) au lieu d'un crash au premier usage réel.
    testWidgets('repli si l\'asset est absent : icône de note, pas de crash', (
      tester,
    ) async {
      await pumpGlass(
        tester,
        const AppLogo(size: 48, asset: 'assets/images/inexistant.png'),
      );
      await tester.pumpAndSettle();
      expect(findIcon(MingCuteIcons.musicLine), findsOneWidget);
      // La sémantique du repli porte toujours la marque.
      final semantics = tester.getSemantics(findIcon(MingCuteIcons.musicLine));
      expect(semantics.label, contains('AnyMusic'));
    });
  });
}
