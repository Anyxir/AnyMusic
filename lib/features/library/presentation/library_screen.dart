import 'package:flutter/material.dart';
import 'package:anymusic/shared/widgets/state_view.dart';

/// Bibliothèque — squelette de navigation (Phase A/B) : aucune donnée locale
/// tant que le dépôt n'est pas branché. État vide honnête, sans promesse ni
/// bouton factice.
///
/// Refonte T6 : le `Scaffold`/`AppBar` ont disparu (le chrome vit sur la
/// coquille) — l'écran est le contenu nu, tableau vide porté par
/// [StateView.empty].
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: const StateView.empty(title: "Aucun élément pour l'instant"),
    );
  }
}
