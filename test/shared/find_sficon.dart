// Helper de recherche des icônes SF pour les tests (migration
// flutter_sficon, 2026-10-24) : `find.byIcon` ne connaît que le widget
// `Icon` de Material, qui n'existe plus dans `lib/` (garde
// `sficon_gating_test.dart`). [findSfIcon] trouve un [SFIcon] par son
// `IconData`, à l'identique de `find.byIcon`.
import 'package:flutter/widgets.dart';
import 'package:flutter_sficon/flutter_sficon.dart';
import 'package:flutter_test/flutter_test.dart';

export 'package:flutter_sficon/flutter_sficon.dart';

/// Trouve les [SFIcon] rendant exactement [icon].
Finder findSfIcon(IconData icon) => find.byWidgetPredicate(
  (widget) => widget is SFIcon && widget.icon == icon,
  description: 'SFIcon(${icon.toString()})',
);

/// Premier [Text] de [ancestor] qui n'est **pas** le glyphe d'une [SFIcon] :
/// SFIcon se rend par un `Text` de caractère privé (plan Unicode des SF
/// Symbols) — un test qui lit « le premier texte d'une tuile » doit sauter
/// ces glyphes pour lire le vrai contenu.
Finder firstRealText(Finder ancestor) {
  final texts = find.descendant(of: ancestor, matching: find.byType(Text));
  for (final element in texts.evaluate()) {
    if (element.findAncestorWidgetOfExactType<SFIcon>() != null) continue;
    return find.byElementPredicate(
      (candidate) => identical(candidate, element),
    );
  }
  throw StateError('aucun texte hors icône sous $ancestor');
}
