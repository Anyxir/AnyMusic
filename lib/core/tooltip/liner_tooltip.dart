/// Tooltip Liner (rapport §6.4, E-22, E-23 ; checklist §10.10).
///
/// Remplace le `title` natif du navigateur : le libellé est posé par le
/// widget, doublé en sémantique (`Semantics(tooltip:)`) et affiché dans un
/// overlay positionné **à côté** de la cible (12 px d'écart), jamais
/// au-dessus comme le `Tooltip` Material.
///
/// Contrat :
/// - apparition après 250 ms de survol (le pointeur ne « doit » pas voir un
///   tooltip au passage) ;
/// - sortie en 140 ms, easing expo-out (tokens Liner) ;
/// - le texte de la bulle est **exclu** de la sémantique : le libellé est
///   déjà porté par la cible (`Semantics(tooltip:)`), le doublonpeakerait
///   deux fois ;
/// - pas de tooltip natif : `data-no-tooltip` du rapport devient ici
///   l'absence de [LinerTooltip] autour de la cible.
library;

import 'dart:async';

import 'package:anymusic/app/shell/liner/liner_metrics.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Côté d'affichage du tooltip par rapport à sa cible.
enum LinerTooltipSide {
  /// Côté automatique (défaut Liner, rapport §6.4) : la bulle est **au-dessus**
  /// de la cible ; si la cible est collée au bord haut (`top < 38`), elle
  /// bascule **en dessous**.
  auto,

  /// À droite de la cible (rail, icônes).
  right,

  /// À gauche de la cible.
  left,

  /// Au-dessus de la cible.
  top,

  /// En dessous de la cible.
  bottom,
}

/// Bulle de tooltip Liner : survol d'une cible, libellé affiché à côté.
class LinerTooltip extends StatefulWidget {
  const LinerTooltip({
    super.key,
    required this.message,
    required this.child,
    this.side = LinerTooltipSide.right,
    this.offset = linerTooltipOffset,
    this.delay = linerTooltipDelay,
  });

  /// Libellé affiché — jamais vide (un tooltip muet est un bug d'IHM).
  final String message;

  /// Cible survolée.
  final Widget child;

  /// Côté d'affichage.
  final LinerTooltipSide side;

  /// Écart entre la cible et la bulle.
  final double offset;

  /// Délai avant apparition.
  final Duration delay;

  @override
  State<LinerTooltip> createState() => _LinerTooltipState();
}

class _LinerTooltipState extends State<LinerTooltip> {
  final ValueNotifier<bool> _visible = ValueNotifier<bool>(false);

  OverlayEntry? _entry;
  Timer? _showTimer;
  Timer? _hideTimer;

  /// Un affichage a déjà eu lieu : le passage suivant n'attend plus que le
  /// re-show de 40 ms (« 40 ms si déjà ouvert », rapport §6.4).
  bool _hasShown = false;

  @override
  void dispose() {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    _entry?.remove();
    _entry = null;
    _visible.dispose();
    super.dispose();
  }

  void _handleEnter(PointerEnterEvent event) {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    // Pendant la sortie, la bulle est encore là : retour immédiat. Sinon
    // 250 ms au premier passage, 40 ms dès le second.
    if (_entry != null && _visible.value) {
      _visible.value = true;
      return;
    }
    _showTimer = Timer(
      _hasShown ? linerTooltipReshow : widget.delay,
      _show,
    );
  }

  void _handleExit(PointerExitEvent event) {
    _showTimer?.cancel();
    _hideTimer?.cancel();
    if (_entry == null) return;
    // Fermeture différée de 350 ms : un survol qui traverse la cible ne
    // fait pas clignoter la bulle (rapport §6.4 « fermeture 350 ms »).
    _hideTimer = Timer(linerTooltipCloseDelay, () {
      _visible.value = false;
      _hideTimer = Timer(linerTooltipExit, () {
        _entry?.remove();
        _entry = null;
      });
    });
  }

  void _show() {
    if (!mounted || _entry != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;

    final origin = box.localToGlobal(Offset.zero);
    final size = box.size;

    final entry = OverlayEntry(
      builder: (context) => _positioned(context, origin, size),
    );
    _entry = entry;
    _hasShown = true;
    overlay.insert(entry);

    // La bulle apparaît après l'insertion : l'opacité part de 0 puis monte
    // (140 ms, expo-out) — jamais d'apparition sèche.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _visible.value = true;
    });
  }

  /// Positionne la bulle **sans mesurer** : la boîte de la cible suffit —
  /// la bulle est alignée dans une boîte de la taille de la cible, puis
  /// décalée du `offset` du côté demandé.
  Widget _positioned(BuildContext context, Offset origin, Size size) {
    final bubble = _LinerTooltipBubble(
      message: widget.message,
      visible: _visible,
    );

    // Side auto (rapport §6.4) : par défaut la bulle est au-dessus ; si la
    // cible est collée au bord haut (`top < 38`), elle bascule en dessous.
    final side = widget.side == LinerTooltipSide.auto
        ? (origin.dy < linerTooltipAutoFlipThreshold
              ? LinerTooltipSide.bottom
              : LinerTooltipSide.top)
        : widget.side;

    return switch (side) {
      LinerTooltipSide.right => Positioned(
        left: origin.dx + size.width + widget.offset,
        top: origin.dy,
        child: SizedBox(
          height: size.height,
          child: Align(alignment: Alignment.centerLeft, child: bubble),
        ),
      ),
      LinerTooltipSide.left => Positioned(
        left: origin.dx - widget.offset,
        top: origin.dy,
        child: SizedBox(
          height: size.height,
          child: Align(alignment: Alignment.centerRight, child: bubble),
        ),
      ),
      LinerTooltipSide.top => Positioned(
        left: origin.dx,
        top: origin.dy - widget.offset,
        child: SizedBox(
          width: size.width,
          child: Align(alignment: Alignment.bottomCenter, child: bubble),
        ),
      ),
      LinerTooltipSide.bottom => Positioned(
        left: origin.dx,
        top: origin.dy + size.height + widget.offset,
        child: SizedBox(
          width: size.width,
          child: Align(alignment: Alignment.topCenter, child: bubble),
        ),
      ),
      // Résolu plus haut : `auto` n'arrive jamais ici (jamais d'erreur
      // silencieuse — repli au-dessus, côté par défaut du rapport §6.4).
      LinerTooltipSide.auto => Positioned(
        left: origin.dx,
        top: origin.dy - widget.offset,
        child: SizedBox(
          width: size.width,
          child: Align(alignment: Alignment.bottomCenter, child: bubble),
        ),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: _handleEnter,
      onExit: _handleExit,
      child: Semantics(tooltip: widget.message, child: widget.child),
    );
  }
}

/// La bulle elle-même : fond du thème, rayon de jeton, opacité et échelle
/// animées (entrée/sortie 140 ms).
class _LinerTooltipBubble extends StatelessWidget {
  const _LinerTooltipBubble({required this.message, required this.visible});

  final String message;
  final ValueListenable<bool> visible;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (context, isVisible, child) => AnimatedOpacity(
        opacity: isVisible ? 1 : 0,
        duration: linerTooltipExit,
        curve: tokens.easeExpoOut,
        child: AnimatedScale(
          scale: isVisible ? 1 : 0.96,
          duration: linerTooltipExit,
          curve: tokens.easeExpoOut,
          child: child,
        ),
      ),
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.bgOverlay,
            borderRadius: BorderRadius.circular(tokens.radiusSm),
            border: Border.all(color: tokens.borderSecondary),
            boxShadow: [
              BoxShadow(
                color: const Color(0x33000000),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Text(
              message,
              style: TextStyle(
                fontSize: tokens.textSizeSm,
                color: tokens.textPrimary,
                fontFamily: tokens.fontDefault,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
