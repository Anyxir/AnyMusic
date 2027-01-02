import 'package:anymusic/features/search/search_history.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('récente en tête, sans doublon, retirable et conservée', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final history = container.read(searchHistoryProvider.notifier);
    // Sans attendre entre les deux : aucun ajout perdu.
    await Future.wait([history.add('Beyoncé'), history.add('Adele')]);
    await history.add(' beyonce ');
    await history.add('  ');
    expect(container.read(searchHistoryProvider).value, ['beyonce', 'Adele']);

    await history.remove('beyonce');
    final reopened = ProviderContainer();
    addTearDown(reopened.dispose);
    expect(await reopened.read(searchHistoryProvider.future), ['Adele']);

    for (var i = 0; i < 30; i++) {
      await history.add('q$i');
    }
    final full = container.read(searchHistoryProvider).value!;
    expect(full, hasLength(kSearchHistoryMax));
    expect(full.first, 'q29');
    await history.clear();
    expect(container.read(searchHistoryProvider).value, isEmpty);
  });
}
