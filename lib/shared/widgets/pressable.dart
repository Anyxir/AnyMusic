// Zone interactive commune aux cartes : souris (survol + curseur main),
// clavier (focus visible, Entrée / Espace), toucher (léger enfoncement).
// Le builder reçoit `highlighted` (survol, focus ou appui) pour que chaque
// carte dessine son propre retour visuel, cohérent dans toute l'app.

import 'package:flutter/material.dart';

import 'package:anymusic/core/theme/design_tokens.dart';

class Pressable extends StatefulWidget {
  const Pressable({
    required this.builder,
    required this.onTap,
    super.key,
    this.onLongPress,
    this.focusNode,
    this.autofocus = false,
  });

  final Widget Function(BuildContext context, bool highlighted) builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  var _hover = false;
  var _focus = false;
  var _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final highlighted = enabled && (_hover || _focus);
    return FocusableActionDetector(
      enabled: enabled,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor: enabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: AppMotion.of(context, AppMotion.fast),
          curve: AppMotion.enter,
          child: widget.builder(context, highlighted),
        ),
      ),
    );
  }
}
