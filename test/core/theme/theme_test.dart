import 'dart:math' as math;

import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Ratio de contraste WCAG 2.2 : `(L1 + 0.05) / (L2 + 0.05)` où L est la
/// luminance relative sRGB. Helper de test uniquement — la prod n'a jamais
/// besoin de recalculer un ratio.
double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  final lighter = math.max(la, lb);
  final darker = math.min(la, lb);
  return (lighter + 0.05) / (darker + 0.05);
}

/// Luminance relative sRGB (WCAG 2.x) : canal sRGB → linéaire → pondération.
double _luminance(Color c) {
  double channel(double s) =>
      s <= 0.04045 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();

  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

/// Couleur translucide [fg] compositée sur l'opaque [bg] — le fond réel sur
/// lequel un texte est lisible : le bandeau d'échec (`failure_banner.dart`)
/// peint `errorColor` sur `surfaceGlass` (voile blanc à 8 % d'alpha), lui-même
/// posé sur `backgroundDeep`. Le ratio se mesure donc sur le fond **composité**,
/// jamais sur `backgroundDeep` seul (fix-round T6).
Color _over(Color fg, Color bg) {
  final a = fg.a;
  return Color.from(
    alpha: 1,
    red: fg.r * a + bg.r * (1 - a),
    green: fg.g * a + bg.g * (1 - a),
    blue: fg.b * a + bg.b * (1 - a),
  );
}

void main() {
  group('palette Liner (E-01/E-02) — plus de style AnyMusic', () {
    test('accent = rouge Liner, jamais un hue brand supplémentaire (F-21)', () {
      final t = buildAnymusicTheme(AnymusicAppearance.standard);
      final tok = t.extension<AnymusicTokens>()!;
      expect(tok.goldAccent, const Color(0xFFFF4D4D), reason: 'E-02 accent');
      expect(
        tok.champagneAccent,
        const Color(0xFFFF8A8A),
        reason: 'E-02 accent-secondary',
      );
      expect(t.colorScheme.primary, const Color(0xFFFF4D4D));
    });

    test('fonds = canvas/surface Liner (#0a0a0a standard, #000 oled)', () {
      final tok = buildAnymusicTheme(AnymusicAppearance.standard)
          .extension<AnymusicTokens>()!;
      expect(tok.backgroundDeep, const Color(0xFF0A0A0A), reason: 'E-02');
      expect(
        buildAnymusicTheme(AnymusicAppearance.oled)
            .extension<AnymusicTokens>()!
            .backgroundDeep,
        const Color(0xFF000000),
        reason: 'E-02 bg-canvas',
      );
    });

    test('texte = jetons Liner dark (#fff / #ffffffb3)', () {
      final tok = buildAnymusicTheme(AnymusicAppearance.standard)
          .extension<AnymusicTokens>()!;
      expect(tok.textPrimary, const Color(0xFFFFFFFF), reason: 'E-02');
      expect(tok.textSecondary, const Color(0xB3FFFFFF), reason: 'E-02');
      expect(
        tok.errorColor,
        isNot(tok.goldAccent),
        reason: 'erreur distincte de l accent',
      );
    });

    test('police = Inter (défaut Liner E-05), plus de Fredoka', () {
      final t = buildAnymusicTheme(AnymusicAppearance.standard);
      expect(t.textTheme.bodyMedium?.fontFamily, 'Inter');
      expect(t.textTheme.titleLarge?.fontFamily, 'Inter');
      expect(t.textTheme.displaySmall?.fontFamily, 'Inter');
    });
  });

  test(
    "l'erreur est distincte de l'accent et contraste >= 4.5:1 sur le fond",
    () {
      final t = buildAnymusicTheme(AnymusicAppearance.standard);
      final tok = t.extension<AnymusicTokens>()!;
      expect(tok.errorColor, isNot(tok.goldAccent));
      expect(
        _contrast(tok.errorColor, tok.backgroundDeep),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _contrast(tok.textPrimary, tok.backgroundDeep),
        greaterThanOrEqualTo(4.5),
      );
      // Fond RÉEL du bandeau d'échec : errorColor × surfaceGlass (8 % de blanc)
      // composité sur backgroundDeep — le ratio du bandeau, pas celui du vide
      // (assertion de preuve : le ratio existait, il n'était pas mesuré là où
      // le texte est peint — fix-round T6).
      expect(
        _contrast(tok.errorColor, _over(tok.surfaceGlass, tok.backgroundDeep)),
        greaterThanOrEqualTo(4.5),
        reason:
            'contraste du message d’erreur sur le fond composité du bandeau',
      );
    },
  );

  test('mode oled: fond noir pur, standard: charbon', () {
    expect(
      buildAnymusicTheme(AnymusicAppearance.oled)
          .extension<AnymusicTokens>()!
          .backgroundDeep,
      const Color(0xFF000000),
    );
    expect(
      buildAnymusicTheme(AnymusicAppearance.standard)
          .extension<AnymusicTokens>()!
          .backgroundDeep,
      isNot(const Color(0xFF000000)),
    );
    // L'accessibilité vaut aussi sur le fond noir pur.
    final oled = buildAnymusicTheme(AnymusicAppearance.oled)
        .extension<AnymusicTokens>()!;
    expect(
      _contrast(oled.textPrimary, oled.backgroundDeep),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      _contrast(oled.errorColor, oled.backgroundDeep),
      greaterThanOrEqualTo(4.5),
    );
    // Bandeau d'échec sur l'apparence OLED (même fond composité que standard).
    expect(
      _contrast(oled.errorColor, _over(oled.surfaceGlass, oled.backgroundDeep)),
      greaterThanOrEqualTo(4.5),
      reason: 'contraste du message d’erreur sur le fond composité du bandeau (OLED)',
    );
  });

  test("durées d'animation bornées et matière accessible", () {
    final tok = buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;
    expect(tok.durationFast, const Duration(milliseconds: 150));
    expect(tok.durationBase, const Duration(milliseconds: 250));
    expect(
      tok.blurSigma,
      lessThanOrEqualTo(12),
    ); // blur borné, jamais plein écran
  });

  test(
    'jetons de mesure des contrôles : barre de progression et icône inline',
    () {
      // T7 (corrections de la revue T5) : les valeurs figées du bouton de
      // téléchargement (`minHeight: 6`, `Icon(size: 20)`) vivent dans les
      // jetons, nommés par mesure — aucune constante locale d'écran.
      final tok = buildAnymusicTheme(AnymusicAppearance.standard)
          .extension<AnymusicTokens>()!;
      expect(
        tok.progressBarHeight,
        6,
        reason: 'hauteur mesurée de la barre de progression du bouton',
      );
      expect(
        tok.iconAction,
        20,
        reason: 'taille mesurée de l’icône des actions inline',
      );
    },
  );

  test('copyWith ne touche qu un champ et lerp conserve les valeurs à t=0', () {
    final tok = buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;
    final modified = tok.copyWith(goldAccent: const Color(0xFF00FF00));
    expect(modified.goldAccent, const Color(0xFF00FF00));
    expect(modified.backgroundDeep, tok.backgroundDeep);
    expect(modified.durationBase, tok.durationBase);
    final lerped = tok.lerp(tok, 0);
    expect(lerped, tok); // égalité de valeur sur les 20 champs
    expect(lerped.blurSigma, tok.blurSigma);
  });

  testWidgets('AnymusicTokens.of lit les jetons injectés par le thème', (
    tester,
  ) async {
    late AnymusicTokens found;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAnymusicTheme(AnymusicAppearance.standard),
        home: Builder(
          builder: (context) {
            found = AnymusicTokens.of(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(
      found,
      buildAnymusicTheme(AnymusicAppearance.standard)
          .extension<AnymusicTokens>(),
    );
  });

  test('aucune couleur du textTheme n est du noir pur lisible sur le fond', () {
    // Fix réglages/texte noir : ThemeData.dark().textTheme.apply(bodyColor:
    // neutral00) peignait #000000 — invisible sur fond charbon. Chaque style
    // hérité du thème doit rester lisible (>= 4.5:1) sur le fond réel.
    final t = buildAnymusicTheme(AnymusicAppearance.standard);
    final styles = <String, TextStyle?>{
      'displayLarge': t.textTheme.displayLarge,
      'displayMedium': t.textTheme.displayMedium,
      'displaySmall': t.textTheme.displaySmall,
      'headlineLarge': t.textTheme.headlineLarge,
      'headlineMedium': t.textTheme.headlineMedium,
      'headlineSmall': t.textTheme.headlineSmall,
      'titleLarge': t.textTheme.titleLarge,
      'titleMedium': t.textTheme.titleMedium,
      'titleSmall': t.textTheme.titleSmall,
      'bodyLarge': t.textTheme.bodyLarge,
      'bodyMedium': t.textTheme.bodyMedium,
      'bodySmall': t.textTheme.bodySmall,
      'labelLarge': t.textTheme.labelLarge,
      'labelMedium': t.textTheme.labelMedium,
      'labelSmall': t.textTheme.labelSmall,
    };
    for (final entry in styles.entries) {
      final color = entry.value?.color;
      if (color == null) continue;
      expect(
        color,
        isNot(const Color(0xFF000000)),
        reason: '${entry.key} hérite du noir pur',
      );
      expect(
        _contrast(color, t.scaffoldBackgroundColor),
        greaterThanOrEqualTo(4.5),
        reason: '${entry.key} contraste insuffisant sur le fond',
      );
    }
  });

  test('toute la typographie du thème porte la famille Inter', () {
    // Défaut de police Liner (E-05) : la famille embarquée Inter (OFL,
    // fichier dans le dépôt — aucun `google_fonts`, aucune requête réseau)
    // remplace Fredoka. Chaque style du textTheme doit la porter, sans
    // exception.
    final t = buildAnymusicTheme(AnymusicAppearance.standard);
    final styles = <String, TextStyle?>{
      'displayLarge': t.textTheme.displayLarge,
      'displayMedium': t.textTheme.displayMedium,
      'displaySmall': t.textTheme.displaySmall,
      'headlineLarge': t.textTheme.headlineLarge,
      'headlineMedium': t.textTheme.headlineMedium,
      'headlineSmall': t.textTheme.headlineSmall,
      'titleLarge': t.textTheme.titleLarge,
      'titleMedium': t.textTheme.titleMedium,
      'titleSmall': t.textTheme.titleSmall,
      'bodyLarge': t.textTheme.bodyLarge,
      'bodyMedium': t.textTheme.bodyMedium,
      'bodySmall': t.textTheme.bodySmall,
      'labelLarge': t.textTheme.labelLarge,
      'labelMedium': t.textTheme.labelMedium,
      'labelSmall': t.textTheme.labelSmall,
    };
    for (final entry in styles.entries) {
      expect(
        entry.value?.fontFamily,
        'Inter',
        reason: '${entry.key} ne porte pas la famille Inter',
      );
    }
  });

  testWidgets(
    'assets/fonts/Inter-Variable.ttf est présent dans le bundle et signé TTF',
    (tester) async {
      final Uint8List bytes = (await rootBundle.load(
        'assets/fonts/Inter-Variable.ttf',
      )).buffer.asUint8List();
      expect(bytes.lengthInBytes, greaterThan(0));
      // Signature TTF : 00 01 00 00 — un asset mal déclaré (chemin déplacé,
      // bloc `fonts:` cassé) retomberait en silence sur la police système :
      // le test attrape le déplacement ici même (même garde-fou que le PNG
      // du logo).
      expect(bytes.sublist(0, 4), [0x00, 0x01, 0x00, 0x00]);
    },
  );

  testWidgets('le texte saisi dans un champ hérite d une couleur claire', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAnymusicTheme(AnymusicAppearance.standard),
        home: const Scaffold(body: TextField()),
      ),
    );
    await tester.enterText(find.byType(TextField), 'bonjour');
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.style.color, isNotNull);
    expect(
      editable.style.color,
      isNot(const Color(0xFF000000)),
      reason: 'le texte tapé doit être clair sur fond sombre',
    );
  });

  testWidgets(
    'AnymusicTokens.of déclenche une assertion si les jetons sont absents',
    (tester) async {
      Object? caught;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark), // aucun AnymusicTokens
          home: Builder(
            builder: (context) {
              try {
                AnymusicTokens.of(context);
              } on AssertionError catch (e) {
                caught = e;
              }
              return const SizedBox();
            },
          ),
        ),
      );
      expect(caught, isA<AssertionError>());
    },
  );
}
