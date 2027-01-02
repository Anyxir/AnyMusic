/// Dernières recherches, la plus récente d'abord, gardées sur l'appareil.
library;

import 'package:anymusic/core/utils/search_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clé de préférences stable (jamais renommée).
const String kSearchHistoryPrefKey = 'search.history';

const int kSearchHistoryMax = 20;

final searchHistoryProvider =
    AsyncNotifierProvider<SearchHistory, List<String>>(SearchHistory.new);

class SearchHistory extends AsyncNotifier<List<String>> {
  @override
  Future<List<String>> build() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(kSearchHistoryPrefKey) ?? const [];
  }

  /// Place [query] en tête ; la même recherche n'apparaît qu'une fois.
  Future<void> add(String query) async {
    final text = query.trim();
    if (text.isEmpty) return;
    await _update(
      (list) => [text, ..._without(list, text)].take(kSearchHistoryMax),
    );
  }

  Future<void> remove(String query) => _update((list) => _without(list, query));

  Future<void> clear() => _update((_) => const []);

  static Iterable<String> _without(List<String> list, String query) =>
      list.where((e) => foldText(e) != foldText(query));

  Future<void> _update(Iterable<String> Function(List<String>) change) async {
    await future;
    // Relu après l'attente : deux ajouts rapprochés ne s'écrasent pas.
    final next = change(state.requireValue).toList();
    state = AsyncData(next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(kSearchHistoryPrefKey, next);
  }
}
