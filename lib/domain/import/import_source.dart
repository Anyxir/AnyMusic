// Sources d'import de playlist (port AnyMusic, rapport §5.1).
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
  final trimmed = url.trim();
  if (trimmed.isEmpty) return null;
  if (trimmed.startsWith('spotify:')) return ImportSource.spotify;

  final normalized =
      trimmed.startsWith('http://') || trimmed.startsWith('https://')
      ? trimmed
      : 'https://$trimmed';

  final uri = Uri.tryParse(normalized);
  if (uri == null) return null;

  final host = uri.host.toLowerCase();
  bool on(String domain) => host == domain || host.endsWith('.$domain');

  if (on('youtube.com') || on('youtu.be')) return ImportSource.youtube;
  if (on('spotify.com') || on('spotify.link') || host == 'spotify.app.link') {
    return ImportSource.spotify;
  }
  if (on('deezer.com') || on('deezer.page.link') || host == 'dzr.page.link') {
    return ImportSource.deezer;
  }
  if (on('music.apple.com')) return ImportSource.appleMusic;
  if (on('soundcloud.com')) return ImportSource.soundCloud;
  return null;
}
