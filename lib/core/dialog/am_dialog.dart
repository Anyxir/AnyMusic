/// Dialogue AnyMusic (rapport E-18 / §6.2).
///
/// `GlassDialog.show` du package utilise la barrière `black54` par défaut,
/// la transition Cupertino et ne porte ni Échap ni drag-guard : cette route
/// reprend la spec du rapport — backdrop `black/15` flouté de 2 px, entrée
/// 200 ms `Cubic(.22,1,.36,1)` (opacité + scale .97 + y 10), Échap pour
/// fermer (barrière disqualifiée au clavier), drag-guard 6 px (clic sur le
/// backdrop seulement, déplacement ≤ 6 px depuis le pointerdown) — et
/// garde le panneau du package (`GlassDialog`) pour les actions.
///
/// Le voile et l'ombre portée ne sont pas réinventés : la couleur du
/// backdrop est le token `scrimBlack15` (E-18 : `bg-black/15`), le panneau
/// garde l'ombre propre au `GlassCard` du package.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/shared/widgets/glass_quality_resolver.dart';
import 'package:anymusic/widgets/button/am_button.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Durée d'entrée du dialogue (E-18 : 200 ms).
const Duration kAmDialogEnter = Duration(milliseconds: 200);

/// Courbe d'entrée (E-18 : `ease [.22,1,.36,1]`).
const Cubic kAmDialogCurve = Cubic(0.22, 1, 0.36, 1);

/// Drag-guard du backdrop (E-18 : clic seulement si déplacement ≤ 6 px).
const double kAmDialogDragGuard = 6;

/// Ouvre un dialogue AnyMusic : panneau [GlassDialog] centré, backdrop voilé,
/// entrée 200 ms, Échap et drag-guard selon E-18.
Future<T?> showAmDialog<T>({
  required BuildContext context,
  required List<GlassDialogAction> actions,
  String? title,
  String? message,
  Widget? content,
  double maxWidth = 360,
}) {
  return showGeneralDialog<T>(
    context: context,
    // Qualifie l'Échap du route (assert du package) — le clic reste géré
    // par le drag-guard de la page, la barrière du route n'est jamais
    // atteinte (page pleine écran opaque au-dessus d'elle).
    barrierDismissible: true,
    barrierLabel: 'Fermer',
    // Le voile `black/15` + flou 2 est construit dans la page : la barrière
    // du route reste transparente.
    barrierColor: Colors.transparent,
    transitionDuration: kAmDialogEnter,
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      // Reduced motion : pas de scale / translation / fade, ouverture
      // immédiate.
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final t = CurvedAnimation(parent: animation, curve: kAmDialogCurve);
      return FadeTransition(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - t.value)),
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.97, end: 1).animate(t),
            child: child,
          ),
        ),
      );
    },
    pageBuilder: (context, animation, secondaryAnimation) => _AmDialogPage(
      maxWidth: maxWidth,
      panel: _AmDialogPanel(
        actions: actions,
        title: title,
        message: message,
        content: content,
      ),
    ),
  );
}

/// Page pleine écran : backdrop (voile + flou 2), garde 6 px, panneau.
class _AmDialogPage extends StatefulWidget {
  const _AmDialogPage({required this.maxWidth, required this.panel});

  final double maxWidth;
  final Widget panel;

  @override
  State<_AmDialogPage> createState() => _AmDialogPageState();
}

class _AmDialogPageState extends State<_AmDialogPage> {
  final GlobalKey _panelKey = GlobalKey();
  Offset? _pointerDown;

  Rect? _panelRect() {
    final box = _panelKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  void _handlePointerDown(PointerDownEvent event) {
    _pointerDown = event.position;
  }

  void _handlePointerUp(PointerUpEvent event) {
    final down = _pointerDown;
    _pointerDown = null;
    if (down == null) return;
    // Drag-guard E-18 : le déplacement doit partir du backdrop (hors
    // panneau) et rester ≤ 6 px — au-delà, c'est un scroll, pas un clic.
    final rect = _panelRect();
    if (rect != null && rect.contains(down)) return;
    if ((event.position - down).distance <= kAmDialogDragGuard) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final size = MediaQuery.sizeOf(context);
    // E-18 : panneau `w-full mx-16 maxWidth 360` — largeur serrée pour que
    // les `Expanded` des actions partagent le vrai budget (une largeur
    // lâche ferait exploser les boutons sous les intrinsèques du card).
    final panelWidth = math.min(widget.maxWidth, size.width - 32);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Backdrop E-18 : `bg-black/15 backdrop-blur-[2px]`.
        ClipRect(
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2),
            child: ColoredBox(color: tokens.scrimBlack15),
          ),
        ),
        // Opaque : absorbe les clics hors panneau et court-circuite la
        // barrière du route (le drag-guard est la seule source de dismiss
        // au pointeur).
        Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _handlePointerDown,
          onPointerUp: _handlePointerUp,
        ),
        Center(
          child: SizedBox(
            width: panelWidth,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: size.height * 0.85),
              child: KeyedSubtree(key: _panelKey, child: widget.panel),
            ),
          ),
        ),
      ],
    );
  }
}

/// Panneau E-18 : `rounded-[20px]`, padding 20, header titre + description,
/// actions en ligne. Le verre vient du `GlassCard` du package.
class _AmDialogPanel extends StatelessWidget {
  const _AmDialogPanel({
    required this.actions,
    this.title,
    this.message,
    this.content,
  });

  final List<GlassDialogAction> actions;
  final String? title;
  final String? message;
  final Widget? content;

  Widget _actionButton(BuildContext context, GlassDialogAction action) {
    final variant = switch ((action.isPrimary, action.isDestructive)) {
      (true, _) => AmButtonVariant.primary,
      (_, true) => AmButtonVariant.glassAction,
      _ => AmButtonVariant.secondary,
    };
    return AmButton(
      variant: variant,
      // `sm` (h-36) : deux boutons par en ligne dans un panneau de 360 px —
      // le partage 156 px ne passait pas avec le padding 18 du défaut.
      size: AmButtonSize.sm,
      semanticsLabel: action.label,
      onPressed: action.onPressed,
      child: Text(action.label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final quality = anymusicGlassQualityOf(context);
    return GlassCard(
      useOwnLayer: true,
      quality: quality,
      padding: const EdgeInsets.all(20), // px-20 pb-20 pt-20 (E-18)
      shape: const LiquidRoundedSuperellipse(borderRadius: 20),
      child: AdaptiveLiquidGlassLayer(
        settings: const LiquidGlassSettings(),
        quality: quality,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null)
              Text(
                title!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
            if (title != null && message != null) const SizedBox(height: 8),
            if (message != null)
              Text(
                message!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: tokens.textSecondary),
              ),
            if (content != null) ...[const SizedBox(height: 16), content!],
            const SizedBox(height: 20),
            // Actions en ligne (E-18) : `gap` + boutons cancel + danger.
            Row(
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: _actionButton(context, actions[i])),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
