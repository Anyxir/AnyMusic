/// Coquille de bureau « Lucid » : des panneaux flottants sur le fond vivant.
///
/// Barre du haut (retour, recherche, poignée de fenêtre), rail compact, vue
/// principale, panneau « À l'écoute » et barre du lecteur. La coquille
/// entoure aussi les pages playlist et artiste : seul le contenu de la vue
/// change, le reste ne quitte jamais l'écran.
library;

import 'package:anymusic/app/shell/app_navigation.dart';
import 'package:anymusic/app/shell/lucid/lucid_rail.dart';
import 'package:anymusic/app/window/window_drag_area.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lucid_player_bar.dart';
import 'package:anymusic/features/player/presentation/now_playing_panel.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Hauteur de la barre du haut.
const double _topBarHeight = 58;

/// Largeur du panneau « À l'écoute » et largeur de fenêtre minimale pour
/// l'afficher.
const double _sidePanelWidth = 316;
const double _sidePanelMinWindow = 1100;

/// Chemins des branches, dans l'ordre de [anymusicDestinations].
const List<String> _branchPaths = [
  '/search',
  '/library',
  '/playlists',
  '/downloads',
  '/settings',
];

class LucidShell extends ConsumerWidget {
  const LucidShell({required this.location, required this.child, super.key});

  /// Chemin courant du routeur.
  final String location;

  /// Navigateur des pages de la coquille.
  final Widget child;

  int get _index {
    final i = _branchPaths.indexWhere(location.startsWith);
    // Fiche playlist ou artiste ouverte en lien direct : onglet Playlists.
    return i < 0 ? 2 : i;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = LucidAppearanceScope.of(context);
    final gap = look.panelGap;
    final hasSong = ref.watch(
      playerControllerProvider.select((s) => s.song != null),
    );
    final side =
        hasSong &&
        look.nowPlayingPanel &&
        MediaQuery.sizeOf(context).width >= _sidePanelMinWindow;
    final motion = AppMotion.of(context, AppMotion.slow);

    return LucidShellScope(
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: EdgeInsets.fromLTRB(gap, 0, gap, gap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TopBar(onSearch: () => context.go(_branchPaths.first)),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LucidPanel(
                      child: LucidRail(
                        selectedIndex: _index,
                        onSelect: (i) => context.go(_branchPaths[i]),
                      ),
                    ),
                    SizedBox(width: gap),
                    Expanded(
                      child: LucidPanel(
                        key: const Key('lucid-main-panel'),
                        child: child,
                      ),
                    ),
                    // Le panneau s'ouvre en poussant la vue ; son contenu
                    // garde sa largeur pour ne pas se recomposer en route.
                    AnimatedContainer(
                      key: const Key('lucid-side-slot'),
                      duration: motion,
                      curve: AppMotion.emphasized,
                      width: side ? _sidePanelWidth + gap : 0,
                      child: ClipRect(
                        child: OverflowBox(
                          alignment: Alignment.centerLeft,
                          minWidth: _sidePanelWidth + gap,
                          maxWidth: _sidePanelWidth + gap,
                          child: AnimatedSwitcher(
                            duration: motion,
                            transitionBuilder: amFade,
                            child: side
                                ? Padding(
                                    padding: EdgeInsets.only(left: gap),
                                    child: const LucidPanel(
                                      child: NowPlayingPanel(),
                                    ),
                                  )
                                : const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const LucidPlayerBar(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vrai si un retour est possible depuis la coquille. Lu dans la pile du
/// routeur : `GoRouter.canPop` interroge le navigateur imbriqué, qui n'a pas
/// encore reçu ses pages quand la coquille se reconstruit.
bool _hasPageBehind(GoRouter router) {
  final matches = router.routerDelegate.currentConfiguration.matches;
  final shell = matches.whereType<ShellRouteMatch>().lastOrNull;
  if (shell == null) return false;
  return shell.matches.length > 1 || !identical(matches.first, shell);
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSearch});

  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final canPop = _hasPageBehind(GoRouter.of(context));
    return SizedBox(
      height: _topBarHeight,
      child: Stack(
        children: [
          const Positioned.fill(
            child: WindowDragArea(child: SizedBox.expand()),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: AppSpacing.lg),
              child: AnimatedOpacity(
                duration: AppMotion.of(context, AppMotion.normal),
                opacity: canPop ? 1 : 0.35,
                child: IconButton(
                  key: const Key('lucid-back'),
                  tooltip: 'Retour',
                  onPressed: canPop ? () => GoRouter.of(context).pop() : null,
                  icon: const AppIcon(MingCuteIcons.leftLine),
                ),
              ),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: _SearchPill(onTap: onSearch),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Ouvrir la recherche',
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        key: const Key('lucid-search'),
        onTap: onTap,
        builder: (context, highlighted) => AnimatedContainer(
          duration: AppMotion.of(context, AppMotion.normal),
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          decoration: BoxDecoration(
            color: highlighted
                ? const Color(0x33F5F2EC)
                : const Color(0x1AF5F2EC),
            borderRadius: AppRadius.brSm,
            border: Border.all(
              color: highlighted ? AppGlass.rimHighlighted : AppGlass.rim,
            ),
          ),
          child: Row(
            children: [
              const AppIcon(
                MingCuteIcons.search2Line,
                fontSize: 20,
                color: AppPalette.textPrimary,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  'Que souhaitez-vous écouter ?',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong.copyWith(
                    color: AppPalette.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
