// Tests du composant SongCover (tâche 5, refonte Liquid Glass 2026-10-20).
// TDD : écrits AVANT lib/shared/widgets/song_cover.dart.
//
// Couverture : décodage redimensionné (cacheWidth = taille × dpr, spec §10),
// repli honnête sans réseau (URL invalide → dégradé jeton + note dorée, jamais
// de verre ni de roue de chargement), sémantique décorative ou
// « Pochette de X », coins arrondis tirés des jetons. Harnais pumpGlass :
// le vrai thème = les vrais jetons.
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../find_icon.dart';

import 'package:flutter_mingcute/flutter_mingcute.dart';

AnymusicTokens tokensOfStandardTheme() =>
    buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;

void main() {
  group('pochette chargée', () {
    testWidgets('cacheWidth = taille × dpr, jamais les pixels sources', (
      t,
    ) async {
      t.view.devicePixelRatio = 2.0;
      addTearDown(t.view.reset);

      // Port 9 (discard) : le test env n'a pas de réseau — la requête
      // échouera ; le test lit la CONFIG de l'Image avant son erreur.
      // Parent relâché comme dans une tuile (l'hôte applique la mise en
      // page ; le composant décode la taille demandée, jamais plus grand).
      await pumpGlass(
        t,
        Center(child: const SongCover(url: 'http://127.0.0.1:9/c.jpg')),
      );

      final image = t.widget<Image>(find.byType(Image));
      final provider = image.image;
      expect(
        provider,
        isA<ResizeImage>(),
        reason: 'le réseau passe par ResizeImage (cacheWidth)',
      );
      expect(
        (provider as ResizeImage).width,
        (56 * 2).round(),
        reason: 'dpr 2 : jamais les pixels sources décodés Plein écran',
      );
      expect(image.width, 56);
      expect(image.height, 56);
      expect(t.takeException(), isNull);
    });

    testWidgets('taille par défaut = jeton pochette de tuile (56 px)', (
      t,
    ) async {
      await pumpGlass(
        t,
        Center(child: const SongCover(url: 'http://127.0.0.1:9/c.jpg')),
      );

      expect(
        t.getSize(find.byType(SongCover)).shortestSide,
        tokensOfStandardTheme().size56,
        reason: 'la taille par défaut vient du jeton, jamais d’une constante',
      );
    });

    testWidgets('coins arrondis via les jetons', (t) async {
      await pumpGlass(t, const SongCover(url: 'http://127.0.0.1:9/c.jpg'));

      final clip = t.widget<ClipRRect>(find.byType(ClipRRect));
      expect(
        clip.borderRadius,
        BorderRadius.circular(tokensOfStandardTheme().radiusSm),
      );
    });
  });

  group('repli (pochette honnête, jamais de verre)', () {
    // Le test env n'a PAS de réseau : port 9 (discard) → connexion refusée
    // quasi instantanée. runAsync laisse l'erreur réseau se produire hors de
    // la zone fake-async, puis les pumps reconstruisent avec l'errorBuilder.
    testWidgets(
      'URL injoignable : dégradé jeton + note dorée, aucune roue, pas de crash',
      (t) async {
        await pumpGlass(t, const SongCover(url: 'http://127.0.0.1:9/none.jpg'));
        await t.pump();
        await t.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        });
        await t.pump();
        await t.pump();

        expect(findIcon(MingCuteIcons.musicLine), findsOneWidget);
        // loadingBuilder discret : pas de roue de chargement.
        expect(
          find.byType(CircularProgressIndicator),
          findsNothing,
          reason: 'repli discret, jamais un spinner',
        );
        // PAS de verre dans le composant : lignes de listes interdites de
        // verre (spec §4).
        expect(find.byType(BackdropFilter), findsNothing);
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('URL absente (null) : repli immédiat, même composition', (
      t,
    ) async {
      await pumpGlass(t, const SongCover(url: null));

      expect(findIcon(MingCuteIcons.musicLine), findsOneWidget);
      expect(find.byType(Image), findsNothing);

      final fallback = t.widget<DecoratedBox>(
        find
            .ancestor(
              of: findIcon(MingCuteIcons.musicLine),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final decoration = fallback.decoration as BoxDecoration;
      expect(decoration.gradient, isA<LinearGradient>());
      final gradient = decoration.gradient! as LinearGradient;
      final tokens = tokensOfStandardTheme();
      expect(gradient.colors.first, tokens.backgroundDeep);
      expect(gradient.colors.last, tokens.surfaceSmoked);
    });
  });

  group('sémantique', () {
    testWidgets('sans contexte (title null) : pochette décorative', (t) async {
      await pumpGlass(
        t,
        Center(child: const SongCover(url: 'http://127.0.0.1:9/c.jpg')),
      );

      // Pochette purement décorative : aucun libellé de sémantique exposé
      // par sa couche, aucune cible interactive — la tuile annonce déjà
      // « Lire X de Y ».
      final node = t.getSemantics(find.byType(SongCover));
      expect(node.label, isEmpty);
      expect(node.flagsCollection.isButton, isFalse);
    });

    testWidgets('avec titre : libellé « Pochette de X »', (t) async {
      await pumpGlass(
        t,
        const SongCover(url: 'http://127.0.0.1:9/c.jpg', title: 'Skyfall'),
      );

      expect(
        t.getSemantics(find.byType(SongCover)).label,
        'Pochette de Skyfall',
      );
    });
  });
}
