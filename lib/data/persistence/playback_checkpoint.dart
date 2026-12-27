/// Point de reprise de lecture (spec D4, plan T4).
///
/// La file d'attente courante est persistée dans `SharedPreferences` sous
/// une **seule** clé JSON [`kPrefKey`], versionnée ([kVersion] = 1) : au
/// réveil du service (bouton casque, relance), la file, l'index, la position
/// et les modes sont restaurés (plan T6).
///
/// Discipline de robustesse — ce stockage vit longtemps et peut être corrompu
/// (écriture interrompue, ancienne version installée) :
/// - [load]/[fromJson] rendent `null` pour toute forme illisible, absente ou
///   d'une autre version — **jamais** d'exception, jamais de lecture fantôme ;
/// - `resolvedStream` n'est **jamais** persisté : un flux signé est
///   périssable, il est re-résolu au réveil (plan T9).
library;

import 'dart:convert';

import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Point de reprise de lecture : file, index, position et modes, tels
/// qu'écrits à la dernière transition.
class PlaybackCheckpoint {
  /// Un point de reprise : la file [queue], l'index [currentIndex] du morceau
  /// courant, la [position] de lecture, les modes et l'horodatage Unix ms.
  const PlaybackCheckpoint({
    required this.queue,
    required this.currentIndex,
    required this.position,
    required this.repeatMode,
    required this.shuffle,
    required this.updatedAt,
    this.smartShuffle = false,
    this.suggestedIds = const {},
  });

  /// Clé de préférence stable : ne jamais renommer (les installations
  /// existantes relisent leur file d'attente).
  static const String kPrefKey = 'audio_queue_v1';

  /// Version du format JSON écrit/lu.
  static const int kVersion = 1;

  /// File d'attente complète, dans l'ordre de lecture.
  final List<Song> queue;

  /// Index du morceau courant dans [queue] (invariant maintenu :
  /// `0 <= currentIndex < queue.length`).
  final int currentIndex;

  /// Position de lecture courante.
  final Duration position;

  /// Mode de répétition de la file.
  final RepeatMode repeatMode;

  /// Ordre de lecture aléatoire actif.
  final bool shuffle;

  /// Lecture aléatoire intelligente active (absent des anciens points de
  /// reprise : `false`).
  final bool smartShuffle;

  /// Morceaux de [queue] ajoutés par la lecture aléatoire intelligente.
  final Set<String> suggestedIds;

  /// Horodatage Unix ms de l'écriture (diagnostic, jamais affiché).
  final int updatedAt;

  /// Serialisation complète (queue, index, position, modes) en forme JSON.
  ///
  /// La position est stockée en millisecondes entières : aucune perte au
  /// aller-retour, pas de flottant dans le stockage.
  Map<String, Object?> toJson() => <String, Object?>{
    'version': kVersion,
    'queue': <Object?>[for (final song in queue) _songToJson(song)],
    'currentIndex': currentIndex,
    'positionMs': position.inMilliseconds,
    'repeatMode': repeatMode.name,
    'shuffle': shuffle,
    'smartShuffle': smartShuffle,
    'suggestedIds': <Object?>[...suggestedIds],
    'updatedAt': updatedAt,
  };

  /// Relecture d'une forme [json] ; `null` si toute la forme n'est pas
  /// exactement la version courante et parfaitement lisible.
  ///
  /// Aucune tolérance : une forme partielle, un type inattendu, un index hors
  /// bornes ou une valeur négative rendent `null` (jamais d'exception).
  static PlaybackCheckpoint? fromJson(Map<Object?, Object?> json) {
    if (json['version'] != kVersion) return null;
    final rawQueue = json['queue'];
    if (rawQueue is! List) return null;

    final queue = <Song>[];
    for (final rawSong in rawQueue) {
      if (rawSong is! Map) return null;
      final song = _songFromJson(rawSong);
      if (song == null) return null;
      queue.add(song);
    }

    final currentIndex = json['currentIndex'];
    if (currentIndex is! int) return null;
    if (currentIndex < 0 || currentIndex >= queue.length) return null;

    final positionMs = json['positionMs'];
    if (positionMs is! int || positionMs < 0) return null;

    final repeatMode = switch (json['repeatMode']) {
      'off' => RepeatMode.off,
      'all' => RepeatMode.all,
      'one' => RepeatMode.one,
      _ => null,
    };
    if (repeatMode == null) return null;

    final shuffle = json['shuffle'];
    if (shuffle is! bool) return null;

    // Champs ajoutés après la version 1 : absents ou illisibles, ils valent
    // leur défaut (une ancienne file reste restaurable).
    final rawSuggested = json['suggestedIds'];

    final updatedAt = json['updatedAt'];
    if (updatedAt is! int) return null;

    return PlaybackCheckpoint(
      queue: queue,
      currentIndex: currentIndex,
      position: Duration(milliseconds: positionMs),
      repeatMode: repeatMode,
      shuffle: shuffle,
      updatedAt: updatedAt,
      smartShuffle: shuffle && json['smartShuffle'] == true,
      suggestedIds: {
        if (rawSuggested is List) ...rawSuggested.whereType<String>(),
      },
    );
  }

  /// Persiste ce point de reprise : **une seule** valeur JSON sous [kPrefKey].
  ///
  /// Une écriture remplace la précédente (pas d'historique) : la file la plus
  /// récente gagne, conformément à « le plus récent gagne » de la spec.
  Future<void> save(SharedPreferences prefs) async {
    await prefs.setString(kPrefKey, jsonEncode(toJson()));
  }

  /// Relit le point de reprise persisté ; `null` s'il est absent, corrompu ou
  /// d'une autre version (voir [fromJson]).
  static PlaybackCheckpoint? load(SharedPreferences prefs) {
    final raw = prefs.getString(kPrefKey);
    if (raw == null) return null;
    return tryDecode(raw);
  }

  /// Décode une chaîne JSON en point de reprise, ou `null` si la chaîne est
  /// illisible (JSON tronqué, tableau au lieu d'un objet…).
  static PlaybackCheckpoint? tryDecode(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return fromJson(decoded);
    } on FormatException {
      return null;
    }
  }

  /// Réduit un [Song] à ses **champs de domaine** : `resolvedStream` est
  /// volontairement absent (re-résolu au réveil, jamais de flux périmé).
  static Map<String, Object?> _songToJson(Song song) => <String, Object?>{
    'id': song.id,
    'title': song.title,
    'artists': <Object?>[...song.artists],
    'albumName': song.albumName,
    'durationSeconds': song.durationSeconds,
    'coverUrl': song.coverUrl,
    'year': song.year,
    'artistIds': <Object?>[...song.artistIds],
  };

  /// Reconstruit un [Song] depuis sa forme JSON ; `null` si un seul champ
  /// obligatoire manque ou a un type inattendu.
  static Song? _songFromJson(Map rawSong) {
    final id = rawSong['id'];
    if (id is! String || id.isEmpty) return null;
    final title = rawSong['title'];
    if (title is! String) return null;

    final rawArtists = rawSong['artists'];
    if (rawArtists is! List) return null;
    final artists = <String>[];
    for (final artist in rawArtists) {
      if (artist is! String) return null;
      artists.add(artist);
    }

    final albumName = rawSong['albumName'];
    if (albumName != null && albumName is! String) return null;
    final durationSeconds = rawSong['durationSeconds'];
    if (durationSeconds != null && durationSeconds is! int) return null;
    final coverUrl = rawSong['coverUrl'];
    if (coverUrl != null && coverUrl is! String) return null;
    final year = rawSong['year'];
    if (year != null && year is! String) return null;

    final rawArtistIds = rawSong['artistIds'] ?? const <Object?>[];
    if (rawArtistIds is! List) return null;
    final artistIds = <String>[];
    for (final artistId in rawArtistIds) {
      if (artistId is! String) return null;
      artistIds.add(artistId);
    }

    return Song(
      id: id,
      title: title,
      artists: artists,
      albumName: albumName,
      durationSeconds: durationSeconds,
      coverUrl: coverUrl,
      year: year,
      artistIds: artistIds,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlaybackCheckpoint &&
      runtimeType == other.runtimeType &&
      _listEquals(other.queue, queue) &&
      other.currentIndex == currentIndex &&
      other.position == position &&
      other.repeatMode == repeatMode &&
      other.shuffle == shuffle &&
      other.smartShuffle == smartShuffle &&
      other.suggestedIds.length == suggestedIds.length &&
      other.suggestedIds.containsAll(suggestedIds) &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(queue),
    currentIndex,
    position,
    repeatMode,
    shuffle,
    smartShuffle,
    Object.hashAllUnordered(suggestedIds),
    updatedAt,
  );

  @override
  String toString() =>
      'PlaybackCheckpoint(queue: ${queue.length} piste(s), '
      'index: $currentIndex, position: $position, '
      'repeat: ${repeatMode.name}, shuffle: $shuffle, @$updatedAt)';
}

/// Égalité de contenu pour les listes immuables (pas de `collection` ici).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
