// Modèles de piste et playlist importées (port AnyMusic, rapport §5.12).
// isPartial = troncature visible, spec décision 1b : jamais de perte muette —
// affichée « X sur Y ».
library;

/// Piste telle que retournée par le fetcher de la source.
class ImportedTrack {
  const ImportedTrack({
    required this.title,
    required this.artists,
    this.durationMs,
    this.coverUrl,
  });

  final String title;
  final List<String> artists;
  final int? durationMs;
  final String? coverUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImportedTrack &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          artists.length == other.artists.length &&
          artists.asMap().entries.every(
            (e) => e.value == other.artists[e.key],
          ) &&
          durationMs == other.durationMs &&
          coverUrl == other.coverUrl;

  @override
  int get hashCode =>
      title.hashCode ^
      artists.fold(0, (p, e) => p ^ e.hashCode) ^
      durationMs.hashCode ^
      coverUrl.hashCode;

  @override
  String toString() =>
      'ImportedTrack(title: $title, artists: $artists, '
      'durationMs: $durationMs, coverUrl: $coverUrl)';
}

/// Playlist importée brute avant matching.
/// `isPartial` = troncature de pagination (ex: embed Spotify 100 max, API Deezer limitée).
/// `sourceTotal` = total annoncé par la source (peut être > tracks.length si isPartial).
class ImportedPlaylist {
  const ImportedPlaylist({
    required this.title,
    this.description,
    required this.tracks,
    required this.sourceTotal,
    required this.isPartial,
  });

  final String title;
  final String? description;
  final List<ImportedTrack> tracks;
  final int sourceTotal;
  final bool isPartial;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImportedPlaylist &&
          runtimeType == other.runtimeType &&
          title == other.title &&
          description == other.description &&
          tracks.length == other.tracks.length &&
          tracks.asMap().entries.every((e) => e.value == other.tracks[e.key]) &&
          sourceTotal == other.sourceTotal &&
          isPartial == other.isPartial;

  @override
  int get hashCode =>
      title.hashCode ^
      description.hashCode ^
      tracks.fold(0, (p, e) => p ^ e.hashCode) ^
      sourceTotal.hashCode ^
      isPartial.hashCode;

  @override
  String toString() =>
      'ImportedPlaylist(title: $title, tracks: ${tracks.length}/$sourceTotal, '
      'isPartial: $isPartial)';
}
