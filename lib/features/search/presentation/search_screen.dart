import 'package:anymusic/features/search/search_view.dart';
import 'package:flutter/material.dart';

/// Recherche — route de la feature réelle (plan Phase C, tâche 5) : le
/// champ de saisie et ses états (chargement, résultats, vide, erreur)
/// vivent dans [SearchView] ; ce widget n'est que l'emplacement du routeur
/// (les tests du routeur ciblent ce type, la coquille conserve son clé
/// `shell-content` et les clés `nav-*`).
class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key});

  @override
  Widget build(BuildContext context) => const SearchView();
}
