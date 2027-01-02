/// Commandes du son : vitesse, tonalité, réverbération et égaliseur.
library;

import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/sound_settings.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/option_widgets.dart';
import 'package:anymusic/features/player/presentation/playback_options.dart';
import 'package:anymusic/features/player/sound_controller.dart';
import 'package:anymusic/features/settings/presentation/setting_widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// `1.5` donne « +1,5 », `-2` donne « −2 ».
String formatSigned(double value) {
  final text = value.abs().toStringAsFixed(1).replaceFirst('.0', '');
  if (text == '0') return '0';
  return '${value < 0 ? '−' : '+'}${text.replaceFirst('.', ',')}';
}

String _formatPitch(double pitch) =>
    '${formatSigned(pitch)} demi-ton${pitch.abs() >= 1.95 ? 's' : ''}';

/// Vrai si un autre appareil joue : seule sa vitesse se règle d'ici.
final _remoteProvider = Provider<bool>(
  (ref) => ref.watch(playerControllerProvider.select((s) => s.remote != null)),
);

class _RemoteNotice extends StatelessWidget {
  const _RemoteNotice();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.lg),
    child: Text(
      'La musique joue sur un autre appareil : la tonalité, la réverbération '
      'et l’égaliseur se règlent sur cet appareil-là.',
      style: AppText.secondary,
    ),
  );
}

class SoundControls extends ConsumerWidget {
  const SoundControls({super.key});

  static const _rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  /// Réglages tout faits : ils ne touchent pas à l'égaliseur.
  static const _moods = [
    (name: 'Normal', rate: 1.0, reverb: 0.0),
    (name: 'Ralenti rêveur', rate: 0.85, reverb: 0.45),
    (name: 'Accéléré', rate: 1.2, reverb: 0.0),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(playerControllerProvider.notifier);
    final control = ref.read(soundProvider.notifier);
    final sound = ref.watch(soundProvider);
    final now = sound.current;
    final remote = ref.watch(_remoteProvider);
    final (rate, hasSong) = ref.watch(
      playerControllerProvider.select((s) => (s.rate, s.song != null)),
    );
    final pitch = now.heardPitch;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!remote) ...[
            OptionChips([
              for (final m in _moods)
                OptionChip(
                  key: Key('mood-${m.name}'),
                  label: m.name,
                  selected:
                      now.rate == m.rate &&
                      now.reverbOn == m.reverb > 0 &&
                      (m.rate == 1 ? pitch == 0 : now.linked),
                  onTap: () => control.set(
                    now.copyWith(
                      rate: m.rate,
                      pitch: 0,
                      linked: m.rate != 1,
                      reverbOn: m.reverb > 0,
                      reverbLevel: m.reverb > 0 ? m.reverb : null,
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: AppSpacing.xl),
          ],
          OptionHeading(
            title: 'Vitesse',
            value: formatRate(rate),
            highlighted: rate != 1,
          ),
          SliderTheme(
            data: optionSliderTheme(context),
            child: Slider(
              key: const Key('playback-rate-slider'),
              value: rate,
              min: PlayerNotifier.minRate,
              max: PlayerNotifier.maxRate,
              divisions: 30,
              padding: optionSliderPadding,
              semanticFormatterCallback: formatRate,
              // Arrondi : 1.0500000000000003 ne serait plus une valeur nette.
              onChanged: (v) =>
                  unawaited(player.setRate((v * 20).round() / 20)),
            ),
          ),
          OptionChips([
            for (final r in _rates)
              OptionChip(
                key: Key('rate-$r'),
                label: formatRate(r),
                selected: rate == r,
                onTap: () => unawaited(player.setRate(r)),
              ),
          ]),
          if (remote)
            const _RemoteNotice()
          else ...[
            const SizedBox(height: AppSpacing.xl),
            OptionHeading(
              title: 'Tonalité',
              value: _formatPitch(pitch),
              highlighted: pitch.abs() > 0.01,
            ),
            SliderTheme(
              data: optionSliderTheme(context),
              child: Slider(
                key: const Key('pitch-slider'),
                value: pitch.clamp(-maxPitch, maxPitch),
                min: -maxPitch,
                max: maxPitch,
                divisions: 48,
                padding: optionSliderPadding,
                semanticFormatterCallback: _formatPitch,
                onChanged: (v) => control.setPitch((v * 2).round() / 2),
              ),
            ),
            SettingToggle(
              switchKey: const Key('sound-link'),
              value: now.linked,
              onChanged: control.setLinked,
              title: 'Lier vitesse et tonalité',
              subtitle: 'Comme un vinyle : plus vite, plus aigu.',
            ),
            const Divider(height: 1, color: AppPalette.divider),
            SettingToggle(
              switchKey: const Key('sound-reverb'),
              value: now.reverbOn,
              onChanged: (v) => control.set(now.copyWith(reverbOn: v)),
              title: 'Réverbération',
              subtitle: sound.reverbAvailable
                  ? 'L’écho d’une grande salle.'
                  : 'Indisponible sur cet appareil.',
            ),
            OptionFold(
              open: now.reverbOn,
              child: Row(
                children: [
                  Expanded(
                    child: SliderTheme(
                      data: optionSliderTheme(context),
                      child: Slider(
                        key: const Key('reverb-slider'),
                        value: now.reverbLevel,
                        min: 0.05,
                        divisions: 19,
                        padding: optionSliderPadding,
                        semanticFormatterCallback: _percent,
                        onChanged: (v) => control.set(
                          now.copyWith(reverbLevel: (v * 20).round() / 20),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      _percent(now.reverbLevel),
                      textAlign: TextAlign.end,
                      style: AppText.label.copyWith(
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppPalette.divider),
            SettingToggle(
              switchKey: const Key('sound-keep'),
              value: sound.keep,
              onChanged: control.setKeep,
              title: 'Garder au titre suivant',
              subtitle: sound.keep
                  ? 'Vitesse, tonalité et réverbération restent.'
                  : 'Chaque nouveau titre repart à la normale.',
            ),
            if (hasSong) ...[
              const Divider(height: 1, color: AppPalette.divider),
              SettingToggle(
                switchKey: const Key('sound-song'),
                value: sound.savedForSong,
                onChanged: control.setSavedForSong,
                title: 'Retenir pour ce titre',
                subtitle:
                    'Ce titre retrouve toujours ces réglages, égaliseur '
                    'compris.',
              ),
            ],
          ],
        ],
      ),
    );
  }

  static String _percent(double v) => '${(v * 100).round()} %';
}

/// Dix bandes, préréglages fournis et préréglages de l'utilisateur.
class Equalizer extends ConsumerStatefulWidget {
  const Equalizer({super.key});

  static const List<EqPreset> presets = [
    (name: 'Plat', gains: SoundSettings.flat),
    (name: 'Basses', gains: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0]),
    (name: 'Voix', gains: [-3, -2, -1, 0, 2, 3.5, 4, 2.5, 0, -1]),
    (name: 'Aigus', gains: [0, 0, 0, 0, 0, 0, 1.5, 3, 4.5, 5]),
    (name: 'Chaleur', gains: [2, 2.5, 3, 2, 0.5, 0, -1, -1.5, -2, -2.5]),
    (name: 'Rap', gains: [5, 4.5, 2, 0.5, -1, 0, 1, 1.5, 2, 2]),
    (name: 'Pop', gains: [-1, 0.5, 2, 2.5, 1.5, 0, 0.5, 1.5, 2, 2.5]),
    (name: 'Électro', gains: [5, 4, 1, -1, -1.5, 0, 1, 2.5, 3.5, 4]),
    (name: 'Rock', gains: [4, 3, 1.5, 0, -1, -0.5, 1, 2.5, 3, 3]),
    (name: 'Jazz', gains: [2.5, 2, 1, 1.5, -1, -1, 0, 1, 2, 2.5]),
    (name: 'Classique', gains: [3, 2, 1, 0, 0, 0, -0.5, 1, 2, 3]),
    (name: 'Nuit', gains: [-6, -4, -2, 0, 1.5, 2, 1.5, 0, -2, -4]),
  ];

  @override
  ConsumerState<Equalizer> createState() => _EqualizerState();
}

class _EqualizerState extends ConsumerState<Equalizer> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (_name.text.trim().isEmpty) return;
    ref.read(soundProvider.notifier).savePreset(_name.text);
    _name.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(_remoteProvider)) return const _RemoteNotice();
    final control = ref.read(soundProvider.notifier);
    final sound = ref.watch(soundProvider);
    final now = sound.current;
    bool chosen(EqPreset p) => now.eqOn && listEquals(p.gains, now.gains);
    void use(EqPreset p) =>
        control.set(now.copyWith(eqOn: true, gains: p.gains));
    final full = sound.presets.length >= SoundController.maxPresets;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingToggle(
            switchKey: const Key('eq-switch'),
            value: now.eqOn,
            onChanged: (v) => control.set(now.copyWith(eqOn: v)),
            title: 'Égaliseur',
            subtitle:
                'Le volume baisse un peu quand une bande monte, pour ne pas '
                'saturer.',
          ),
          const SizedBox(height: AppSpacing.sm),
          AnimatedOpacity(
            duration: AppMotion.of(context, AppMotion.normal),
            opacity: now.eqOn ? 1 : 0.5,
            child: Row(
              children: [
                for (final (i, gain) in now.gains.indexed)
                  Expanded(
                    child: _Band(
                      band: i,
                      gain: gain,
                      onChanged: (v) => control.setBand(i, v),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          for (var row = 0; row < Equalizer.presets.length; row += 4)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: OptionChips([
                for (final p in Equalizer.presets.skip(row).take(4))
                  OptionChip(
                    key: Key('eq-${p.name}'),
                    label: p.name,
                    selected: chosen(p),
                    onTap: () => use(p),
                  ),
              ]),
            ),
          const SizedBox(height: AppSpacing.md),
          Text('Mes préréglages', style: AppText.section),
          const SizedBox(height: AppSpacing.sm),
          if (sound.presets.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in sound.presets)
                    InputChip(
                      key: Key('eq-mine-${p.name}'),
                      label: Text(p.name),
                      selected: chosen(p),
                      showCheckmark: false,
                      onPressed: () => use(p),
                      deleteButtonTooltipMessage: 'Supprimer ${p.name}',
                      onDeleted: () => control.deletePreset(p.name),
                    ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('eq-name'),
                  controller: _name,
                  maxLength: 24,
                  onSubmitted: (_) => _save(),
                  decoration: InputDecoration(
                    isDense: true,
                    counterText: '',
                    hintText: full
                        ? '${SoundController.maxPresets} préréglages au maximum'
                        : 'Nom du préréglage',
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              TextButton(
                key: const Key('eq-save'),
                onPressed: _save,
                child: const Text('Enregistrer'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Une fréquence : curseur vertical, double appui pour revenir à 0.
class _Band extends StatelessWidget {
  const _Band({
    required this.band,
    required this.gain,
    required this.onChanged,
  });

  final int band;
  final double gain;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final hz = eqBands[band];
    final small = AppText.label.copyWith(
      fontSize: 11,
      fontFeatures: tabularFigures,
    );
    return GestureDetector(
      onDoubleTap: () => onChanged(0),
      child: Column(
        children: [
          Text(
            formatSigned(gain),
            maxLines: 1,
            softWrap: false,
            style: small.copyWith(
              color: gain == 0
                  ? AppPalette.textMuted
                  : Theme.of(context).colorScheme.primary,
            ),
          ),
          SizedBox(
            height: 168,
            child: RotatedBox(
              quarterTurns: 3,
              child: SliderTheme(
                // Le zéro est au milieu : seule la poignée prend la couleur.
                data: optionSliderTheme(context).copyWith(
                  activeTrackColor: AppPalette.outline,
                  thumbColor: gain == 0
                      ? null
                      : Theme.of(context).colorScheme.primary,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                ),
                child: Slider(
                  key: Key('eq-band-$band'),
                  value: gain,
                  min: -eqMaxDb,
                  max: eqMaxDb,
                  divisions: 48,
                  semanticFormatterCallback: (v) =>
                      '$hz hertz, ${formatSigned(v)} décibels',
                  onChanged: onChanged,
                ),
              ),
            ),
          ),
          Text(
            hz < 1000 ? '$hz' : '${hz ~/ 1000}k',
            maxLines: 1,
            softWrap: false,
            style: small.copyWith(color: AppPalette.textMuted),
          ),
        ],
      ),
    );
  }
}
