/// Contrôles de la fenêtre frameless (Windows) : réduire, agrandir ↔
/// restaurer, fermer — trois boutons de 34 px dans une pastille de verre,
/// montée à la racine de l'app par `AmFloatingWindowControls` pour rester
/// visible sur toutes les routes. Le déplacement de la fenêtre passe par
/// `WindowDragArea` (en-têtes des écrans).
///
/// Le survol du bouton « fermer » passe en rouge `#E81123`, jamais la couleur
/// seule (l'icône change de glyphe, le libellé sémantique reste) ; press :
/// compression `.95`.
library;

import 'dart:ui' show ImageFilter;

import 'package:anymusic/app/shell/desktop/am_metrics.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:flutter/material.dart';

/// Les trois boutons de fenêtre, dans leur pastille de verre.
///
/// Exposée publiquement : la pastille est montée **en superposition à la
/// racine** (`Positioned` dans le Stack du builder de `MaterialApp`), à la
/// même position absolue qu'au sein du header — elle survit donc à toutes
/// les routes, y compris celles qui démontent la coquille.
class AmWindowControls extends StatelessWidget {
  const AmWindowControls({super.key, required this.ops});

  final WindowOps ops;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;

    return ClipRRect(
      borderRadius: BorderRadius.circular(amWindowPillRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: amWindowPillBlur,
          sigmaY: amWindowPillBlur,
        ),
        child: Container(
          key: const Key('am-window-pill'),
          height: amWindowPillHeight,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: tokens.bgGlass,
            borderRadius: BorderRadius.circular(amWindowPillRadius),
            border: Border.all(color: tokens.borderWhiteAlpha14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _AmWindowButton(
                key: const Key('am-window-minimize'),
                label: 'Réduire la fenêtre',
                icon: ControlIcons.windowMinimize,
                onPressed: ops.minimize,
              ),
              // L'icône suit l'état réel de la fenêtre (flux `maximizedChanged`) :
              // agrandir et restaurer ne sont jamais la même image.
              StreamBuilder<bool>(
                initialData: ops.maximized,
                stream: ops.maximizedChanged,
                builder: (context, snapshot) {
                  final maximized = snapshot.data ?? ops.maximized;
                  return _AmWindowButton(
                    key: Key(
                      maximized
                          ? 'am-window-restore'
                          : 'am-window-maximize',
                    ),
                    label: maximized
                        ? 'Restaurer la fenêtre'
                        : 'Agrandir la fenêtre',
                    icon: maximized
                        ? ControlIcons.windowRestore
                        : ControlIcons.windowMaximize,
                    onPressed: ops.toggleMaximize,
                  );
                },
              ),
              _AmWindowButton(
                key: const Key('am-window-close'),
                label: 'Fermer la fenêtre',
                icon: ControlIcons.windowClose,
                onPressed: ops.close,
                danger: true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un bouton de fenêtre : cible 34 px, survol (rouge pour « fermer »),
/// compression `.95` au press, libellé sémantique (jamais d'icône nue).
class _AmWindowButton extends StatefulWidget {
  const _AmWindowButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  /// Bouton destructif (fermer) — survol rouge système AnyMusic.
  final bool danger;

  @override
  State<_AmWindowButton> createState() => _AmWindowButtonState();
}

class _AmWindowButtonState extends State<_AmWindowButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;

    final background = _hovered
        ? (widget.danger ? tokens.windowCloseHover : tokens.borderWhiteAlpha14)
        : null;
    final foreground = _hovered
        ? (widget.danger ? tokens.btnPrimaryText : tokens.textPrimary)
        : tokens.textSecondary;

    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: AnimatedScale(
            scale: _pressed ? amWindowPressScale : 1,
            // `active:scale-95` sur la base `duration-150` (rapport §6.1) —
            // coupée à 0 ms sous reduced-motion.
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : tokens.durationDefault,
            curve: tokens.easeExpoOut,
            child: Container(
              width: amWindowButtonSize,
              height: amWindowButtonSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(tokens.radiusSm),
              ),
              child: AppIcon(widget.icon, fontSize: 16, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}
