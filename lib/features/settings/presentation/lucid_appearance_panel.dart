/// Panneau de réglages « Apparence » : fond animé, couleurs et panneaux,
/// d'après les réglages du thème Lucid. Chaque changement est visible
/// aussitôt derrière l'écran.
library;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class LucidAppearancePanel extends ConsumerWidget {
  const LucidAppearancePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(lucidAppearanceProvider);
    final change = ref.read(lucidAppearanceProvider.notifier).change;
    final living = look.background != LucidBackground.solid;
    final moving = look.background == LucidBackground.animated;

    return Column(
      key: const Key('appearance-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Section(
          title: 'Fond',
          children: [
            _Choice<LucidBackground>(
              title: 'Style du fond',
              value: look.background,
              options: const {
                LucidBackground.animated: 'Animé',
                LucidBackground.still: 'Figé',
                LucidBackground.solid: 'Noir uni',
              },
              onChanged: (v) => change((a) => a.copyWith(background: v)),
            ),
            _Reveal(
              visible: living,
              child: _Choice<LucidImageSource>(
                title: "Couleurs tirées de",
                value: look.imageSource,
                options: const {
                  LucidImageSource.track: 'Morceau en cours',
                  LucidImageSource.page: 'Page ouverte',
                },
                onChanged: (v) => change((a) => a.copyWith(imageSource: v)),
              ),
            ),
            _Reveal(
              visible: moving,
              child: _Toggle(
                key: const Key('appearance-pause-inactive'),
                title: 'Mettre en pause hors de la fenêtre',
                subtitle:
                    "Fige le fond quand une autre app est au premier plan.",
                value: look.pauseWhenInactive,
                onChanged: (v) =>
                    change((a) => a.copyWith(pauseWhenInactive: v)),
              ),
            ),
            _Reveal(
              visible: moving,
              child: _Range(
                title: 'Vitesse',
                value: look.speed,
                range: LucidAppearance.speedRange,
                step: 0.25,
                label: (v) => '× ${v.toStringAsFixed(2)}',
                onChanged: (v) => change((a) => a.copyWith(speed: v)),
              ),
            ),
          ],
        ),
        _Reveal(
          visible: living,
          child: _Section(
            title: 'Couleurs du fond',
            children: [
              _Range(
                title: 'Lueurs dorées',
                value: look.goldGlow,
                range: LucidAppearance.goldGlowRange,
                step: 10,
                label: _percent,
                onChanged: (v) => change((a) => a.copyWith(goldGlow: v)),
              ),
              _Range(
                title: 'Flou',
                value: look.blur,
                range: LucidAppearance.blurRange,
                step: 2,
                label: _pixels,
                onChanged: (v) => change((a) => a.copyWith(blur: v)),
              ),
              _Range(
                key: const Key('appearance-brightness'),
                title: 'Luminosité',
                value: look.brightness,
                range: LucidAppearance.brightnessRange,
                step: 5,
                label: _percent,
                onChanged: (v) => change((a) => a.copyWith(brightness: v)),
              ),
              _Range(
                title: 'Saturation',
                value: look.saturation,
                range: LucidAppearance.saturationRange,
                step: 10,
                label: _percent,
                onChanged: (v) => change((a) => a.copyWith(saturation: v)),
              ),
              _Range(
                title: 'Contraste',
                value: look.contrast,
                range: LucidAppearance.contrastRange,
                step: 5,
                label: _percent,
                onChanged: (v) => change((a) => a.copyWith(contrast: v)),
              ),
            ],
          ),
        ),
        _Section(
          title: 'Panneaux',
          children: [
            _Toggle(
              title: "Panneau À l'écoute",
              subtitle: 'Pochette, paroles et suite de la file, à droite.',
              value: look.nowPlayingPanel,
              onChanged: (v) => change((a) => a.copyWith(nowPlayingPanel: v)),
            ),
            _Toggle(
              title: 'Bannière de pochette',
              subtitle: "En haut des pages playlist et artiste.",
              value: look.pageBanner,
              onChanged: (v) => change((a) => a.copyWith(pageBanner: v)),
            ),
            _Range(
              title: 'Opacité',
              value: look.panelOpacity,
              range: LucidAppearance.panelOpacityRange,
              step: 5,
              label: _percent,
              onChanged: (v) => change((a) => a.copyWith(panelOpacity: v)),
            ),
            _Range(
              title: 'Contour',
              value: look.borderWidth,
              range: LucidAppearance.borderWidthRange,
              step: 0.5,
              label: (v) => '${v.toStringAsFixed(1)} px',
              onChanged: (v) => change((a) => a.copyWith(borderWidth: v)),
            ),
            _Range(
              title: 'Écart',
              value: look.panelGap,
              range: LucidAppearance.panelGapRange,
              step: 2,
              label: _pixels,
              onChanged: (v) => change((a) => a.copyWith(panelGap: v)),
            ),
            _Range(
              title: 'Arrondi',
              value: look.panelRadius,
              range: LucidAppearance.panelRadiusRange,
              step: 2,
              label: _pixels,
              onChanged: (v) => change((a) => a.copyWith(panelRadius: v)),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('appearance-reset'),
            onPressed: look == const LucidAppearance()
                ? null
                : ref.read(lucidAppearanceProvider.notifier).reset,
            icon: const AppIcon(MingCuteIcons.refresh1Line, fontSize: 18),
            label: const Text("Rétablir l'apparence d'origine"),
          ),
        ),
      ],
    );
  }
}

String _percent(double v) => '${v.round()} %';
String _pixels(double v) => '${v.round()} px';

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.lg),
    child: Material(
      color: const Color(0x12F5F2EC),
      shape: const RoundedRectangleBorder(
        borderRadius: AppRadius.brMd,
        side: BorderSide(color: AppGlass.rim),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: AppText.section),
            const SizedBox(height: AppSpacing.sm),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// Déplie ou replie un réglage sans objet dans le style de fond choisi.
class _Reveal extends StatelessWidget {
  const _Reveal({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: AppMotion.of(context, AppMotion.normal),
    curve: AppMotion.emphasized,
    alignment: Alignment.topCenter,
    child: visible ? child : const SizedBox(width: double.infinity),
  );
}

class _Choice<T extends Object> extends StatelessWidget {
  const _Choice({
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String title;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.lg,
      runSpacing: AppSpacing.sm,
      children: [
        Text(title, style: AppText.bodyStrong),
        SegmentedButton<T>(
          showSelectedIcon: false,
          segments: [
            for (final MapEntry(:key, :value) in options.entries)
              ButtonSegment(value: key, label: Text(value)),
          ],
          selected: {value},
          onSelectionChanged: (s) => onChanged(s.first),
        ),
      ],
    ),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title, style: AppText.bodyStrong),
    subtitle: Text(subtitle, style: AppText.secondary),
    value: value,
    onChanged: onChanged,
  );
}

class _Range extends StatelessWidget {
  const _Range({
    required this.title,
    required this.value,
    required this.range,
    required this.step,
    required this.label,
    required this.onChanged,
    super.key,
  });

  final String title;
  final double value;
  final (double, double) range;
  final double step;
  final String Function(double value) label;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final (min, max) = range;
    return Row(
      children: [
        SizedBox(width: 130, child: Text(title, style: AppText.bodyStrong)),
        Expanded(
          child: Slider(
            min: min,
            max: max,
            value: value.clamp(min, max),
            semanticFormatterCallback: label,
            onChanged: (v) => onChanged(
              (min + ((v - min) / step).round() * step).clamp(min, max),
            ),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(
            label(value),
            textAlign: TextAlign.end,
            style: AppText.secondary,
          ),
        ),
      ],
    );
  }
}
