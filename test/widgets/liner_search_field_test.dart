// Champ de recherche Liner (rapport §6.6 « Inputs », E-25) : icône 16,
// texte 14 — les deux écarts restants mesurés sur le composant.
import 'package:anymusic/core/theme/liner_theme.dart';
import 'package:anymusic/widgets/liner_search_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    theme: buildLinerTheme(LinerThemeMode.light),
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('icône de loupe à 16 px (icône 16 du rapport §6.6)', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(LinerSearchField(onChanged: (_) {})),
    );

    final prefix = tester.widget<Icon>(
      find
          .descendant(of: find.byType(TextField), matching: find.byType(Icon))
          .first,
    );
    expect(prefix.size, 16);
  });

  testWidgets('texte du champ à 14 px (texte 14 du rapport §6.6)', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(LinerSearchField(onChanged: (_) {})),
    );

    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.style?.fontSize, 14);
    expect(field.decoration?.hintStyle?.fontSize, 14);
  });

  testWidgets('bouton effacer — icône 16 (clear slot du rapport §6.6)', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(const LinerSearchField(onChanged: _noop)),
    );
    await tester.enterText(find.byKey(const Key('liner-search-field')), 'abc');
    await tester.pump();

    final clear = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const Key('liner-search-clear')),
        matching: find.byType(Icon),
      ),
    );
    expect(clear.size, 16);
  });
}

void _noop(_) {}
