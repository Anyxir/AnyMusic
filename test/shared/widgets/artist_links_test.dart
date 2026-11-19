// Tests d'ArtistLinks (tâche 5, refonte Liquid Glass 2026-10-20).
// TDD : écrits AVANT lib/shared/widgets/artist_links.dart.
//
// Couverture : cible ≥ 44 px mesurée, sémantique exacte « Voir les morceaux
// de X », navigation `context.pushNamed('artist')` via un GoRouter de TEST
// avec une route `/artist/:id` factice (le vrai routeur ne l'a pas encore —
// elle arrive en tâche 9), artiste sans identifiant → texte simple jamais
// cliquable, deux styles de rendu. Harnais parallèle à pumpGlass (verre
// minimal, vrai thème) + `Material(type: transparency)` environnant, comme
// la production sous MaterialApp.
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

const Song kSongLinked = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele', 'Sean Paul'],
  artistIds: ['a1', 'a2'],
);

/// Jetons du thème standard : les styles des liens en dérivent.
AnymusicTokens tokensOfStandardTheme() =>
    buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;

/// Routeur de TEST : uniquement l'hôte et une route `artist` factice.
GoRouter testRouter(Widget host) => GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (context, state) => host),
    GoRoute(
      name: 'artist',
      path: '/artist/:id',
      builder: (context, state) => Text(
        'artist:${state.pathParameters['id']}',
        key: const Key('artist-screen'),
      ),
    ),
  ],
);

/// Le même harnais que `pumpGlass`, piloté par le GoRouter de test.
Widget harness(Widget host) => LiquidGlassWidgets.wrap(
  child: MaterialApp.router(
    theme: buildAnymusicTheme(AnymusicAppearance.standard),
    routerConfig: testRouter(host),
  ),
);

/// Hôte usuel : `Material(type: transparency)` autour des liens, comme la
/// production (exigence du package sous MaterialApp + encre sur Material).
Widget host(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: Material(child: child),
);

void main() {
  group('cibles et sémantique', () {
    testWidgets(
      'chaque artiste avec identifiant : cible ≥ 44 px et rôle button',
      (t) async {
        await t.pumpWidget(harness(host(ArtistLinks(song: kSongLinked))));

        for (final name in const ['Adele', 'Sean Paul']) {
          final target = find.byKey(Key('artist-link-$name'));
          expect(target, findsOneWidget, reason: 'un lien par artiste ($name)');
          expect(
            t.getSize(target).height,
            greaterThanOrEqualTo(44),
            reason: 'cible « $name » ≥ 44 px',
          );
          final semantics = t.getSemantics(target);
          expect(
            semantics.flagsCollection.isButton,
            isTrue,
            reason: 'rôle button explicite',
          );
          expect(
            semantics.label,
            contains('Voir les morceaux de $name'),
            reason: 'libellé de cible exact (le nom reste lu par le texte)',
          );
        }
        expect(t.takeException(), isNull);
      },
    );
  });

  group('navigation', () {
    testWidgets(
      'tap → context.pushNamed("artist", pathParameters: {"id": id}) — route de test',
      (t) async {
        await t.pumpWidget(harness(host(ArtistLinks(song: kSongLinked))));

        await t.tap(find.byKey(const Key('artist-link-Adele')));
        await t.pump();
        await t.pump();

        expect(
          find.byKey(const Key('artist-screen')),
          findsOneWidget,
          reason: 'la route nommée artist a reçu le id',
        );
        expect(find.text('artist:a1'), findsOneWidget);
      },
    );
  });

  group('sans identifiant : texte simple, jamais inventé', () {
    testWidgets('ids absents : aucun InkWell, aucun libellé cliquable', (
      t,
    ) async {
      const song = Song(id: 'x', title: 'Hello', artists: ['Adele']);
      await t.pumpWidget(harness(host(ArtistLinks(song: song))));

      expect(find.byType(InkWell), findsNothing);
      expect(find.text('Adele'), findsOneWidget);
      final semantics = t.getSemantics(find.text('Adele'));
      expect(
        semantics.flagsCollection.isButton,
        isFalse,
        reason: 'pas de cible sans identifiant — jamais de lien inventé',
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('id vide ('
        ' aligné par index) : non cliquable non plus', (t) async {
      const song = Song(
        id: 'x',
        title: 'Hello',
        artists: ['Adele'],
        artistIds: [''],
      );
      await t.pumpWidget(harness(host(ArtistLinks(song: song))));

      expect(find.byType(InkWell), findsNothing);
      expect(t.takeException(), isNull);
    });
  });

  group('styles (title / secondary)', () {
    testWidgets('secondary : corps doré ; title : hiérarchie titre dorée', (
      t,
    ) async {
      await t.pumpWidget(
        harness(
          host(
            Column(
              children: [
                ArtistLinks(
                  song: kSongLinked,
                  style: ArtistLinkStyle.secondary,
                ),
                ArtistLinks(song: kSongLinked, style: ArtistLinkStyle.title),
              ],
            ),
          ),
        ),
      );

      final texts = t.widgetList<Text>(find.text('Adele')).toList();
      expect(texts, hasLength(2), reason: 'un rendu par style');
      final secondaryStyle = texts.first.style;
      final titleStyle = texts.last.style;
      expect(secondaryStyle, isNotNull);
      expect(titleStyle, isNotNull);
      expect(secondaryStyle!.color, tokensOfStandardTheme().textSecondary);
      expect(titleStyle!.color, tokensOfStandardTheme().textPrimary);
      expect(
        titleStyle.fontSize,
        isNot(secondaryStyle.fontSize),
        reason: 'title et secondary portent des tailles distinctes',
      );
    });
  });
}
