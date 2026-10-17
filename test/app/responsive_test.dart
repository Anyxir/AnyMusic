import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

/// Monte l'application routée complète à une taille logique donnée, avec des
/// `viewInsets` (clavier) optionnels.
///
/// La décision d'adaptation de la coquille est une contrainte de largeur : ce
/// harnais pose donc la taille de la vue de test avant le montage. La taille
/// logique vaut ici taille physique (ratio 1) pour que les largeurs du brief
/// (360, 400, 800 px) soient exactes, quel que soit le ratio réel de la machine
/// qui exécute les tests.
Widget appAtSize(
  String initialLocation,
  Size logicalSize, {
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  final view =
      TestWidgetsFlutterBinding.ensureInitialized()
          .platformDispatcher
          .implicitView!;
  view
    ..devicePixelRatio = 1.0
    ..physicalSize = logicalSize
    ..viewInsets = FakeViewPadding(
      left: viewInsets.left,
      top: viewInsets.top,
      right: viewInsets.right,
      bottom: viewInsets.bottom,
    );
  addTearDown(view.reset);
  return appAt(initialLocation);
}

extension on WidgetTester {
  /// Lit le `padding.bottom` d'un widget [Padding] — ici la zone de contenu
  /// poussée au-dessus du clavier par la coquille.
  double getBottomPadding(Finder finder) {
    final padding = widget<Padding>(finder).padding;
    assert(padding is EdgeInsets, 'shell-content doit porter un EdgeInsets.');
    return (padding as EdgeInsets).bottom;
  }
}

void main() {
  testWidgets('360 px: NavigationBar, aucun overflow', (t) async {
    await t.pumpWidget(appAtSize('/', const Size(360, 740)));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('800 px: NavigationRail', (t) async {
    await t.pumpWidget(appAtSize('/', const Size(800, 900)));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('clavier ouvert: le contenu est poussé au-dessus du clavier', (
    t,
  ) async {
    await t.pumpWidget(
      appAtSize(
        '/',
        const Size(400, 800),
        viewInsets: const EdgeInsets.only(bottom: 300),
      ),
    );
    expect(
      t.getBottomPadding(find.byKey(const Key('shell-content'))),
      300,
    ); // lit viewInsetsOf
    expect(t.takeException(), isNull);
  });
}
