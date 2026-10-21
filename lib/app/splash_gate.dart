import 'dart:async';

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/shared/widgets/anymusic_background.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:flutter/material.dart';

/// Porte de splash in-app (spec §9, tâche 2) : logo + « AnyMusic » par-dessus
/// l'app **déjà montée**, retirés après [gateDuration] (~600 ms).
///
/// Le splash ne ment pas sur un travail inexistant : l'enfant est construit
/// **sous** le splash dès la première frame — le temps de peindre ses propres
/// shaders/données pendant que le splash couvre l'écran. Le retrait :
/// - motion normale → fondu de sortie [AnymusicTokens.durationBase], puis
///   retrait effectif du sous-arbre à la fin du fondu (`onEnd`) ;
/// - `MediaQuery.disableAnimationsOf` → **aucun widget d'animation monté** :
///   splash opaque jusqu'au délai, puis retrait au même frame (le fondu est
///   annulé). D'où la structure à trois rendus ci-dessous, chacun vérifié
///   par un test.
class SplashGate extends StatefulWidget {
  const SplashGate({super.key, required this.child});

  /// Écart de délai d'affichage posé par la spec (« ≈ 600 ms ») — constante
  /// publique pour être testée, sans second chiffre magique.
  static const Duration gateDuration = Duration(milliseconds: 600);

  /// Contenu réel sous le splash (l'app complète).
  final Widget child;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  Timer? _timer;
  bool _revealing = false; // délai écoulé, fondu (le cas échéant) entamé
  bool _gated = true; // le splash occupe encore l'arbre

  @override
  void initState() {
    super.initState();
    _timer = Timer(SplashGate.gateDuration, _reveal);
  }

  void _reveal() {
    if (mounted) setState(() => _revealing = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _onFadeCompleted() {
    if (mounted) setState(() => _gated = false);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    // --- Reduced motion : zéro widget d'animation dans l'arbre. Le splash
    // est retiré dès la fin du délai, au même frame ; avant le délai, il
    // se contente d'être posé, opaque, sans fondu.
    if (disableAnimations) {
      if (!_revealing) {
        return Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(child: _buildSplash(context)),
              ),
            ),
          ],
        );
      }
      return widget.child;
    }

    // --- Motion normale : le splash vit sous un AnimatedOpacity (opaque,
    // puis fondu vers 0 quand le Timer expire ; l'instance est préservée
    // entre les deux phases — même position dans l'arbre).
    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (_gated)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedOpacity(
                  opacity: _revealing ? 0.0 : 1.0,
                  duration: tokens.durationBase,
                  onEnd: _onFadeCompleted,
                  child: _buildSplash(context),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// La surface de splash reprend l'identité unique d'AnyMusic : le même
  /// [AnymusicBackground], le logo 72 côté [AppLogo.sizeSplash], le titre
  /// en police du thème, coloré par le jeton textPrimary.
  Widget _buildSplash(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        const AnymusicBackground(),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppLogo(size: AppLogo.sizeSplash),
              SizedBox(height: tokens.spaceMd),
              Text(
                'AnyMusic',
                // Police (Quicksand) et corps (`headlineMedium`) viennent du
                // thème — la couleur seule passe par le jeton.
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: Theme.of(context)
                      .textTheme
                      .headlineMedium
                      ?.fontSize,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
