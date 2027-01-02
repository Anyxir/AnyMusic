/// Comparaison de textes pour la recherche : ni casse ni accents.
library;

const Map<String, String> _accents = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', //
  'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', //
  'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', //
  'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'œ': 'oe', //
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ÿ': 'y', 'æ': 'ae', //
};

// Accents écrits à part de leur lettre (fichiers venus d'un Mac).
final RegExp _combining = RegExp('[\u0300-\u036f]');

/// [text] en minuscules et sans accents.
String foldText(String text) => text
    .toLowerCase()
    .replaceAll(_combining, '')
    .split('')
    .map((c) => _accents[c] ?? c)
    .join();

/// Vrai si chaque mot de [query] se trouve dans l'un des [fields], dans
/// n'importe quel ordre. Une recherche vide accepte tout.
bool matchesSearch(String query, Iterable<String?> fields) {
  final text = foldText(fields.nonNulls.join('\n'));
  return foldText(query).split(RegExp(r'\s+')).every(text.contains);
}
