import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anymusic/shared/icons/app_icon.dart';

/// Trouve les [AppIcon] rendant exactement [icon].
Finder findIcon(IconData icon) => find.byWidgetPredicate(
  (widget) => widget is AppIcon && widget.icon == icon,
  description: 'AppIcon(${icon.toString()})',
);

/// Premier [Text] de [ancestor] qui n'est **pas** le glyphe d'une [AppIcon] :
/// AppIcon se rend par un `Text` de caractère privé — un test qui lit "le premier texte d'une tuile"
/// doit sauter ces glyphes pour lire le vrai contenu.
Finder firstRealText(Finder ancestor) {
  final texts = find.descendant(of: ancestor, matching: find.byType(Text));
  for (final element in texts.evaluate()) {
    if (element.findAncestorWidgetOfExactType<AppIcon>() != null) continue;
    return find.byElementPredicate(
      (candidate) => identical(candidate, element),
    );
  }
  throw StateError('aucun texte hors icône sous $ancestor');
}
