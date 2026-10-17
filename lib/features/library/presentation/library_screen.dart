import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';

/// Bibliothèque — squelette de navigation (Phase A/B) : aucune donnée locale
/// tant que le dépôt n'est pas branché. État vide honnête, sans promesse ni
/// bouton factice.
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bibliothèque')),
      body: const StateView.empty(title: "Aucun élément pour l'instant"),
    );
  }
}
