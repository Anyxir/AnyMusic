/// Cartes et en-têtes de la coquille Lucid : tuile d'accès rapide, carte
/// avec bouton de lecture au survol, bannière de page et bouton de lecture.
library;

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/pressable.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
import 'package:flutter/material.dart';

/// Bouton de lecture doré, carré arrondi.
class LucidPlayButton extends StatelessWidget {
  const LucidPlayButton({
    required this.playing,
    required this.label,
    required this.onPressed,
    super.key,
    this.size = 48,
  });

  final bool playing;
  final String label;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onPressed,
      child: Pressable(
        onTap: onPressed,
        builder: (context, highlighted) => AnimatedScale(
          scale: highlighted ? 1.06 : 1,
          duration: AppMotion.of(context, AppMotion.normal),
          curve: Curves.easeOutBack,
          child: AnimatedContainer(
            duration: AppMotion.of(context, AppMotion.normal),
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: highlighted ? AppPalette.goldBright : AppPalette.gold,
              borderRadius: AppRadius.brSm,
              boxShadow: highlighted
                  ? AppElevation.goldGlow
                  : AppElevation.medium,
            ),
            child: Center(
              child: AmIconSwap(
                switchKey: playing,
                child: AppIcon(
                  playing ? ControlIcons.pause : ControlIcons.play,
                  fontSize: size * 0.46,
                  color: AppPalette.textOnGold,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tuile d'accès rapide : vignette collée à gauche, nom, égaliseur si c'est
/// la lecture en cours, bouton de lecture au survol.
class LucidQuickTile extends StatelessWidget {
  const LucidQuickTile({
    required this.artwork,
    required this.title,
    required this.onTap,
    super.key,
    this.onPlay,
    this.current = false,
    this.playing = false,
  });

  static const double height = 64;

  final Widget artwork;
  final String title;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final bool current;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return _HoverRegion(
      builder: (context, hovered) => Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            button: true,
            label: title,
            excludeSemantics: true,
            onTap: onTap,
            child: Pressable(
              onTap: onTap,
              builder: (context, highlighted) => AnimatedContainer(
                duration: AppMotion.of(context, AppMotion.normal),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: Color(highlighted ? 0x33F5F2EC : 0x17F5F2EC),
                  borderRadius: AppRadius.brSm,
                ),
                child: Row(
                  children: [
                    artwork,
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.bodyStrong.copyWith(
                          color: current
                              ? AppPalette.gold
                              : AppPalette.textPrimary,
                        ),
                      ),
                    ),
                    if (current && !hovered) AmEqualizer(playing: playing),
                    SizedBox(width: hovered ? 56 : AppSpacing.lg),
                  ],
                ),
              ),
            ),
          ),
          if (onPlay != null)
            Positioned(
              right: AppSpacing.md,
              top: 0,
              bottom: 0,
              child: Center(
                child: _Reveal(
                  visible: hovered,
                  child: LucidPlayButton(
                    size: 40,
                    playing: current && playing,
                    label: current && playing
                        ? 'Mettre en pause'
                        : 'Lire $title',
                    onPressed: onPlay,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Carte d'une rangée : illustration pleine largeur, titre, sous-titre. Au
/// survol, elle se soulève et le bouton de lecture monte.
class LucidMediaCard extends StatelessWidget {
  const LucidMediaCard({
    required this.artwork,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
    this.onPlay,
    this.current = false,
    this.playing = false,
  });

  /// Hauteur sous l'illustration (texte et marges).
  static const double textHeight = 70;

  /// Construit l'illustration au côté disponible.
  final Widget Function(double side) artwork;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onPlay;
  final bool current;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return _HoverRegion(
      builder: (context, hovered) => LayoutBuilder(
        builder: (context, c) {
          final side = c.maxWidth - 2 * AppSpacing.md;
          return Stack(
            children: [
              Semantics(
                button: true,
                label: '$title, $subtitle',
                excludeSemantics: true,
                onTap: onTap,
                child: Pressable(
                  onTap: onTap,
                  builder: (context, highlighted) => AnimatedContainer(
                    duration: AppMotion.of(context, AppMotion.normal),
                    curve: AppMotion.enter,
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: Color(highlighted ? 0x24F5F2EC : 0x0DF5F2EC),
                      borderRadius: AppRadius.brMd,
                    ),
                    // Au premier plan : un contour en fond réduirait la place
                    // de l'illustration.
                    foregroundDecoration: BoxDecoration(
                      borderRadius: AppRadius.brMd,
                      border: Border.all(
                        color: highlighted ? AppGlass.rimHover : AppGlass.rim,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AnimatedScale(
                          scale: highlighted ? 1.03 : 1,
                          duration: AppMotion.of(context, AppMotion.slow),
                          curve: AppMotion.emphasized,
                          child: artwork(side),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.bodyStrong.copyWith(
                            color: current
                                ? AppPalette.gold
                                : AppPalette.textPrimary,
                          ),
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.secondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (onPlay != null)
                Positioned(
                  right: AppSpacing.xl,
                  top: AppSpacing.md + side - 48 - AppSpacing.sm,
                  child: _Reveal(
                    visible: hovered || current,
                    child: LucidPlayButton(
                      playing: current && playing,
                      label: current && playing
                          ? 'Mettre en pause'
                          : 'Lire $title',
                      onPressed: onPlay,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _HoverRegion extends StatefulWidget {
  const _HoverRegion({required this.builder});

  final Widget Function(BuildContext context, bool hovered) builder;

  @override
  State<_HoverRegion> createState() => _HoverRegionState();
}

class _HoverRegionState extends State<_HoverRegion> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hovered = true),
    onExit: (_) => setState(() => _hovered = false),
    child: widget.builder(context, _hovered),
  );
}

/// Fait monter son enfant en fondu ; caché, il ne reçoit aucun clic.
class _Reveal extends StatelessWidget {
  const _Reveal({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = AppMotion.of(context, AppMotion.normal);
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: Offset(0, visible ? 0 : 0.35),
        duration: duration,
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: duration,
          child: child,
        ),
      ),
    );
  }
}

/// Bannière de page : la pochette en grand et floutée, qui s'estompe et
/// s'agrandit au défilement, avec une carte de verre portant l'illustration,
/// le nom et les informations.
class LucidPageBanner extends StatelessWidget {
  const LucidPageBanner({
    required this.imageUrl,
    required this.artwork,
    required this.overline,
    required this.title,
    required this.meta,
    required this.scroll,
    super.key,
  });

  /// Côté de l'illustration.
  static const double artworkSide = 208;
  static const double height = artworkSide + 2 * AppSpacing.lg + 64;

  final String? imageUrl;
  final Widget artwork;
  final String overline;
  final Widget title;
  final Widget meta;
  final ScrollController scroll;

  /// Style du nom : plus il est long, plus il est petit.
  static TextStyle titleStyle(String title) => AppText.display.copyWith(
    fontSize: switch (title.length) {
      <= 14 => 72,
      <= 24 => 52,
      _ => 38,
    },
    letterSpacing: -1.5,
  );

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    final showImage =
        LucidAppearanceScope.of(context).pageBanner &&
        url != null &&
        url.isNotEmpty;
    return SizedBox(
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          if (showImage)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: height + 60,
              child: AnimatedBuilder(
                animation: scroll,
                builder: (context, child) {
                  final offset = scroll.hasClients ? scroll.offset : 0.0;
                  final t = (offset / height).clamp(0.0, 1.0);
                  return Opacity(
                    opacity: 1 - t,
                    child: Transform.translate(
                      // Parallaxe : l'image défile moins vite que la page.
                      offset: Offset(0, math.max(offset, 0) * 0.4),
                      child: Transform.scale(
                        scale: AppMotion.reduced(context) ? 1 : 1 + 0.12 * t,
                        child: child,
                      ),
                    ),
                  );
                },
                child: _BannerImage(url: url),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              48,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x40101012),
                borderRadius: AppRadius.brMd,
                border: Border.all(color: AppGlass.rim),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        boxShadow: AppElevation.strong,
                      ),
                      child: artwork,
                    ),
                    const SizedBox(width: AppSpacing.xl),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            overline,
                            style: AppText.label.copyWith(
                              color: AppPalette.textSecondary,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Flexible(child: title),
                          const SizedBox(height: AppSpacing.md),
                          meta,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BannerImage extends StatelessWidget {
  const _BannerImage({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black, Colors.black, Colors.transparent],
            stops: [0, 0.45, 1],
          ).createShader(bounds),
          child: ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Image(
                image: coverImage(url, cacheWidth: 480),
                fit: BoxFit.cover,
                color: const Color(0xFFB0B0B0),
                colorBlendMode: BlendMode.modulate,
                frameBuilder: (context, child, frame, sync) => sync
                    ? child
                    : AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: AppMotion.of(context, AppMotion.slow),
                        child: child,
                      ),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
