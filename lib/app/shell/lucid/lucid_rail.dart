/// Rail compact Lucid : les destinations en icônes, puis les pochettes des
/// playlists pour y aller d'un clic, et les réglages en bas.
library;

import 'package:anymusic/app/shell/app_navigation.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlist_playback.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/playlist_mosaic.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

const double _railWidth = 72;
const double _itemSide = 48;
const double _itemGap = 6;

class LucidRail extends ConsumerWidget {
  const LucidRail({
    required this.selectedIndex,
    required this.onSelect,
    super.key,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelect;

  /// Rang des réglages dans [anymusicDestinations] : posés en bas.
  static final int _settings = anymusicDestinations.length - 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(
      playlistsControllerProvider.select((s) => s.playlists),
    );
    // Titres aimés d'abord, comme sur la page Playlists.
    final ordered = [
      ...playlists.where((p) => p.isLikedSongs),
      ...playlists.where((p) => !p.isLikedSongs),
    ];
    return SizedBox(
      key: const Key('nav-rail'),
      width: _railWidth,
      child: Column(
        children: [
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: _itemSide,
            height: _settings * (_itemSide + _itemGap),
            child: Stack(
              children: [
                // Pastille dorée : glisse d'un onglet à l'autre.
                AnimatedPositioned(
                  duration: AppMotion.of(context, AppMotion.slow),
                  curve: Curves.easeOutBack,
                  top:
                      selectedIndex.clamp(0, _settings - 1) *
                      (_itemSide + _itemGap),
                  child: AnimatedOpacity(
                    duration: AppMotion.of(context, AppMotion.normal),
                    opacity: selectedIndex < _settings ? 1 : 0,
                    child: const _Indicator(),
                  ),
                ),
                for (var i = 0; i < _settings; i++)
                  Positioned(
                    top: i * (_itemSide + _itemGap),
                    child: _NavItem(
                      index: i,
                      selected: i == selectedIndex,
                      onTap: () => onSelect(i),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(
            height: AppSpacing.lg,
            thickness: 1,
            color: AppPalette.divider,
            indent: AppSpacing.lg,
            endIndent: AppSpacing.lg,
          ),
          Expanded(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                itemCount: ordered.length,
                itemBuilder: (context, i) => _PlaylistItem(ordered[i]),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Stack(
            children: [
              AnimatedOpacity(
                duration: AppMotion.of(context, AppMotion.normal),
                opacity: selectedIndex == _settings ? 1 : 0,
                child: const _Indicator(),
              ),
              _NavItem(
                index: _settings,
                selected: selectedIndex == _settings,
                onTap: () => onSelect(_settings),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ),
    );
  }
}

class _Indicator extends StatelessWidget {
  const _Indicator();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: AppPalette.goldSubtle,
      borderRadius: AppRadius.brMd,
      border: Border.fromBorderSide(BorderSide(color: AppGlass.rimHighlighted)),
    ),
    child: SizedBox.square(dimension: _itemSide),
  );
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = anymusicDestinations[index];
    return Tooltip(
      message: d.label,
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 400),
      child: Semantics(
        key: d.key,
        container: true,
        button: true,
        selected: selected,
        label: d.label,
        excludeSemantics: true,
        onTap: onTap,
        child: Pressable(
          onTap: onTap,
          builder: (context, highlighted) => SizedBox.square(
            dimension: _itemSide,
            child: Center(
              child: AnimatedScale(
                scale: highlighted ? 1.12 : 1,
                duration: AppMotion.of(context, AppMotion.normal),
                curve: Curves.easeOutBack,
                child: AnimatedSwitcher(
                  duration: AppMotion.of(context, AppMotion.normal),
                  transitionBuilder: amFade,
                  child: AppIcon(
                    selected ? d.activeIcon : d.icon,
                    key: ValueKey((selected, highlighted)),
                    color: selected
                        ? AppPalette.gold
                        : (highlighted
                              ? AppPalette.textPrimary
                              : AppPalette.textSecondary),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaylistItem extends ConsumerWidget {
  const _PlaylistItem(this.playlist);

  final Playlist playlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(
      playerControllerProvider.select((s) => isPlaylistCurrent(s, playlist)),
    );
    void open() {
      final last = GoRouter.of(context)
          .routerDelegate
          .currentConfiguration
          .lastOrNull;
      // Déjà affichée : ne pas l'empiler sur elle-même.
      if (last?.matchedLocation == '/playlist/${playlist.id}') return;
      context.pushNamed('playlist', pathParameters: {'id': playlist.id});
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Center(
        child: Tooltip(
          message: playlist.name,
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 400),
          child: Semantics(
            button: true,
            label: 'Ouvrir la playlist ${playlist.name}',
            excludeSemantics: true,
            onTap: open,
            child: Pressable(
              onTap: open,
              builder: (context, highlighted) => AnimatedScale(
                scale: highlighted ? 1.07 : 1,
                duration: AppMotion.of(context, AppMotion.normal),
                curve: Curves.easeOutBack,
                child: AnimatedContainer(
                  duration: AppMotion.of(context, AppMotion.normal),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: AppRadius.brSm,
                    border: Border.all(
                      width: current ? 2 : 1,
                      color: current
                          ? AppPalette.gold
                          : (highlighted ? AppGlass.rimHover : AppGlass.rim),
                    ),
                  ),
                  child: PlaylistMosaic(playlist: playlist, size: _itemSide),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
