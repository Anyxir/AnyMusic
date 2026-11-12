import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter_sficon/flutter_sficon.dart';

/// Trouve les [AppIcon] rendant exactement [icon].
Finder findIcon(IconData icon) => find.byWidgetPredicate(
  (widget) => widget is AppIcon && widget.icon == icon,
  description: 'AppIcon(${icon.toString()})',
);

/// Premier [Text] de [ancestor] qui n'est **pas** le glyphe d'une [AppIcon] **ni** d'une [SFIcon] :
/// les deux se rendent par un `Text` de caractère privé — un test qui lit "le premier texte d'une tuile"
/// doit sauter ces glyphes pour lire le vrai contenu. Double saut pendant la migration 2026-11-12,
/// la branche SFIcon part en tâche 11 avec la suppression de find_sficon.dart.
Finder firstRealText(Finder ancestor) {
  final texts = find.descendant(of: ancestor, matching: find.byType(Text));
  for (final element in texts.evaluate()) {
    if (element.findAncestorWidgetOfExactType<AppIcon>() != null) continue;
    if (element.findAncestorWidgetOfExactType<SFIcon>() != null) continue;
    return find.byElementPredicate(
      (candidate) => identical(candidate, element),
    );
  }
  throw StateError('aucun texte hors icône sous $ancestor');
}
