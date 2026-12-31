/// Plein écran de la fenêtre : bouton, et touches F11 (bascule) et Échap
/// (sortie). Sans effet hors mode bureau.
library;

import 'dart:async';

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reconstruit [builder] à chaque entrée ou sortie du plein écran.
class WindowFullscreenBuilder extends StatelessWidget {
  const WindowFullscreenBuilder({
    required this.ops,
    required this.builder,
    super.key,
  });

  final WindowOps ops;
  final Widget Function(BuildContext context, bool fullscreen) builder;

  @override
  Widget build(BuildContext context) => StreamBuilder<bool>(
    initialData: ops.fullscreen,
    stream: ops.fullscreenChanged,
    builder: (context, _) => builder(context, ops.fullscreen),
  );
}

class WindowFullscreenButton extends ConsumerWidget {
  const WindowFullscreenButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(amDesktopModeProvider)) return const SizedBox.shrink();
    final ops = ref.watch(windowOpsProvider);
    return WindowFullscreenBuilder(
      ops: ops,
      builder: (context, fullscreen) => IconButton(
        key: const Key('window-fullscreen'),
        tooltip: fullscreen
            ? 'Quitter le plein écran (Échap)'
            : 'Plein écran (F11)',
        onPressed: () => unawaited(ops.setFullscreen(!fullscreen)),
        icon: AppIcon(
          fullscreen
              ? MingCuteIcons.fullscreenExit2Line
              : MingCuteIcons.fullscreen2Line,
          fontSize: 20,
          color: fullscreen
              ? Theme.of(context).colorScheme.primary
              : AppPalette.textSecondary,
        ),
      ),
    );
  }
}

/// Écoute F11 et Échap pour tout [child].
class WindowFullscreenKeys extends ConsumerWidget {
  const WindowFullscreenKeys({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(amDesktopModeProvider)) return child;
    final ops = ref.watch(windowOpsProvider);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final leave =
            event.logicalKey == LogicalKeyboardKey.escape &&
            ops.fullscreen &&
            !_closesSomething();
        if (event.logicalKey != LogicalKeyboardKey.f11 && !leave) {
          return KeyEventResult.ignored;
        }
        unawaited(ops.setFullscreen(!ops.fullscreen));
        return KeyEventResult.handled;
      },
      child: child,
    );
  }

  /// Une fenêtre de dialogue ou un menu est ouvert : Échap le ferme d'abord.
  static bool _closesSomething() {
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null) return false;
    const intent = DismissIntent();
    return Actions.maybeFind<DismissIntent>(
          focused,
          intent: intent,
        )?.isEnabled(intent) ??
        false;
  }
}
