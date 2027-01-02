/// Pages de réglages de l'app elle-même : lecture, mini-lecteur, stockage,
/// raccourcis, Discord, à propos.
library;

import 'dart:async';

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/app_version.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/data/covers/offline_videos.dart';
import 'package:anymusic/data/lyrics/lyrics_repository.dart';
import 'package:anymusic/features/downloads/download_preferences.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:anymusic/features/mini_player/mini_player_controller.dart';
import 'package:anymusic/features/player/discord_presence.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/player_shortcuts.dart';
import 'package:anymusic/features/player/presentation/playback_options.dart';
import 'package:anymusic/features/player/presentation/sound_controls.dart';
import 'package:anymusic/features/search/search_history.dart';
import 'package:anymusic/features/settings/presentation/setting_widgets.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SoundPanel extends StatelessWidget {
  const SoundPanel({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsCard(children: [SoundControls()]),
      SettingsCard(children: [Equalizer()]),
    ],
  );
}

/// Sur téléphone : le son s'ouvre dans sa fenêtre. Dans la page, un doigt qui
/// défile déplacerait les curseurs verticaux de l'égaliseur.
class SoundShortcut extends StatelessWidget {
  const SoundShortcut({super.key});

  @override
  Widget build(BuildContext context) => SettingsCard(
    rows: true,
    children: [
      SettingRow(
        title: 'Réglages du son',
        subtitle: 'Aussi dans le lecteur, avec le bouton des curseurs.',
        trailing: TextButton(
          key: const Key('open-sound'),
          onPressed: () => unawaited(showPlaybackOptions(context)),
          child: const Text('Ouvrir'),
        ),
      ),
    ],
  );
}

class PlaybackPanel extends ConsumerWidget {
  const PlaybackPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(lucidAppearanceProvider);
    final change = ref.read(lucidAppearanceProvider.notifier).change;
    final searches = ref.watch(searchHistoryProvider).value?.length ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SettingsCard(children: [SleepOptions()]),
        SettingsCard(
          title: 'Affichage',
          rows: true,
          children: [
            SettingToggle(
              switchKey: const Key('playback-canvas-switch'),
              value: look.canvas,
              onChanged: (v) => change((a) => a.copyWith(canvas: v)),
              title: 'Petite vidéo du morceau',
              subtitle: 'Remplace la pochette quand le morceau en a une.',
            ),
          ],
        ),
        SettingsCard(
          title: 'Recherche',
          rows: true,
          children: [
            SettingRow(
              title: 'Recherches récentes',
              subtitle: switch (searches) {
                0 => 'Aucune recherche enregistrée.',
                1 => '1 recherche, gardée sur cet appareil.',
                _ => '$searches recherches, gardées sur cet appareil.',
              },
              trailing: TextButton(
                key: const Key('clear-search-history'),
                onPressed: searches == 0
                    ? null
                    : () => unawaited(
                        ref.read(searchHistoryProvider.notifier).clear(),
                      ),
                child: const Text('Effacer'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class MiniPlayerPanel extends ConsumerWidget {
  const MiniPlayerPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mini = ref.watch(miniPlayerProvider);
    final notifier = ref.read(miniPlayerProvider.notifier);
    final playing = ref.watch(
      playerControllerProvider.select((s) => s.song != null),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          rows: true,
          children: [
            SettingToggle(
              switchKey: const Key('mini-auto-switch'),
              value: mini.auto,
              onChanged: (v) => unawaited(notifier.setAuto(v)),
              title: 'Ouvrir en réduisant la fenêtre',
              subtitle:
                  'La fenêtre devient une pastille, toujours visible, dès '
                  'qu’un morceau est chargé.',
            ),
            SettingToggle(
              switchKey: const Key('mini-lyrics-switch'),
              value: mini.lyrics,
              onChanged: (v) => unawaited(notifier.setLyrics(v)),
              title: 'Paroles sous la pastille',
              subtitle: 'La ligne chantée, quand ses paroles sont minutées.',
            ),
            SettingRow(
              wraps: true,
              title: 'Position',
              subtitle: 'En haut de l’écran, ou là où vous la déposez.',
              trailing: SegmentedButton<MiniAnchor>(
                key: const Key('mini-anchor'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: MiniAnchor.left, label: Text('Gauche')),
                  ButtonSegment(
                    value: MiniAnchor.center,
                    label: Text('Centre'),
                  ),
                  ButtonSegment(value: MiniAnchor.right, label: Text('Droite')),
                ],
                selected: {mini.anchor},
                onSelectionChanged: (s) =>
                    unawaited(notifier.setAnchor(s.first)),
              ),
            ),
            SettingRow(
              title: 'Ouvrir maintenant',
              subtitle: playing ? null : 'Lancez d’abord un morceau.',
              trailing: FilledButton(
                key: const Key('mini-open'),
                onPressed: playing ? () => unawaited(notifier.open()) : null,
                child: const Text('Ouvrir'),
              ),
            ),
          ],
        ),
        const SettingsCard(
          title: 'Gestes',
          rows: true,
          children: [
            _KeyRow('Rouvrir AnyMusic', 'Double-clic'),
            _KeyRow('Déplacer la pastille', 'Glisser'),
            _KeyRow('Reculer ou avancer de 5 secondes', 'Molette'),
            _KeyRow('Ranger la pastille', 'Clic droit'),
          ],
        ),
      ],
    );
  }
}

/// Place prise par les paroles gardées pour les morceaux non téléchargés.
final _lyricsCacheBytesProvider = FutureProvider.autoDispose<int>(
  (ref) async => await ref.watch(lyricsCacheProvider)?.bytesUsed() ?? 0,
);

class DownloadsPanel extends ConsumerWidget {
  const DownloadsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auto =
        ref.watch(downloadPreferencesProvider).value?.autoDownloadLikes ??
        false;
    final (count, used) = ref.watch(
      downloadsControllerProvider.select((s) => (s.tracks.length, s.bytesUsed)),
    );
    final videos = ref.watch(offlineVideosProvider)?.bytesUsed ?? 0;
    final lyrics = ref.watch(_lyricsCacheBytesProvider).value ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          title: 'Auto-téléchargement',
          rows: true,
          children: [
            SettingToggle(
              switchKey: const Key('downloads-auto-switch'),
              value: auto,
              onChanged: (next) => unawaited(
                ref
                    .read(downloadPreferencesProvider.notifier)
                    .setAutoDownloadLikes(next),
              ),
              title: 'Télécharger automatiquement les titres aimés',
              subtitle:
                  'Désactiver ne supprime rien : les fichiers déjà '
                  'téléchargés restent en place.',
            ),
          ],
        ),
        SettingsCard(
          title: 'Stockage',
          children: [
            if (used != null)
              _StorageBar(
                count: count,
                parts: [
                  (
                    'Musique',
                    (used - videos).clamp(0, used),
                    Theme.of(context).colorScheme.primary,
                  ),
                  ('Vidéos', videos, AppPalette.info),
                  ('Paroles', lyrics, AppPalette.success),
                ],
              ),
            if (lyrics > 0)
              SettingRow(
                title: 'Paroles des morceaux écoutés',
                subtitle: 'Gardées pour s’afficher aussitôt.',
                trailing: TextButton(
                  key: const Key('clear-lyrics-cache'),
                  onPressed: () async {
                    await ref.read(lyricsCacheProvider)?.clear();
                    ref.invalidate(_lyricsCacheBytesProvider);
                  },
                  child: const Text('Vider'),
                ),
              ),
            Text(
              downloadPrivateStorageNote,
              key: const Key('downloads-private-note'),
              style: AppText.secondary,
            ),
          ],
        ),
      ],
    );
  }
}

/// Total en grand, puis une barre partagée et sa légende.
class _StorageBar extends StatelessWidget {
  const _StorageBar({required this.count, required this.parts});

  final int count;
  final List<(String, int, Color)> parts;

  @override
  Widget build(BuildContext context) {
    final total = parts.fold(0, (sum, p) => sum + p.$2);
    final shown = [
      for (final p in parts)
        if (p.$2 > 0) p,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(formatDownloadBytes(total), style: AppText.h1),
          Text(
            count == 1 ? '1 morceau hors ligne' : '$count morceaux hors ligne',
            style: AppText.secondary,
          ),
          const SizedBox(height: AppSpacing.md),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: AppRadius.brPill,
              child: SizedBox(
                height: 10,
                child: ColoredBox(
                  color: AppPalette.divider,
                  child: Row(
                    children: [
                      for (final (i, (_, bytes, color)) in shown.indexed) ...[
                        if (i > 0) const SizedBox(width: 2),
                        Expanded(
                          // Une part minuscule reste visible.
                          flex: (bytes * 1000 ~/ total).clamp(8, 1000),
                          child: ColoredBox(
                            color: color,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.xl,
            runSpacing: AppSpacing.xs,
            children: [
              for (final (label, bytes, color) in shown)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 8),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      '$label  ${formatDownloadBytes(bytes)}',
                      style: AppText.secondary,
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class DiscordPanel extends ConsumerWidget {
  const DiscordPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsCard(
    rows: true,
    children: [
      SettingToggle(
        switchKey: const Key('discord-presence-switch'),
        value: ref.watch(discordPresenceProvider),
        onChanged: (value) => unawaited(
          ref.read(discordPresenceProvider.notifier).setEnabled(value),
        ),
        title: 'Afficher la musique en cours',
        subtitle:
            'Titre, artiste et pochette apparaissent sur votre profil tant '
            'que la musique joue.',
      ),
    ],
  );
}

class ShortcutsPanel extends StatelessWidget {
  const ShortcutsPanel({super.key});

  @override
  Widget build(BuildContext context) => SettingsCard(
    rows: true,
    children: [
      for (final (keys, action) in playerShortcutHelp) _KeyRow(action, keys),
    ],
  );
}

/// Action et ses touches, une pastille par touche.
class _KeyRow extends StatelessWidget {
  const _KeyRow(this.action, this.keys);

  final String action;
  final String keys;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Expanded(child: Text(action, style: AppText.bodyStrong)),
        const SizedBox(width: AppSpacing.lg),
        for (final (i, key) in keys.split(' + ').indexed) ...[
          if (i > 0) const SizedBox(width: AppSpacing.xs),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppPalette.surfaceHigh,
              borderRadius: AppRadius.brSm,
              border: Border.all(color: AppPalette.outline),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(key, style: AppText.label),
            ),
          ),
        ],
      ],
    ),
  );
}

class AboutPanel extends ConsumerWidget {
  const AboutPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desktop = ref.watch(amDesktopModeProvider);
    return SettingsCard(
      children: [
        Row(
          children: [
            const AppLogo(size: AppLogo.sizeTile),
            const SizedBox(width: AppSpacing.lg),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AnyMusic', style: AppText.h2),
                  const SizedBox(height: AppSpacing.xs),
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      color: AppPalette.goldSubtle,
                      borderRadius: AppRadius.brPill,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      child: Text(
                        'Version $kAppVersion · '
                        '${desktop ? 'Windows' : 'Android'}',
                        style: AppText.label.copyWith(
                          color: AppPalette.goldBright,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'AnyMusic : bibliothèque et lecteur hors-ligne. Vos fichiers, vos '
          'playlists, votre stockage privé.',
          style: AppText.body,
        ),
      ],
    );
  }
}
