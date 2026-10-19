import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// 404 racine : un message d'erreur lisible ([StateView.error], seule porte
/// des erreurs côté UI) et une seule action réelle — retourner à l'accueil.
/// Aucun faux contrôle, aucun écran blanc.
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Pas de onRetry : la seule action honnête ici est le retour.
            const StateView.error(message: 'Page introuvable'),
            SizedBox(height: tokens.spaceMd),
            Semantics(
              button: true,
              child: ElevatedButton(
                key: const Key('back-home'),
                style: ElevatedButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.padded,
                  // Plancher de cible ≥ 44 px sous Windows : `padded` seul
                  // mesurait 40 px (densité compacte −8, fix-round T6).
                  visualDensity: VisualDensity.standard,
                ),
                onPressed: () => context.goNamed('home'),
                child: const Text("Retour à l'accueil"),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
