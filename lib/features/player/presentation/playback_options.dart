/// Vitesse de lecture et minuteur de veille : le bouton et sa fenêtre.
library;

import 'dart:async';

import 'package:anymusic/core/dialog/am_dialog.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/music_accent.dart';
import 'package:anymusic/features/player/sleep_timer.dart';
import 'package:anymusic/shared/formats/clock_format.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

const _tabular = [FontFeature.tabularFigures()];

/// `1.25` donne « 1,25× », `1` donne « 1× ».
String formatRate(double rate) {
  final text = rate.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '${text.replaceFirst('.', ',')}×';
}

/// Chronomètre au repos ; vitesse ou lune colorées quand un réglage est actif.
class PlaybackOptionsButton extends ConsumerWidget {
  const PlaybackOptionsButton({super.key, this.showTime = false});

  /// Écrit le temps restant à côté de la lune.
  final bool showTime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (rate, atEnd) = ref.watch(
      playerControllerProvider.select((s) => (s.rate, s.stopAtTrackEnd)),
    );
    final left = ref.watch(sleepTimerProvider);
    final asleep = left != null || atEnd;
    final accent = Theme.of(context).colorScheme.primary;
    final label = AppText.label.copyWith(color: accent, fontFeatures: _tabular);
    final active = [
      if (rate != 1) 'vitesse ${formatRate(rate)}',
      if (left != null) 'arrêt dans ${formatClockDuration(left)}',
      if (atEnd) 'arrêt à la fin du titre',
    ].join(', ');
    return IconButton(
      key: const Key('playback-options'),
      tooltip: active.isEmpty
          ? 'Vitesse et minuteur'
          : '${active[0].toUpperCase()}${active.substring(1)}',
      onPressed: () => unawaited(showPlaybackOptions(context)),
      icon: AmSwap(
        switchKey: (asleep, rate),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (asleep)
              AppIcon(MingCuteIcons.moonStarsFill, fontSize: 20, color: accent)
            else if (rate == 1)
              const AppIcon(
                MingCuteIcons.stopwatchLine,
                fontSize: 20,
                color: AppPalette.textSecondary,
              ),
            if (showTime && left != null)
              Text(formatClockDuration(left), style: label),
            if (rate != 1) Text(formatRate(rate), style: label),
          ],
        ),
      ),
    );
  }
}

Future<void> showPlaybackOptions(BuildContext context) => showAmDialog<void>(
  context: context,
  content: const MusicAccent(child: PlaybackOptions()),
  actions: [
    GlassDialogAction(
      label: 'Fermer',
      onPressed: () =>
          unawaited(Navigator.of(context, rootNavigator: true).maybePop()),
    ),
  ],
);

class PlaybackOptions extends ConsumerWidget {
  const PlaybackOptions({super.key});

  static const _rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playerControllerProvider.notifier);
    final sleep = ref.read(sleepTimerProvider.notifier);
    final (rate, atEnd) = ref.watch(
      playerControllerProvider.select((s) => (s.rate, s.stopAtTrackEnd)),
    );
    final left = ref.watch(sleepTimerProvider);
    final armed = left != null || atEnd;
    _Chip delay(int minutes) => _Chip(
      key: Key('sleep-$minutes'),
      label: minutes == 60 ? '1 h' : '$minutes min',
      onTap: () => sleep.start(Duration(minutes: minutes)),
    );
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Heading(
            title: 'Vitesse',
            value: formatRate(rate),
            highlighted: rate != 1,
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: Theme.of(context).colorScheme.primary,
              inactiveTrackColor: AppPalette.outline,
              thumbColor: AppPalette.textPrimary,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
              overlayColor: AppPalette.divider,
              tickMarkShape: SliderTickMarkShape.noTickMark,
            ),
            child: Slider(
              key: const Key('playback-rate-slider'),
              value: rate,
              min: PlayerNotifier.minRate,
              max: PlayerNotifier.maxRate,
              divisions: 30,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.lg,
              ),
              semanticFormatterCallback: formatRate,
              // Arrondi : 1.0500000000000003 ne serait plus une valeur nette.
              onChanged: (v) =>
                  unawaited(player.setRate((v * 20).round() / 20)),
            ),
          ),
          _ChipRow([
            for (final r in _rates)
              _Chip(
                key: Key('rate-$r'),
                label: formatRate(r),
                selected: rate == r,
                onTap: () => unawaited(player.setRate(r)),
              ),
          ]),
          const SizedBox(height: AppSpacing.xl),
          _Heading(
            title: 'Minuteur de veille',
            value: left != null
                ? formatClockDuration(left)
                : atEnd
                ? 'Fin du titre'
                : 'Arrêté',
            highlighted: armed,
          ),
          const SizedBox(height: AppSpacing.md),
          _ChipRow([delay(5), delay(15), delay(30)]),
          const SizedBox(height: AppSpacing.sm),
          _ChipRow([
            delay(45),
            delay(60),
            _Chip(
              key: const Key('sleep-track'),
              label: 'Fin du titre',
              selected: atEnd,
              onTap: sleep.atTrackEnd,
            ),
          ]),
          // La place des actions s'ouvre en douceur, sans saut de la fenêtre.
          AnimatedSize(
            duration: AppMotion.of(context, AppMotion.normal),
            curve: AppMotion.emphasized,
            alignment: Alignment.topCenter,
            child: !armed
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: _ChipRow([
                      if (left != null)
                        _Chip(
                          key: const Key('sleep-extend'),
                          label: '+ 5 min',
                          onTap: () => sleep.extend(const Duration(minutes: 5)),
                        ),
                      _Chip(
                        key: const Key('sleep-cancel'),
                        label: 'Annuler le minuteur',
                        flex: 2,
                        onTap: sleep.cancel,
                      ),
                    ]),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.title,
    required this.value,
    required this.highlighted,
  });

  final String title;
  final String value;
  final bool highlighted;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: AppText.section)),
      AnimatedDefaultTextStyle(
        duration: AppMotion.of(context, AppMotion.normal),
        style: AppText.section.copyWith(
          fontFeatures: _tabular,
          color: highlighted
              ? Theme.of(context).colorScheme.primary
              : AppPalette.textMuted,
        ),
        child: Text(value),
      ),
    ],
  );
}

class _ChipRow extends StatelessWidget {
  const _ChipRow(this.chips);

  final List<_Chip> chips;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 6,
    children: [
      for (final chip in chips) Expanded(flex: chip.flex, child: chip),
    ],
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.onTap,
    super.key,
    this.selected = false,
    this.flex = 1,
  });

  final String label;
  final VoidCallback onTap;
  final bool selected;
  final int flex;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      selected: selected,
      child: Pressable(
        onTap: onTap,
        builder: (context, highlighted) => AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.fast),
          height: AppSizes.minTarget,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: AppRadius.brMd,
            color: selected
                ? accent.withValues(alpha: 0.2)
                : AppPalette.textPrimary.withValues(
                    alpha: highlighted ? 0.14 : 0.07,
                  ),
            border: Border.all(
              color: selected ? accent : accent.withValues(alpha: 0),
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: AppText.label.copyWith(
                color: selected ? accent : AppPalette.textPrimary,
                fontFeatures: _tabular,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
