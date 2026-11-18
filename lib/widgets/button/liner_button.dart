import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';

/// Variantes de bouton Liner (rapport §6.1, E-17).
enum LinerButtonVariant {
  /// Primaire — fond `btnPrimaryBg`, texte `btnPrimaryText`, bordure transparente.
  primary,

  /// Secondaire — fond `borderAlpha14`, texte `textPrimary`, hover `borderAlpha33`.
  secondary,

  /// Outline — bordure `borderAlpha14`, fond transparent, hover `borderAlpha14`.
  outline,

  /// Ghost — fond transparent, texte `textSecondary`, hover `textPrimary` + fond `borderAlpha14`.
  ghost,

  /// Glass — `apple-glass-pill` : fond `bgGlass`, blur 20, bordure `borderPrimary`.
  glass,

  /// Glass Primary — `apple-glass-prominent` : fond blanc, texte noir.
  glassPrimary,

  /// Glass Action — `apple-glass-action` : accent primaire.
  glassAction,
}

/// Tailles de bouton Liner (rapport §6.1, E-17).
enum LinerButtonSize {
  /// Défaut — `h-44 px-18` (44×variable).
  defaultSize,

  /// Small — `h-36 px-14 text-13` (36×variable).
  sm,

  /// Large — `h-52 px-24 text-15` (52×variable).
  lg,

  /// Icon — `h-44 w-44` (44×44 carré).
  icon,
}

/// Propriétés de taille pour [LinerButtonSize] (extension pour éviter
/// les problèmes d'enum getters avec certains outils d'analyse).
extension LinerButtonSizeX on LinerButtonSize {
  /// Hauteur en pixels logiques.
  double get height => switch (this) {
    LinerButtonSize.defaultSize => 44,
    LinerButtonSize.sm => 36,
    LinerButtonSize.lg => 52,
    LinerButtonSize.icon => 44,
  };

  /// Largeur en pixels logiques (pour icon).
  double get width => switch (this) {
    LinerButtonSize.icon => 44,
    _ => double.infinity,
  };

  /// Padding horizontal.
  EdgeInsetsGeometry get padding => switch (this) {
    LinerButtonSize.defaultSize => const EdgeInsets.symmetric(horizontal: 18),
    LinerButtonSize.sm => const EdgeInsets.symmetric(horizontal: 14),
    LinerButtonSize.lg => const EdgeInsets.symmetric(horizontal: 24),
    LinerButtonSize.icon => EdgeInsets.zero,
  };

  /// Taille de police.
  double get fontSize => switch (this) {
    LinerButtonSize.defaultSize => 13.5,
    LinerButtonSize.sm => 13,
    LinerButtonSize.lg => 15,
    LinerButtonSize.icon => 13.5,
  };
}

/// Bouton Liner — 7 variantes × 4 tailles (rapport §6.1, E-17).
///
/// Spécifications exactes du rapport Liner :
/// - 7 variantes : primary, secondary, outline, ghost, glass, glass-primary, glass-action
/// - 4 tailles : default (h-44), sm (h-36), lg (h-52), icon (h-44 w-44)
/// - Focus ring commun sur TOUTES les variantes :
///   `focus-visible:ring-2 focus-visible:ring-text-primary/70 focus-visible:ring-offset-1 focus-visible:ring-offset-bg-primary`
/// - Base : `gap-8 rounded-md text-13.5 font-400 transition-colors duration-150 active:scale-0.96 disabled:opacity-50`
/// - Icône optionnelle via `icon` ou `leadingIcon`/`trailingIcon`.
class LinerButton extends StatefulWidget {
  const LinerButton({
    super.key,
    required this.variant,
    this.size = LinerButtonSize.defaultSize,
    this.onPressed,
    this.child,
    this.icon,
    this.leadingIcon,
    this.trailingIcon,
    this.enablePressAnimation = true,
    this.semanticsLabel,
    this.tooltip,
  });

  final LinerButtonVariant variant;
  final LinerButtonSize size;
  final VoidCallback? onPressed;
  final Widget? child;
  final Widget? icon;
  final Widget? leadingIcon;
  final Widget? trailingIcon;
  final bool enablePressAnimation;
  final String? semanticsLabel;
  final String? tooltip;

  @override
  State<LinerButton> createState() => _LinerButtonState();
}

class _LinerButtonState extends State<LinerButton> {
  bool _isPressed = false;
  bool _isFocused = false;
  bool _isHovered = false;

  void _handleTapDown(TapDownDetails _) {
    if (widget.onPressed != null && widget.enablePressAnimation) {
      setState(() => _isPressed = true);
    }
  }

  void _handleTapUp(TapUpDetails _) {
    if (widget.enablePressAnimation) {
      setState(() => _isPressed = false);
    }
  }

  void _handleTapCancel() {
    if (widget.enablePressAnimation) {
      setState(() => _isPressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final isDisabled = widget.onPressed == null;
    // Reduced motion : la compression au press est coupée (durée 0 ms).
    final pressDuration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : tokens.durationDefault;
    final colors = _resolveColors(tokens, isDisabled, _isHovered);
    final border = _resolveBorder(tokens, isDisabled);
    final backgroundColor = _resolveBackground(tokens, isDisabled, _isHovered);

    final buttonContent = _buildContent(tokens, isDisabled);

    final button = MouseRegion(
      cursor: isDisabled ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTapDown: _handleTapDown,
        onTapUp: _handleTapUp,
        onTapCancel: _handleTapCancel,
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: widget.enablePressAnimation && _isPressed ? 0.96 : 1.0,
          duration: pressDuration,
          curve: tokens.easeExpoOut,
          child: AnimatedContainer(
            duration: tokens.durationDefault,
            curve: tokens.easeDefault,
            height: widget.size.height,
            padding: widget.size.padding,
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(
                tokens.radiusSm,
              ), // rounded-md = 8px
              border: border,
            ),
            child: Center(
              child: DefaultTextStyle(
                style: TextStyle(
                  fontFamily: tokens.fontDefault,
                  fontSize: widget.size.fontSize,
                  fontWeight: tokens.weightRegular,
                  color: colors.foreground,
                ),
                child: buttonContent,
              ),
            ),
          ),
        ),
      ),
    );

    // `hover:opacity-90` du primaire + `disabled:opacity-50` (§6.1) : les
    // deux opacités vivent sur le même canal, le désactivé l'emportant.
    final opacity = isDisabled
        ? 0.5
        : _isHovered && widget.variant == LinerButtonVariant.primary
        ? 0.9
        : 1.0;
    final gated = isDisabled || (widget.variant == LinerButtonVariant.primary)
        ? AnimatedOpacity(
            opacity: opacity,
            duration: tokens.durationDefault,
            curve: tokens.easeDefault,
            child: button,
          )
        : button;

    final focusableButton = Focus(
      onFocusChange: (focused) => setState(() => _isFocused = focused),
      child: Semantics(
        button: true,
        label: widget.semanticsLabel,
        enabled: !isDisabled,
        child: widget.tooltip != null
            ? Tooltip(message: widget.tooltip!, child: gated)
            : gated,
      ),
    );

    // Focus ring : `ring-2 ring-text-primary/70 ring-offset-1` — l'anneau de
    // 2 px est séparé du bouton par un gap de 1 px peint `bg-primary`.
    return FocusTraversalGroup(
      child: Container(
        padding: _isFocused ? const EdgeInsets.all(1) : null,
        decoration: _isFocused
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(tokens.radiusSm),
                color: tokens.bgPrimary,
                border: Border.all(
                  color: tokens.textPrimary.withValues(alpha: 0.7),
                  width: 2,
                ),
              )
            : null,
        child: focusableButton,
      ),
    );
  }

  _ButtonColors _resolveColors(
    LinerTokens tokens,
    bool isDisabled,
    bool hovered,
  ) {
    if (isDisabled) {
      return _ButtonColors(
        foreground: tokens.textSecondary,
        background: tokens.bgGlass,
      );
    }

    switch (widget.variant) {
      case LinerButtonVariant.primary:
        return _ButtonColors(
          foreground: tokens.btnPrimaryText,
          background: tokens.btnPrimaryBg,
        );
      case LinerButtonVariant.secondary:
        return _ButtonColors(
          foreground: tokens.textPrimary,
          background: hovered
              ? tokens.borderWhiteAlpha33
              : tokens.borderWhiteAlpha14,
        );
      case LinerButtonVariant.outline:
        return _ButtonColors(
          foreground: tokens.textPrimary,
          background: hovered ? tokens.borderWhiteAlpha14 : Colors.transparent,
        );
      case LinerButtonVariant.ghost:
        return _ButtonColors(
          foreground: hovered ? tokens.textPrimary : tokens.textSecondary,
          background: hovered
              ? tokens.borderWhiteAlpha14
              : Colors.transparent,
        );
      case LinerButtonVariant.glass:
        return _ButtonColors(
          foreground: tokens.textPrimary,
          background: tokens.bgGlass,
        );
      case LinerButtonVariant.glassPrimary:
        return _ButtonColors(
          foreground: tokens.textPrimary, // noir sur blanc
          background: tokens.bgSurface, // blanc
        );
      case LinerButtonVariant.glassAction:
        return _ButtonColors(
          foreground: tokens.btnPrimaryText,
          background: tokens.accentPrimary,
        );
    }
  }

  Border? _resolveBorder(LinerTokens tokens, bool isDisabled) {
    if (isDisabled) return null;

    switch (widget.variant) {
      case LinerButtonVariant.primary:
      case LinerButtonVariant.secondary:
      case LinerButtonVariant.ghost:
      case LinerButtonVariant.glass:
      case LinerButtonVariant.glassPrimary:
      case LinerButtonVariant.glassAction:
        return null; // border-transparent
      case LinerButtonVariant.outline:
        return Border.all(color: tokens.borderWhiteAlpha14, width: 1);
    }
  }

  Color _resolveBackground(
    LinerTokens tokens,
    bool isDisabled,
    bool hovered,
  ) {
    if (isDisabled) return tokens.bgGlass;

    switch (widget.variant) {
      case LinerButtonVariant.primary:
        return tokens.btnPrimaryBg;
      case LinerButtonVariant.secondary:
        return hovered
            ? tokens.borderWhiteAlpha33
            : tokens.borderWhiteAlpha14;
      case LinerButtonVariant.outline:
        return hovered ? tokens.borderWhiteAlpha14 : Colors.transparent;
      case LinerButtonVariant.ghost:
        return hovered ? tokens.borderWhiteAlpha14 : Colors.transparent;
      case LinerButtonVariant.glass:
        return tokens.bgGlass;
      case LinerButtonVariant.glassPrimary:
        return tokens.bgSurface;
      case LinerButtonVariant.glassAction:
        return tokens.accentPrimary;
    }
  }

  Widget _buildContent(LinerTokens tokens, bool isDisabled) {
    final children = <Widget>[];

    if (widget.leadingIcon != null) {
      children.add(widget.leadingIcon!);
      children.add(SizedBox(width: tokens.gapMd)); // gap-8 = 8px (gapMd)
    }

    if (widget.icon != null) {
      children.add(widget.icon!);
      if (widget.child != null) {
        children.add(SizedBox(width: tokens.gapMd));
      }
    }

    if (widget.child != null) {
      children.add(widget.child!);
    }

    if (widget.trailingIcon != null) {
      if (children.isNotEmpty) {
        children.add(SizedBox(width: tokens.gapMd));
      }
      children.add(widget.trailingIcon!);
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: children,
    );
  }
}

class _ButtonColors {
  const _ButtonColors({required this.foreground, required this.background});
  final Color foreground;
  final Color background;
}
