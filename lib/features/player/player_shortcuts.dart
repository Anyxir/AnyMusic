/// Raccourcis clavier du lecteur, actifs partout dans l'app sur ordinateur,
/// sauf pendant la saisie d'un texte.
library;

import 'dart:async';

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/features/mini_player/mini_player_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Liste affichée dans les réglages.
const List<(String, String)> playerShortcutHelp = [
  ('Espace', 'Lire ou mettre en pause'),
  ('Ctrl + ← / →', 'Titre précédent ou suivant'),
  ('Maj + ← / →', 'Reculer ou avancer de 10 secondes'),
  ('Ctrl + ↑ / ↓', 'Monter ou baisser le volume'),
  ('M', 'Couper ou rétablir le son'),
  ('Ctrl + S', 'Changer de mode aléatoire'),
  ('Ctrl + R', 'Changer de mode de répétition'),
  ('Ctrl + M', 'Ouvrir le mini-lecteur'),
  ('F11', 'Plein écran'),
];

class PlayerShortcuts extends ConsumerWidget {
  const PlayerShortcuts({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(amDesktopModeProvider)) return child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onKeyEvent: (_, event) => _onKey(event, ref),
      child: child,
    );
  }

  KeyEventResult _onKey(KeyEvent event, WidgetRef ref) {
    if (event is KeyUpEvent || _typing()) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isAltPressed || keys.isMetaPressed) return KeyEventResult.ignored;
    final player = ref.read(playerControllerProvider.notifier);
    final volume = ref.read(playerControllerProvider).volume;
    final held = event is KeyRepeatEvent;
    final action = switch ((
      event.logicalKey,
      ctrl: keys.isControlPressed,
      shift: keys.isShiftPressed,
    )) {
      // Maintenues, ces touches se répètent.
      (LogicalKeyboardKey.arrowUp, ctrl: true, shift: false) =>
        () => player.setVolume(volume + 0.05),
      (LogicalKeyboardKey.arrowDown, ctrl: true, shift: false) =>
        () => player.setVolume(volume - 0.05),
      (LogicalKeyboardKey.arrowLeft, ctrl: false, shift: true) =>
        () => player.skip(const Duration(seconds: -10)),
      (LogicalKeyboardKey.arrowRight, ctrl: false, shift: true) =>
        () => player.skip(const Duration(seconds: 10)),
      // Les autres n'agissent qu'une fois par appui.
      (LogicalKeyboardKey.space, ctrl: false, shift: false) =>
        player.togglePlayPause,
      (LogicalKeyboardKey.arrowLeft, ctrl: true, shift: false) =>
        player.previous,
      (LogicalKeyboardKey.arrowRight, ctrl: true, shift: false) => player.next,
      (LogicalKeyboardKey.keyM, ctrl: false, shift: false) => player.toggleMute,
      (LogicalKeyboardKey.keyM, ctrl: true, shift: false) =>
        ref.read(miniPlayerProvider.notifier).open,
      (LogicalKeyboardKey.keyS, ctrl: true, shift: false) =>
        () async => player.cycleShuffle(),
      (LogicalKeyboardKey.keyR, ctrl: true, shift: false) =>
        () async => player.cycleRepeatMode(),
      _ => null,
    };
    if (action == null) return KeyEventResult.ignored;
    final repeats =
        event.logicalKey == LogicalKeyboardKey.arrowUp ||
        event.logicalKey == LogicalKeyboardKey.arrowDown ||
        keys.isShiftPressed;
    if (!held || repeats) unawaited(action());
    return KeyEventResult.handled;
  }

  static bool _typing() {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused != null &&
        (focused.widget is EditableText ||
            focused.findAncestorWidgetOfExactType<EditableText>() != null);
  }
}
