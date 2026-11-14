// Sources d'import de playlist (port Liner, rapport §5.1).
// Table host+chemin portée EXACTEMENT du rapport : playlist/album/piste acceptés.
// hôte inconnu → null (ImportFailure.unsupportedHost côté contrôleur).
library;

/// Plateformes sources supportées pour l'import de playlist.
enum ImportSource { youtube, spotify, deezer, appleMusic, soundCloud }

/// Détecte la source d'import depuis une URL.
///
/// Normalisation :
/// - `https://` ajouté si absent
/// - host en minuscules
/// - sous-requêtes conservées (`list=`, `id`…)
/// - hôte inconnu → null
/// - URL vide → null
ImportSource? detectImportSource(String url) {
  if (url.trim().isEmpty) return null;

  // Ajouter https:// si absent (ex: 'youtube.com/...' -> 'https://youtube.com/...')
  final normalized = url.startsWith('http://') || url.startsWith('https://')
      ? url
      : 'https://$url';

  final uri = Uri.tryParse(normalized);
  if (uri == null) return null;

  final host = uri.host.toLowerCase();

  // YouTube : youtube.com, m.youtube.com, music.youtube.com, youtu.be
  if (host == 'youtube.com' ||
      host == 'm.youtube.com' ||
      host == 'music.youtube.com' ||
      host == 'youtu.be') {
    // Accepter playlist (list=), album, piste
    return ImportSource.youtube;
  }

  // Spotify : open.spotify.com
  if (host == 'open.spotify.com') {
    return ImportSource.spotify;
  }

  // Deezer : deezer.com, www.deezer.com
  if (host == 'deezer.com' || host == 'www.deezer.com') {
    return ImportSource.deezer;
  }

  // Apple Music : music.apple.com
  if (host == 'music.apple.com') {
    return ImportSource.appleMusic;
  }

  // SoundCloud : soundcloud.com, on.soundcloud.com
  if (host == 'soundcloud.com' || host == 'on.soundcloud.com') {
    return ImportSource.soundCloud;
  }

  return null;
}
