import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

/// Monte l'application routée complète à une taille logique donnée, avec des
/// `viewInsets` (clavier) optionnels.
///
/// La décision d'adaptation de la coquille est une contrainte de largeur : ce
/// harnais pose donc la taille de la vue de test avant le montage. La taille
/// logique vaut ici taille physique (ratio 1) pour que les largeurs du brief
/// (360, 400, 800, 1440 px) soient exactes, quel que soit le ratio réel de la
/// machine qui exécute les tests.
void setLogicalSize(
  Size logicalSize, {
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  final view = TestWidgetsFlutterBinding.ensureInitialized()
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
}

Widget appAtSize(
  String initialLocation,
  Size logicalSize, {
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  setLogicalSize(logicalSize, viewInsets: viewInsets);
  return appAt(initialLocation);
}

/// Les quatre libellés de navigation — la source unique est `AppShell`, le
/// test exige la **chaîne complète** : une version abrégée en amont
/// (« Biblio… ») ferait échouer `find.text`.
const List<String> _navLabels = [
  'Accueil',
  'Recherche',
  'Bibliothèque',
  'Réglages',
];

extension on WidgetTester {
  /// Vérifie qu'aucun libellé n'est tronqué silencieusement — le mode
  /// d'échec visé par le plan (Review Focus #2) : pas d'ellipsis coupant un
  /// titre. Deux garde-fous, chacun fait échouer le test si un futur
  /// `maxLines` + `TextOverflow.ellipsis` cesse de tenir :
  ///
  /// 1. `find.text` sur la chaîne **entière** — un libellé raccourci dans le
  ///    widget (« … » compris) n'est plus trouvé ;
  /// 2. `RenderParagraph.didExceedMaxLines == false` sur chaque paragraphe
  ///    rendu — une ellipsis appliquée à l'affichage est détectée même si la
  ///    chaîne complète est encore dans le widget.
  void expectTextIntact(Finder finder, String label) {
    expect(
      finder,
      findsWidgets,
      reason: 'libellé "$label" absent ou tronqué en amont',
    );
    for (final paragraph in renderObjectList<RenderParagraph>(finder)) {
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '"$label" tronqué par ellipsis à l\'affichage',
      );
    }
  }

  /// Les quatre libellés de navigation intacts + le titre de l'état vide de
  /// l'écran courant (Accueil et Bibliothèque partagent ce titre).
  void expectLabelsIntact() {
    for (final label in _navLabels) {
      expectTextIntact(find.text(label), label);
    }
    expectTextIntact(
      find.text("Aucun élément pour l'instant"),
      "Aucun élément pour l'instant",
    );
  }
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
  testWidgets('360 px: NavigationBar, aucun overflow, libellés intacts', (
    t,
  ) async {
    await t.pumpWidget(appAtSize('/', const Size(360, 740)));
    expect(find.byType(NavigationBar), findsOneWidget);
    t.expectLabelsIntact();
    expect(t.takeException(), isNull);
  });

  testWidgets('800 px: NavigationRail', (t) async {
    await t.pumpWidget(appAtSize('/', const Size(800, 900)));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    t.expectLabelsIntact();
    expect(t.takeException(), isNull);
  });

  testWidgets('1440 px: NavigationRail (affordance ≥ 600 px), aucun overflow', (
    t,
  ) async {
    await t.pumpWidget(appAtSize('/', const Size(1440, 900)));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    t.expectLabelsIntact();
    expect(t.takeException(), isNull);
  });

  testWidgets('360 px: titre long affiché en entier, aucune troncature', (
    t,
  ) async {
    // Titre délibérément long, nettement plus large que la surface utile à
    // 360 px : le mode d'échec visé est un `maxLines` + ellipsis coupant le
    // titre. Le composant partagé (`StateView`) porte le texte ; le test
    // exige la chaîne complète ET aucun dépassement de lignes au rendu.
    const longTitle =
        'Une chanson au titre délibérément très long pour éprouver la troncature '
        'à 360 px — Live at Wembley Stadium (2026 Remaster Deluxe)';
    setLogicalSize(const Size(360, 740));
    await t.pumpWidget(app(StateView.empty(title: longTitle)));
    expect(find.text(longTitle), findsOneWidget);
    expect(
      t.renderObject<RenderParagraph>(find.text(longTitle)).didExceedMaxLines,
      isFalse,
      reason: 'titre long tronqué par ellipsis à l\'affichage',
    );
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
