/// Zone de glisser de la fenêtre frameless (Windows).
///
/// La fenêtre native est sans barre de titre : les en-têtes des écrans
/// (grand titre de la coquille, barres des écrans de haut niveau) servent de
/// poignée — glisser déplace la fenêtre, double-clic l'agrandit ou la
/// restaure. Hors mode bureau, le widget est transparent et ne lit jamais
/// `windowOpsProvider` (le provider par défaut qui jette tient la porte).
library;

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class WindowDragArea extends ConsumerWidget {
  const WindowDragArea({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(amDesktopModeProvider)) return child;
    final ops = ref.watch(windowOpsProvider);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: (_) {
        if (!ops.fullscreen) ops.startDragging();
      },
      onDoubleTap: () =>
          ops.fullscreen ? ops.setFullscreen(false) : ops.toggleMaximize(),
      child: child,
    );
  }
}
