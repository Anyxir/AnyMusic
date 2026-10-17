import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';

/// Accueil — squelette de navigation (Phase A/B) : aucun contenu tant que le
/// catalogue n'est pas connecté. État vide honnête, sans promesse ni bouton
/// factice.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Accueil')),
      body: const StateView.empty(title: "Aucun élément pour l'instant"),
    );
  }
}
