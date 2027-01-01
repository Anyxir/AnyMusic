/// Volume de l'app sur ordinateur : bouton muet, curseur et molette.
library;

import 'dart:async';

import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class VolumeControl extends ConsumerWidget {
  const VolumeControl({
    required this.enabled,
    required this.slider,
    this.width = 96,
    super.key,
  });

  /// Bouton muet utilisable.
  final bool enabled;

  /// Assez de place pour le curseur.
  final bool slider;

  /// Largeur du curseur.
  final double width;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playerControllerProvider.notifier);
    final (muted, volume) = ref.watch(
      playerControllerProvider.select((s) => (s.muted, s.volume)),
    );
    final heard = muted ? 0.0 : volume;
    return Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        GestureBinding.instance.pointerSignalResolver.register(event, (_) {
          final up = event.scrollDelta.dy < 0;
          unawaited(player.setVolume(heard + (up ? 0.05 : -0.05)));
        });
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerMuteButton(
            muted: heard == 0,
            enabled: enabled,
            // Volume descendu à zéro : le bouton ramène un son audible.
            onPressed: () => unawaited(
              !muted && volume == 0
                  ? player.setVolume(0.5)
                  : player.toggleMute(),
            ),
            tokens: context.amTokens,
          ),
          if (slider)
            SizedBox(
              width: width,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  activeTrackColor: Theme.of(context).colorScheme.primary,
                  inactiveTrackColor: AppPalette.outline,
                  thumbColor: AppPalette.textPrimary,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                  overlayColor: AppPalette.divider,
                ),
                child: Slider(
                  key: const Key('volume-slider'),
                  value: heard,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.lg,
                  ),
                  semanticFormatterCallback: (v) =>
                      'Volume ${(v * 100).round()} %',
                  onChanged: (v) => unawaited(player.setVolume(v)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
