/// Écouteur d'auto-téléchargement des favoris (refonte 2026-10-20, §6).
///
/// Widget `ConsumerStatefulWidget` monté **à la racine** (`main.dart`, sous
/// `ProviderScope`) : il observe Liked Songs **par le watch existant** du
/// contrôleur playlists (`playlistsControllerProvider` — source d'affichage
/// unique) et télécharge, si la préférence l'exige, uniquement les morceaux
/// **ajoutés** depuis l'émission précédente.
///
/// Juste-en-temps (JIT) : la feature playlists ne dépend **pas** de
/// downloads — ce fichier est le SEUL point de couplage (imports des deux
/// providers).
///
/// Contrat :
/// - la **première émission** du watch est l'instantané de référence : rien
///   n'est téléchargé (les favoris préexistants ne sont jamais rattrapés) ;
/// - ensuite, pour chaque id ajouté : téléchargé si
///   [kAutoDownloadLikesPrefKey] est actif — préférence **relue à chaque
///   émission** (toggle à chaud pris en compte) ; inactive → rien ;
/// - retirer un favori, ou désactiver la préférence, ne supprime JAMAIS les
///   fichiers existants (aucun `remove` n'est appelé) ;
/// - l'état `isLoading` (avant la première vraie publication du watch) n'est
///   jamais pris comme instantané.
library;

import 'dart:async';

import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/download_preferences.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Écouteur racine : rend [child] et observe Liked Songs en tâche de fond.
class AutoDownloadListener extends ConsumerStatefulWidget {
  /// Enveloppe [child] et démarre l'observation au montage.
  const AutoDownloadListener({super.key, required this.child});

  /// Sous-arbre rendu tel quel (l'écouteur n'affiche rien).
  final Widget child;

  @override
  ConsumerState<AutoDownloadListener> createState() =>
      _AutoDownloadListenerState();
}

class _AutoDownloadListenerState extends ConsumerState<AutoDownloadListener> {
  /// Instantané courant des favoris (première émission = référence).
  Set<String> _seen = const <String>{};

  /// Vrai dès que la première émission du watch a servi de baseline.
  bool _baselineTaken = false;

  /// Abonnement au watch playlists (résilié au démontage).
  ProviderSubscription<List<Playlist>>? _subscription;

  @override
  void initState() {
    super.initState();
    // `listenManual` ici (StatefulWidget) : chaque publication du dépôt
    // déclenche la comparaison avec l'instantané précédent. La valeur
    // immédiate n'est PAS utilisée comme baseline : seul un état publié par
    // le watch (`isLoading == false`) l'est.
    _subscription = ref.listenManual(
      playlistsControllerProvider.select((state) => state.playlists),
      (previous, next) => _observe(),
      fireImmediately: true,
      onError: (_, _) {
        // Le flux est cassé : l'auto-téléchargement s'arrête de se plaindre,
        // l'écran playlists publie déjà son échec typé à l'utilisateur.
      },
    );
  }

  @override
  void dispose() {
    _subscription?.close();
    super.dispose();
  }

  /// Compare l'état publié à l'instantané courant, puis traite les ajouts
  /// (si la préférence l'exige, re-lecture **à chaque émission**).
  void _observe() {
    final playlists = ref.read(playlistsControllerProvider).playlists;
    final liked = [
      for (final playlist in playlists)
        if (playlist.isLikedSongs) playlist,
    ];
    if (liked.isEmpty) return;
    final songs = liked.first.songs;
    final ids = <String>{for (final song in songs) song.id};

    if (!_baselineTaken) {
      // Première émission = instantané : rien n'est téléchargé, jamais un
      // rattrapage des favoris préexistants.
      _baselineTaken = true;
      _seen = ids;
      return;
    }
    final added = ids.difference(_seen);
    _seen = ids;
    if (added.isEmpty) return;
    final additions = [
      for (final song in songs)
        if (added.contains(song.id)) song,
    ];
    unawaited(_maybeDownload(additions));
  }

  /// Télécharge [songs] seulement si la préférence est active. La relecture
  /// passe par le `future` du provider : la préférence est bien **lue à
  /// chaque émission** (toggle à chaud), jamais cachée dans un champ.
  Future<void> _maybeDownload(List<Song> songs) async {
    for (final song in songs) {
      final preferences = await ref.read(downloadPreferencesProvider.future);
      if (!preferences.autoDownloadLikes) continue;
      await ref.read(downloadsControllerProvider.notifier).downloadSong(song);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
