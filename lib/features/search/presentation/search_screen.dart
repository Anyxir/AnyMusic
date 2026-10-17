import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';

/// Recherche — squelette de navigation (Phase A/B) : la recherche n'est pas
/// encore câblée. État vide honnête, sans promesse ni bouton factice.
class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Recherche')),
      body: const StateView.empty(title: "Aucun élément pour l'instant"),
    );
  }
}
