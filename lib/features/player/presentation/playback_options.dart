/// Son, égaliseur et minuteur de veille : le bouton et sa fenêtre.
library;

import 'dart:async';

import 'package:anymusic/core/dialog/am_dialog.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/music_accent.dart';
import 'package:anymusic/features/player/presentation/option_widgets.dart';
import 'package:anymusic/features/player/presentation/sound_controls.dart';
import 'package:anymusic/features/player/sleep_timer.dart';
import 'package:anymusic/features/player/sound_controller.dart';
import 'package:anymusic/shared/formats/clock_format.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// `1.25` donne « 1,25× », `1` donne « 1× ».
String formatRate(double rate) {
  final text = rate.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '${text.replaceFirst('.', ',')}×';
}

/// Curseurs au repos ; colorés, avec vitesse ou lune, quand un réglage agit.
class PlaybackOptionsButton extends ConsumerWidget {
  const PlaybackOptionsButton({super.key, this.showTime = false});

  /// Écrit le temps restant à côté de la lune.
  final bool showTime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (rate, atEnd, remote) = ref.watch(
      playerControllerProvider.select(
        (s) => (s.rate, s.stopAtTrackEnd, s.remote != null),
      ),
    );
    final left = ref.watch(sleepTimerProvider);
    // En télécommande, les effets sont ceux de l'appareil qui joue.
    final effect =
        !remote && ref.watch(soundProvider.select((s) => s.current.hasEffect));
    final asleep = left != null || atEnd;
    final accent = Theme.of(context).colorScheme.primary;
    final label = AppText.label.copyWith(
      color: accent,
      fontFeatures: tabularFigures,
    );
    final active = [
      if (rate != 1) 'vitesse ${formatRate(rate)}',
      if (effect) 'effets sur le son',
      if (left != null) 'arrêt dans ${formatClockDuration(left)}',
      if (atEnd) 'arrêt à la fin du titre',
    ].join(', ');
    return IconButton(
      key: const Key('playback-options'),
      tooltip: active.isEmpty
          ? 'Son et minuteur'
          : '${active[0].toUpperCase()}${active.substring(1)}',
      onPressed: () => unawaited(showPlaybackOptions(context)),
      icon: AmSwap(
        switchKey: (asleep, rate, effect),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            if (asleep)
              AppIcon(MingCuteIcons.moonStarsFill, fontSize: 20, color: accent)
            else if (rate == 1 || effect)
              AppIcon(
                MingCuteIcons.settings6Line,
                fontSize: 20,
                color: effect ? accent : AppPalette.textSecondary,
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
  maxWidth: 420,
  content: const MusicAccent(child: _PlaybackTabs()),
  actions: [
    GlassDialogAction(
      label: 'Fermer',
      onPressed: () =>
          unawaited(Navigator.of(context, rootNavigator: true).maybePop()),
    ),
  ],
);

class _PlaybackTabs extends StatefulWidget {
  const _PlaybackTabs();

  @override
  State<_PlaybackTabs> createState() => _PlaybackTabsState();
}

class _PlaybackTabsState extends State<_PlaybackTabs> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    // La fenêtre occupe 85 % de l'écran, marges et bouton compris.
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.85 - 112,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OptionChips([
          for (final (i, label) in const [
            'Son',
            'Égaliseur',
            'Minuteur',
          ].indexed)
            OptionChip(
              key: Key('playback-tab-$i'),
              label: label,
              selected: _tab == i,
              onTap: () => setState(() => _tab = i),
            ),
        ]),
        const SizedBox(height: AppSpacing.lg),
        Flexible(
          child: SingleChildScrollView(
            key: ValueKey(_tab),
            child: const [SoundControls(), Equalizer(), SleepOptions()][_tab],
          ),
        ),
      ],
    ),
  );
}

class SleepOptions extends ConsumerWidget {
  const SleepOptions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sleep = ref.read(sleepTimerProvider.notifier);
    final atEnd = ref.watch(
      playerControllerProvider.select((s) => s.stopAtTrackEnd),
    );
    final left = ref.watch(sleepTimerProvider);
    final armed = left != null || atEnd;
    OptionChip delay(int minutes) => OptionChip(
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
          OptionHeading(
            title: 'Minuteur de veille',
            value: left != null
                ? formatClockDuration(left)
                : atEnd
                ? 'Fin du titre'
                : 'Arrêté',
            highlighted: armed,
          ),
          const SizedBox(height: AppSpacing.md),
          OptionChips([delay(5), delay(15), delay(30)]),
          const SizedBox(height: AppSpacing.sm),
          OptionChips([
            delay(45),
            delay(60),
            OptionChip(
              key: const Key('sleep-track'),
              label: 'Fin du titre',
              selected: atEnd,
              onTap: sleep.atTrackEnd,
            ),
          ]),
          OptionFold(
            open: armed,
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: OptionChips([
                if (left != null)
                  OptionChip(
                    key: const Key('sleep-extend'),
                    label: '+ 5 min',
                    onTap: () => sleep.extend(const Duration(minutes: 5)),
                  ),
                OptionChip(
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
