/// Compression au press style AnyMusic (rapport §6.1 : `active:scale-0.96`)
/// pour un bouton d'icône existant — le wrappe sans toucher à sa
/// sémantique, à ses couleurs ni à ses états `WidgetState`.
///
/// Même matière que les boutons de fenêtre et les destinations du rail :
/// l'appui écrase le bouton à [amButtonPressScale] puis le relâche.
/// `MediaQuery.disableAnimationsOf` ramène la durée à zéro — en reduced
/// motion le bouton ne bouge jamais (il garde son libellé et sa couleur).
///
/// Le pointeur est suivi par un `Listener` (jamais un `GestureDetector`) :
/// il ne participe pas à l'arène et ne peut donc pas voler le `tap` de
/// l'`IconButton` qu'il enveloppe.
library;

import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:flutter/material.dart';

/// Facteur de compression au press (rapport AnyMusic §6.1 : `active:scale-0.96`).
const double amButtonPressScale = 0.96;

/// Bouton enveloppé d'une compression au press — voir la doc de la
/// bibliothèque.
class AmPressScale extends StatefulWidget {
  const AmPressScale({
    super.key,
    required this.child,
    this.tokens,
    this.enabled = true,
    this.scale = amButtonPressScale,
  });

  /// Jetons du thème (durée de l'animation). Nuls → jetons du contexte.
  final AmTokens? tokens;

  /// Enfant bouton (`IconButton`…).
  final Widget child;

  /// Appui autorisé — un bouton désactivé ne s'écrase jamais.
  final bool enabled;

  /// Facteur de compression (0.96 = boutons §6.1 ; 0.95 = contrôles de
  /// fenêtre E-13).
  final double scale;

  @override
  State<AmPressScale> createState() => _AmPressScaleState();
}

class _AmPressScaleState extends State<AmPressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final tokens = widget.tokens ?? context.amTokens;
    return Listener(
      onPointerDown: (_) {
        if (widget.enabled) _setPressed(true);
      },
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.scale : 1,
        duration: reduce ? Duration.zero : tokens.durationFast,
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
