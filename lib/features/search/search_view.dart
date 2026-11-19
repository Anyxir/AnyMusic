/// Vue de la recherche (plan Phase C, tâche 5 ; refonte Liquid Glass
/// 2026-10-20, tâche 7) : champ de saisie `[search-field]` + états du
/// contrôleur.
///
/// Les états passent par [StateView] — le seul composant autorisé à
/// afficher chargement / vide / erreur — et les couleurs, rayons et durées
/// viennent exclusivement des jetons [AnymusicTokens] : aucun littéral de
/// style n'est écrit ici. Les deux états vides (invite et « aucun
/// résultat ») portent le logo de l'app ([AppLogo]) — jamais un écran mur.
///
/// Porte d'entrée du lecteur (plan Phase D, tâche 2) : le tap sur un
/// résultat démarre la lecture via [playerControllerProvider] puis pousse
/// la route `/player` — voir [SearchView._playSong].
///
/// Tâche 7 : chaque résultat est la **SongTile du kit partagé** — pochette,
/// artistes cliquables (lien `SongMetadataLine` : album/année omis si la
/// source ne les fournit), durée, bouton de téléchargement compact — et une
/// affordance d'**ajout à une playlist** (feuille en verre de la feature
/// playlists, rôle `button` avec libellé « action + morceau », cible ≥ 44
/// px). Aucune donnée n'est affichée si la source ne la fournit : le
/// morceau est présenté tel que le dépôt le décrit.
///
/// Sémantique et cibles : le champ est un vrai `TextField` (rôle natif),
/// chaque rangée est une [SongTile] (≥ 44 px) et le bouton « Réessayer »
/// vient de [StateView.error] (rôle `button`, cible ≥ 44 px). La motion est
/// celle de [StateView], déjà réduite à zéro sous reduced-motion ; cette
/// vue n'ajoute aucune animation.
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/liner_press_scale.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Plancher de cible ≥ 44 px pour l'affordance d'ajout : sous Windows la
/// densité compacte (−8 px) réduit une icône nue à 40 px mesurés —
/// `minimumSize` + densité standard (pattern du fix-round T5).
final ButtonStyle _iconButtonTargetStyle = IconButton.styleFrom(
  minimumSize: const Size(44, 44),
  visualDensity: VisualDensity.standard,
);

/// Écran de recherche, consommateur du [searchControllerProvider].
class SearchView extends ConsumerWidget {
  const SearchView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final results = ref.watch(searchControllerProvider);
    // Chrome T6 : le Scaffold/AppBar ont disparu (ils vivent sur la
    // coquille) — l'écran est un contenu nu : champ + états. Le champ garde
    // sa clé `search-field` et l'altitude (`viewInsets`) est portée par le
    // shell.
    return Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.all(tokens.spaceMd),
            child: TextField(
              key: const Key('search-field'),
              onChanged: (value) =>
                  ref.read(searchControllerProvider.notifier).query(value),
              decoration: const InputDecoration(
                hintText: 'Rechercher un morceau, un artiste…',
                prefixIcon: AppIcon(MingCuteIcons.searchLine),
              ),
            ),
          ),
          Expanded(child: _body(ref, results, tokens)),
        ],
      ),
    );
  }

  /// Le corps suit l'`AsyncValue` du contrôleur : chargement, erreur (avec
  /// nouvelle tentative), résultats ou invite — jamais de contenu hors de
  /// ces quatre états.
  Widget _body(
    WidgetRef ref,
    AsyncValue<SearchResults> results,
    AnymusicTokens tokens,
  ) {
    return results.when(
      data: (value) => _results(ref, value, tokens),
      loading: () => const StateView.loading(label: 'Recherche en cours…'),
      error: (error, stackTrace) => StateView.error(
        key: const Key('search-error'),
        message: searchErrorMessage(error),
        onRetry: () => ref.read(searchControllerProvider.notifier).retry(),
      ),
    );
  }

  Widget _results(WidgetRef ref, SearchResults value, AnymusicTokens tokens) {
    final songs = value.page.songs;
    if (value.query.isEmpty) {
      // Saisie vide : une invite, aucun faux résultat.
      return const StateView.empty(
        title: 'Que voulez-vous écouter ?',
        message: 'Saisissez un titre, un artiste ou un album.',
        artwork: AppLogo(size: AppLogo.sizeTile),
      );
    }
    if (songs.isEmpty) {
      return StateView.empty(
        key: const Key('search-empty'),
        title: 'Aucun résultat',
        message: 'Aucun morceau ne correspond à « ${value.query} ».',
        artwork: const AppLogo(size: AppLogo.sizeTile),
      );
    }
    return ListView.separated(
      itemCount: songs.length,
      separatorBuilder: (context, index) => Divider(height: tokens.spaceXs),
      itemBuilder: (context, index) => _SearchResultRow(
        song: songs[index],
        onPlay: () => _playSong(context, ref, songs[index]),
      ),
    );
  }

  /// Lancement de lecture depuis un résultat : le contrôleur résout le flux
  /// et ouvre le morceau (états chargement/erreur portés par l'écran), puis
  /// l'écran de lecture est poussé par-dessus la branche — le retour y
  /// ramène, résultats conservés.
  ///
  /// La lecture commence **avant** la navigation : dès la première frame du
  /// lecteur, la résolution progresre (état `loading` visible), sans délai
  /// perçu.
  ///
  /// `maybeOf` : dans un montage sans routeur (test widget isolé de la
  /// vue), la lecture démarre quand même — seule la navigation est
  /// conditionnée à la présence du routeur.
  void _playSong(BuildContext context, WidgetRef ref, Song song) {
    unawaited(ref.read(playerControllerProvider.notifier).playSong(song));
    if (GoRouter.maybeOf(context) != null) {
      context.pushNamed('player');
    }
  }
}

/// Une rangée de résultat = la [SongTile] du kit (pochette, artistes
/// cliquables, album/année, durée, bouton de téléchargement compact) plus
/// l'affordance d'ajout à une playlist — séparée de la tuile pour ne jamais
/// intercepter le tap de lecture.
class _SearchResultRow extends StatelessWidget {
  const _SearchResultRow({required this.song, required this.onPlay});

  final Song song;

  /// Démarre la lecture du morceau (voir `SearchView._playSong`).
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    return SongTile(
      song: song,
      onPlay: onPlay,
      showDownload: true,
      trailing: Semantics(
        key: const Key('search-add-to-playlist'),
        button: true,
        label: 'Ajouter ${song.title} à une playlist',
        child: LinerPressScale(
          child: IconButton(
            tooltip: 'Ajouter ${song.title} à une playlist',
            style: _iconButtonTargetStyle,
            visualDensity: VisualDensity.standard,
            onPressed: () => showAddToPlaylistSheet(context, song: song),
            icon: AppIcon(
              MingCuteIcons.addCircleLine,
              color: tokens.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Message d'erreur lisible pour un échec typé ; repli générique pour tout
/// objet non classé — le code du `Failure` n'est jamais inventé ni caché.
@visibleForTesting
String searchErrorMessage(Object error) => switch (error) {
  NoConnectionFailure() =>
    'Aucune connexion réseau. Vérifiez votre accès internet puis réessayez.',
  TimeoutFailure() => 'Le serveur ne répond pas. Réessayez dans un instant.',
  RateLimitedFailure() =>
    'Trop de requêtes. Patientez un instant avant de réessayer.',
  HttpFailure(:final status) =>
    'Erreur du serveur (HTTP $status). Réessayez plus tard.',
  InvalidJsonFailure() => 'Réponse illisible du serveur. Réessayez plus tard.',
  IncompleteDataFailure() =>
    'Réponse incomplète du serveur. Réessayez plus tard.',
  NotFoundFailure() => 'Ressource introuvable.',
  SearchCancelledFailure() => 'Recherche annulée.',
  _ => 'Une erreur est survenue. Réessayez.',
};
