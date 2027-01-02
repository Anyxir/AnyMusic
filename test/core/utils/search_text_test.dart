import 'package:anymusic/core/utils/search_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('ni casse, ni accents, ni ordre des mots', () {
    const fields = ['Été à Paris', 'Cœur de Pirate', null];
    expect(matchesSearch('ete', fields), isTrue);
    expect(matchesSearch('PIRATE été', fields), isTrue);
    expect(matchesSearch('coeur', fields), isTrue);
    expect(matchesSearch('e\u0301te\u0301', fields), isTrue);
    expect(matchesSearch('été londres', fields), isFalse);
    expect(matchesSearch('', fields), isTrue);
  });
}
