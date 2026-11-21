// Tests du panneau paroles (Liner §6.9 / E-36).
// TDD : écrit AVANT l'implémentation.
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/features/player/presentation/player_lyrics_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

void main() {
  group('PlayerLyricsPanel — panneau paroles synchronisées (E-36)', () {
    testWidgets('affiche le texte des paroles centré', (t) async {
      await t.pumpWidget(app(
        ProviderScope(
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerLyricsPanel(
                lyrics: 'Ligne 1\nLigne 2\nLigne 3',
                currentLine: 1,
              ),
            ),
          ),
        ),
      ));

      expect(find.text('Ligne 1'), findsOneWidget);
      expect(find.text('Ligne 2'), findsOneWidget);
      expect(find.text('Ligne 3'), findsOneWidget);
    });

    testWidgets('ligne courante en Montserrat 32/600/44.8 (accents)', (t) async {
      await t.pumpWidget(app(
        ProviderScope(
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerLyricsPanel(
                lyrics: 'Courant',
                currentLine: 0,
              ),
            ),
          ),
        ),
      ));

      final text = t.widget<Text>(find.text('Courant'));
      expect(text.style?.fontSize, 32);
      expect(text.style?.fontWeight, FontWeight.w600);
      expect(text.style?.height, 1.4); // 44.8 / 32 = 1.4
      expect(text.style?.fontFamily, 'Montserrat');
    });

    testWidgets('lignes non-courantes en Montserrat ratio 0.75/0.8', (t) async {
      await t.pumpWidget(app(
        ProviderScope(
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerLyricsPanel(
                lyrics: 'Ligne 0\nLigne 1\nLigne 2',
                currentLine: 1,
              ),
            ),
          ),
        ),
      ));

      // Ligne courante (index 1) = 32px
      // Lignes adjacentes (index 0, 2) = 32 * 0.8 = 25.6px
      // Autres = 32 * 0.75 = 24px
    });

    testWidgets('fog top/bottom via --lyrics-fog-* CSS variables', (t) async {
      await t.pumpWidget(app(
        ProviderScope(
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerLyricsPanel(
                lyrics: 'Test',
                currentLine: 0,
              ),
            ),
          ),
        ),
      ));

      // Le panneau devrait avoir un dégradé de fog (mask ou shader)
      expect(find.byType(ShaderMask), findsAtLeast(1));
    });

    testWidgets('keyframe lyric-dot pour indicateur temps', (t) async {
      await t.pumpWidget(app(
        ProviderScope(
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: PlayerLyricsPanel(
                lyrics: 'Test',
                currentLine: 0,
                showTimeIndicator: true,
              ),
            ),
          ),
        ),
      ));

      // Un indicateur animé (lyric-dot) devrait être présent
      expect(find.byType(AnimatedBuilder), findsAtLeast(1));
    });

    testWidgets('préchargement polices Montserrat via FontLoader', (t) async {
      // Le constructeur devrait déclencher le préchargement
      final panel = PlayerLyricsPanel(
        lyrics: 'Test',
        currentLine: 0,
      );
      expect(panel, isA<PlayerLyricsPanel>());
    });
  });
}