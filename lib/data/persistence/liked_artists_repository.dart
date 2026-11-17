/// Persistance locale des artistes aimés (SharedPreferences JSON).
///
/// Clé stable: `artists.liked`. Format: liste de maps {id, name, imageUrl}.
/// Échec de lecture (JSON corrompu) → liste vide, réécriture propre au prochain add.
library;

import 'dart:async';
import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

/// Clé de préférences stable (jamais renommée).
const String kLikedArtistsPrefKey = 'artists.liked';

/// Implémentation SharedPreferences du contrat LikedArtistsRepository.
class SharedPreferencesLikedArtistsRepository implements LikedArtistsRepository {
  SharedPreferencesLikedArtistsRepository();

  final _controller = StreamController<List<LikedArtist>>.broadcast();
  List<LikedArtist> _cached = const [];
  bool _loaded = false;

  @override
  Future<Result<List<LikedArtist>, Failure>> list() async {
    await _ensureLoaded();
    return Ok(_cached);
  }

  @override
  Stream<List<LikedArtist>> watch() {
    // Émet immédiatement la liste courante (ou vide si pas encore chargée)
    if (_loaded) {
      _controller.add(_cached);
    }
    return _controller.stream;
  }

  @override
  Future<Result<LikedArtist, Failure>> add(LikedArtist artist) async {
    await _ensureLoaded();
    final existingIndex = _cached.indexWhere((a) => a.id == artist.id);
    if (existingIndex >= 0) {
      _cached = [..._cached]..[existingIndex] = artist;
    } else {
      _cached = [..._cached, artist];
    }
    await _persist();
    return Ok(artist);
  }

  @override
  Future<Result<void, Failure>> remove(String id) async {
    await _ensureLoaded();
    _cached = _cached.where((a) => a.id != id).toList();
    await _persist();
    return const Ok(null);
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final jsonString = prefs.getString(kLikedArtistsPrefKey);
    if (jsonString != null && jsonString.isNotEmpty) {
      try {
        final List<dynamic> decoded = jsonDecode(jsonString);
        _cached = decoded
            .whereType<Map<String, dynamic>>()
            .map((m) => LikedArtist(
                  id: m['id'] as String,
                  name: m['name'] as String,
                  imageUrl: m['imageUrl'] as String?,
                ))
            .toList();
      } catch (_) {
        // JSON corrompu → liste vide, on écrasera au prochain add
        _cached = const [];
      }
    }
    _loaded = true;
    _controller.add(_cached);
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonString = jsonEncode(_cached
        .map((a) => {'id': a.id, 'name': a.name, 'imageUrl': a.imageUrl})
        .toList());
    await prefs.setString(kLikedArtistsPrefKey, jsonString);
    _controller.add(_cached);
  }

  void dispose() => _controller.close();
}

/// Override de composition : pose l'implémentation réelle derrière le
/// contrat domaine (`likedArtistsRepositoryProvider` du domaine — celui que
/// lit `LikedArtistsNotifier`). Sans cet override, le provider domaine qui
/// jette (`UnimplementedError`) atteint l'UI : `PlaylistsGrid` et la fiche
/// artiste plantent au build (écran gris en release).
Override buildLikedArtistsOverride() =>
    likedArtistsRepositoryProvider.overrideWith((ref) {
      final repo = SharedPreferencesLikedArtistsRepository();
      ref.onDispose(repo.dispose);
      return repo;
    });