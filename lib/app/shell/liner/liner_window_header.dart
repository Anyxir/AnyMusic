/// Header Liner (rapport §3 « Chrome de fenêtre », E-10/E-12 ; checklist
/// §10.4).
///
/// Ligne de 50 px au sommet de la carte flottante :
/// - **zone de glisser** : le bandeau déplace la fenêtre (`startDragging`) ;
///   un double-appui agrandit/restaurant (`toggleMaximize`) ;
/// - **contrôles de fenêtre** : trois boutons custom (34 px) dans une
///   pastille de verre de 46 px — réduire, agrandir ↔ restaurer, fermer ;
///   la pastille est désormais [LinerWindowControls], montée à la racine
///   de l'app par `LinerFloatingWindowControls` : elle reste visible sur
///   les routes de haut niveau qui démontent la coquille ;
/// - le survol du bouton « fermer » passe en rouge `#E81123`, jamais la
///   couleur seule (l'icône change de glyphe, le libellé sémantique reste) ;
/// - press : compression `.95`.
///
/// Aucun `Tooltip` Material : les boutons portent leur libellé **sémantique**
/// (`Semantics(label:)`) — le tooltip Liner du rail ne s'applique pas à une
/// icône de fenêtre déjà nommée.
library;

import 'dart:ui' show ImageFilter;

import 'package:anymusic/app/shell/liner/liner_metrics.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Header glissable du chrome bureau Liner — **logo + titre + zone de
/// glisser seulement** : les contrôles de fenêtre vivent dans
/// [LinerWindowControls], monté **une seule fois** à la racine de l'app
/// ([LinerFloatingWindowControls]) — sinon ils disparaissent avec la
/// coquille sur les routes de haut niveau (détail, lecteur, fiche artiste).
class LinerWindowHeader extends ConsumerWidget {
  const LinerWindowHeader({super.key, required this.title});

  /// Titre de la branche courante — affiché à gauche, après le logo.
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.linerTokens;
    final ops = ref.watch(windowOpsProvider);

    return SizedBox(
      key: const Key('liner-header'),
      height: linerHeaderHeight,
      child: Row(
        children: [
          // Zone de glisser : logo + titre + espace vide. Les contrôles de
          // fenêtre sont **hors** de la zone (cliquables, jamais déplaçables).
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => ops.startDragging(),
              onDoubleTap: () => ops.toggleMaximize(),
              child: Row(
                children: [
                  const SizedBox(width: 12),
                  const AppLogo(size: 30),
                  const SizedBox(width: 10),
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: tokens.textSizeMd,
                      fontWeight: tokens.weightSemiBold,
                      color: tokens.textPrimary,
                      fontFamily: tokens.fontDefault,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: linerHeaderTrailing),
        ],
      ),
    );
  }
}

/// Les trois boutons de fenêtre, dans leur pastille de verre.
///
/// Exposée publiquement : la pastille est montée **en superposition à la
/// racine** (`Positioned` dans le Stack du builder de `MaterialApp`), à la
/// même position absolue qu'au sein du header — elle survit donc à toutes
/// les routes, y compris celles qui démontent la coquille.
class LinerWindowControls extends StatelessWidget {
  const LinerWindowControls({super.key, required this.ops});

  final WindowOps ops;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return ClipRRect(
      borderRadius: BorderRadius.circular(linerWindowPillRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: linerWindowPillBlur,
          sigmaY: linerWindowPillBlur,
        ),
        child: Container(
          key: const Key('liner-window-pill'),
          height: linerWindowPillHeight,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: tokens.bgGlass,
            borderRadius: BorderRadius.circular(linerWindowPillRadius),
            border: Border.all(color: tokens.borderWhiteAlpha14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _LinerWindowButton(
                key: const Key('liner-window-minimize'),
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
                  return _LinerWindowButton(
                    key: Key(
                      maximized
                          ? 'liner-window-restore'
                          : 'liner-window-maximize',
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
              _LinerWindowButton(
                key: const Key('liner-window-close'),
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
class _LinerWindowButton extends StatefulWidget {
  const _LinerWindowButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  /// Bouton destructif (fermer) — survol rouge système Liner.
  final bool danger;

  @override
  State<_LinerWindowButton> createState() => _LinerWindowButtonState();
}

class _LinerWindowButtonState extends State<_LinerWindowButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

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
            scale: _pressed ? linerWindowPressScale : 1,
            // `active:scale-95` sur la base `duration-150` (rapport §6.1) —
            // coupée à 0 ms sous reduced-motion.
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : tokens.durationDefault,
            curve: tokens.easeExpoOut,
            child: Container(
              width: linerWindowButtonSize,
              height: linerWindowButtonSize,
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
