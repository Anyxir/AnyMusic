/// Navigation d'AnyMusic — refonte noir et or 2026-12, reprise d'AnyAnime.
///
/// - [AnymusicSideRail] (fenêtre ≥ [AppBreakpoints.rail]) : rail flottant en
///   panneau de verre, détaché des bords de la fenêtre, logo en tête.
///   Compact : icône dans une pastille, libellé court dessous. Étendu
///   (≥ [AppBreakpoints.extendedRail]) : icône et libellé complet en ligne.
///   L'onglet actif est marqué par une pastille teintée d'or (fond + liseré)
///   qui glisse d'une destination à l'autre, une icône pleine dorée et un
///   libellé ivoire en gras — jamais la couleur seule.
/// - [AnymusicGlassTabBar] (fenêtre étroite) : barre basse flottante en
///   liquid glass, icônes seules (le nom reste annoncé au lecteur d'écran).
///
/// Icônes au trait (MingCute « Line ») au repos, version pleine (« Fill »)
/// sur l'onglet actif. Les clés `nav-*` et `nav-rail` restent stables.
library;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Destinations, dans l'ordre des branches du routeur. `short` est le
/// libellé affiché sous l'icône dans le rail compact (le nom complet reste
/// annoncé au lecteur d'écran et dans l'info-bulle).
const List<
  ({Key key, IconData icon, IconData activeIcon, String label, String short})
>
anymusicDestinations = [
  (
    key: Key('nav-search'),
    icon: MingCuteIcons.search2Line,
    activeIcon: MingCuteIcons.search2Fill,
    label: 'Recherche',
    short: 'Recherche',
  ),
  (
    key: Key('nav-library'),
    icon: MingCuteIcons.music2Line,
    activeIcon: MingCuteIcons.music2Fill,
    label: 'Bibliothèque',
    short: 'Biblio',
  ),
  (
    key: Key('nav-playlists'),
    icon: MingCuteIcons.playlist2Line,
    activeIcon: MingCuteIcons.playlist2Fill,
    label: 'Playlists',
    short: 'Playlists',
  ),
  (
    key: Key('nav-downloads'),
    icon: MingCuteIcons.download2Line,
    activeIcon: MingCuteIcons.download2Fill,
    label: 'Téléchargements',
    short: 'Hors ligne',
  ),
  (
    key: Key('nav-settings'),
    icon: MingCuteIcons.settings3Line,
    activeIcon: MingCuteIcons.settings3Fill,
    label: 'Réglages',
    short: 'Réglages',
  ),
];

/// Hauteur annoncée de la barre basse (barre 56 + marges verticales 2 × 8).
const double anymusicTabBarHeight = 72;

/// Pastille de sélection : or translucide, liseré or. Pas de verre (le rail
/// est déjà un panneau de verre : jamais de verre dans le verre).
const BoxDecoration _activeDecoration = BoxDecoration(
  color: AppPalette.goldSubtle,
  borderRadius: AppRadius.brPill,
  border: Border.fromBorderSide(BorderSide(color: Color(0x59E6B04A))),
);

/// Survol / focus : voile ivoire très léger.
const BoxDecoration _hoverDecoration = BoxDecoration(
  color: Color(0x0FF5F2EC),
  borderRadius: AppRadius.brPill,
);

/// Rail latéral (Windows / tablette) : panneau de verre flottant.
class AnymusicSideRail extends StatelessWidget {
  const AnymusicSideRail({
    super.key,
    required this.extended,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// Rail étendu : libellés complets à droite des icônes.
  final bool extended;

  /// Branche courante (index).
  final int selectedIndex;

  /// Sélection d'une destination.
  final void Function(int index) onSelect;

  /// Largeur totale occupée (marge comprise).
  static double widthFor({required bool extended}) => extended ? 232 : 104;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      key: const Key('nav-rail'),
      right: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          AppSpacing.sm,
          0,
          AppSpacing.sm,
        ),
        child: SizedBox(
          width: widthFor(extended: extended) - AppSpacing.sm,
          child: GlassPanel(
            borderRadius: AppRadius.brLg,
            child: LayoutBuilder(
              builder: (context, c) {
                final short = c.maxHeight < 560;
                final scale = MediaQuery.textScalerOf(context)
                    .scale(1)
                    .clamp(1.0, 1.6);
                final itemH = (extended ? 48.0 : 64.0) * scale;
                const gap = AppSpacing.xs;
                const items = anymusicDestinations;
                final pad = extended ? AppSpacing.md : AppSpacing.sm;
                // Compact : la pastille entoure l'icône seule (56 × 32).
                final indicatorH = extended ? itemH : 32.0 * scale;
                final indicatorTop = extended ? 0.0 : 6.0;
                return SingleChildScrollView(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(
                          top: AppSpacing.lg,
                          bottom: short ? AppSpacing.md : AppSpacing.lg,
                        ),
                        child: Center(
                          child: AppLogo(
                            size: extended
                                ? (short ? 72 : 112)
                                : (short ? 48 : 60),
                          ),
                        ),
                      ),
                      const Divider(
                        height: 1,
                        thickness: 1,
                        color: AppPalette.divider,
                        indent: AppSpacing.sm,
                        endIndent: AppSpacing.sm,
                      ),
                      SizedBox(height: short ? AppSpacing.sm : AppSpacing.lg),
                      SizedBox(
                        height: items.length * (itemH + gap),
                        child: Stack(
                          children: [
                            AnimatedPositioned(
                              key: const Key('nav-rail-indicator'),
                              duration: AppMotion.of(context, AppMotion.normal),
                              curve: AppMotion.emphasized,
                              top: selectedIndex * (itemH + gap) + indicatorTop,
                              left: extended
                                  ? 0
                                  : (c.maxWidth - 2 * pad - 56) / 2,
                              width: extended ? c.maxWidth - 2 * pad : 56,
                              height: indicatorH,
                              child: const IgnorePointer(
                                child: DecoratedBox(
                                  decoration: _activeDecoration,
                                ),
                              ),
                            ),
                            for (var i = 0; i < items.length; i++)
                              Positioned(
                                top: i * (itemH + gap),
                                left: 0,
                                right: 0,
                                height: itemH,
                                child: _RailItem(
                                  itemKey: items[i].key,
                                  icon: items[i].icon,
                                  activeIcon: items[i].activeIcon,
                                  label: items[i].label,
                                  short: items[i].short,
                                  selected: i == selectedIndex,
                                  extended: extended,
                                  indicatorTop: indicatorTop,
                                  indicatorH: indicatorH,
                                  onTap: () => onSelect(i),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.itemKey,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.short,
    required this.selected,
    required this.extended,
    required this.indicatorTop,
    required this.indicatorH,
    required this.onTap,
  });

  final Key itemKey;
  final IconData icon;
  final IconData activeIcon;
  final String label;
  final String short;
  final bool selected;
  final bool extended;
  final double indicatorTop;
  final double indicatorH;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = AppMotion.of(context, AppMotion.fast);
    final item = Semantics(
      key: itemKey,
      container: true,
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        builder: (context, highlighted) {
          final iconColor = selected
              ? AppPalette.gold
              : (highlighted
                    ? AppPalette.textPrimary
                    : AppPalette.textSecondary);
          final textStyle = AppText.nav.copyWith(
            fontSize: extended ? 14 : 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected || highlighted
                ? AppPalette.textPrimary
                : AppPalette.textSecondary,
          );
          final iconWidget = AnimatedSwitcher(
            duration: d,
            transitionBuilder: amFade,
            child: AppIcon(
              selected ? activeIcon : icon,
              key: ValueKey(selected),
              fontSize: 22,
              color: iconColor,
            ),
          );
          final hover = !selected && highlighted;
          if (extended) {
            return AnimatedContainer(
              duration: d,
              decoration: hover
                  ? _hoverDecoration
                  : const BoxDecoration(borderRadius: AppRadius.brPill),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Row(
                children: [
                  iconWidget,
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      label,
                      style: textStyle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            );
          }
          return Column(
            children: [
              SizedBox(height: indicatorTop),
              AnimatedContainer(
                duration: d,
                width: 56,
                height: indicatorH,
                alignment: Alignment.center,
                decoration: hover
                    ? _hoverDecoration
                    : const BoxDecoration(borderRadius: AppRadius.brPill),
                child: iconWidget,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                short,
                style: textStyle,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                textAlign: TextAlign.center,
              ),
            ],
          );
        },
      ),
    );
    // Rail compact : libellé court sous l'icône, nom complet en info-bulle.
    if (extended) return item;
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 600),
      excludeFromSemantics: true,
      child: item,
    );
  }
}

/// Barre basse flottante en liquid glass (fenêtre étroite) : icônes seules,
/// le nom reste annoncé au lecteur d'écran.
class AnymusicGlassTabBar extends StatelessWidget {
  const AnymusicGlassTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// Branche courante (index).
  final int selectedIndex;

  /// Sélection d'un onglet.
  final void Function(int index) onSelect;

  @override
  Widget build(BuildContext context) {
    return GlassTabBar.bottom(
      tabs: [
        for (final d in anymusicDestinations)
          GlassTab(
            icon: KeyedSubtree(key: d.key, child: AppIcon(d.icon)),
            activeIcon: AppIcon(d.activeIcon),
            semanticLabel: d.label,
          ),
      ],
      selectedIndex: selectedIndex,
      onTabSelected: onSelect,
      barHeight: 56,
      horizontalPadding: AppSpacing.lg,
      verticalPadding: AppSpacing.sm,
      // Pastille de l'onglet actif : or translucide sur verre sombre.
      indicatorColor: AppPalette.goldSubtle,
      selectedIconColor: AppPalette.gold,
      selectedLabelColor: AppPalette.textPrimary,
      unselectedIconColor: AppPalette.textSecondary,
      unselectedLabelColor: AppPalette.textSecondary,
    );
  }
}
