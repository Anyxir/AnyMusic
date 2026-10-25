// Contrat de visibilité des bascules (spec retours 2026-10-25, P4) :
//
// - L'état actif d'une bascule (mélange, répétition, muet) porte un signal
//   redondant NON-couleur — une pastille or sous l'icône (canal forme,
//   présent/absent, façon Spotify) : la couleur seule ne dit plus rien.
//   Espace réservé stable : aucun décalage au toggle.
// - Un bouton désactivé reste lisible — jamais le fantôme `onSurface` à 38 %
//   de Material sur verre sombre (cause la plus probable du retour « l'icône
//   disparaît au 2ᵉ clic »).
//
// TDD : écrits AVANT l'ajout du paramètre `toggle` + `disabledColor` dans
// lib/shared/widgets/icon_control_button.dart.
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/widgets/icon_control_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../find_sficon.dart';

/// Monte une bascule seule sous le vrai thème AnyMusic (jetons réels).
Future<void> _pumpBascule(
  WidgetTester t, {
  required bool active,
  bool toggle = true,
  bool enabled = true,
}) {
  return t.pumpWidget(
    app(
      Builder(
        builder: (context) {
          final tokens = AnymusicTokens.of(context);
          return IconControlButton(
            key: const Key('cut'),
            icon: ControlIcons.shuffle,
            active: active,
            toggle: toggle,
            activeColor: tokens.goldAccent,
            inactiveColor: tokens.textSecondary,
            onPressed: enabled ? () {} : null,
            semanticsLabel: 'Basculer le melange',
            tokens: tokens,
          );
        },
      ),
    ),
  );
}

void main() {
  testWidgets('pastille d etat actif : presence et absence par forme', (
    t,
  ) async {
    final dot = find.byKey(const Key('icon-control-active-dot'));

    await _pumpBascule(t, active: true);
    expect(dot, findsOneWidget, reason: 'actif -> pastille presente');

    await _pumpBascule(t, active: false);
    expect(dot, findsNothing, reason: 'inactif -> pastille absente');

    await _pumpBascule(t, active: true, toggle: false);
    expect(
      dot,
      findsNothing,
      reason: 'bouton momentanable (sans toggle) -> jamais de pastille',
    );
  });

  testWidgets('pastille : espace reserve, aucun décalage au toggle', (t) async {
    await _pumpBascule(t, active: false);
    final inactive = t.getSize(find.byKey(const Key('cut')));

    await _pumpBascule(t, active: true);
    final active = t.getSize(find.byKey(const Key('cut')));
    expect(
      active.height,
      inactive.height,
      reason: 'la pastille ne change pas la hauteur du controle',
    );
  });

  testWidgets('desactivation lisible : secondaire opaque, icône presente', (
    t,
  ) async {
    await _pumpBascule(t, active: false, enabled: false);
    final tokens = AnymusicTokens.of(t.element(find.byKey(const Key('cut'))));

    final iconButton = t.widget<IconButton>(find.byType(IconButton));
    expect(
      iconButton.style?.foregroundColor?.resolve(const {WidgetState.disabled}),
      tokens.textSecondary,
      reason: 'desactive = couleur secondaire lisible, jamais le fantome',
    );
    expect(
      findSfIcon(ControlIcons.shuffle),
      findsOneWidget,
      reason: 'le glyphe reste rendu meme desactive',
    );
  });
}
