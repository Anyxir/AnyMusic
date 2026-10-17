import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';

/// Réglages — squelette de navigation (Phase A/B) : aucun réglage exposé
/// aujourd'hui. État vide honnête, sans promesse ni bouton factice.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Réglages')),
      body: const StateView.empty(title: "Aucun réglage pour l'instant"),
    );
  }
}
