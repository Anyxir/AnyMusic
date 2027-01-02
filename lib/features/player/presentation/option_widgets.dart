/// Briques des réglages du lecteur : titre avec sa valeur, curseur, pastilles.
library;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:flutter/material.dart';

const tabularFigures = [FontFeature.tabularFigures()];

SliderThemeData optionSliderTheme(BuildContext context) =>
    SliderTheme.of(context).copyWith(
      trackHeight: 4,
      activeTrackColor: Theme.of(context).colorScheme.primary,
      inactiveTrackColor: AppPalette.outline,
      thumbColor: AppPalette.textPrimary,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      overlayColor: AppPalette.divider,
      tickMarkShape: SliderTickMarkShape.noTickMark,
    );

const optionSliderPadding = EdgeInsets.symmetric(
  horizontal: AppSpacing.sm,
  vertical: AppSpacing.lg,
);

/// Ouvre ou ferme [child] en douceur, sans saut de ce qui suit.
class OptionFold extends StatelessWidget {
  const OptionFold({required this.open, required this.child, super.key});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: AppMotion.of(context, AppMotion.normal),
    curve: AppMotion.emphasized,
    alignment: Alignment.topCenter,
    child: open ? child : const SizedBox(width: double.infinity),
  );
}

class OptionHeading extends StatelessWidget {
  const OptionHeading({
    required this.title,
    required this.value,
    required this.highlighted,
    super.key,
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
          fontFeatures: tabularFigures,
          color: highlighted
              ? Theme.of(context).colorScheme.primary
              : AppPalette.textMuted,
        ),
        child: Text(value),
      ),
    ],
  );
}

class OptionChips extends StatelessWidget {
  const OptionChips(this.chips, {super.key});

  final List<OptionChip> chips;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 6,
    children: [
      for (final chip in chips) Expanded(flex: chip.flex, child: chip),
    ],
  );
}

class OptionChip extends StatelessWidget {
  const OptionChip({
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
                fontFeatures: tabularFigures,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
