/// Vue de la recherche (plan Phase C, tâche 5) : champ de saisie
/// `[search-field]` + états du contrôleur.
///
/// Les états passent par [StateView] — le seul composant autorisé à
/// afficher chargement / vide / erreur — et les couleurs, rayons et durées
/// viennent exclusivement des jetons [AnymusicTokens] : aucun littéral de
/// style n'est écrit ici.
///
/// Porte d'entrée du lecteur (plan Phase D, tâche 2) : le tap sur un
/// résultat démarre la lecture via [playerControllerProvider] puis pousse
/// la route `/player` — voir [SearchView._playSong].
///
/// Sémantique et cibles : le champ est un vrai `TextField` (rôle natif),
/// la liste est faite de `ListTile` (≥ 44 px, sémantique native) et le
/// bouton « Réessayer » vient de [StateView.error] (rôle `button`,
/// cible ≥ 44 px). La motion est celle de [StateView], déjà réduite à
/// zéro sous reduced-motion ; cette vue n'ajoute aucune animation.
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/shared/formats/clock_format.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
                prefixIcon: Icon(Icons.search),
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
      );
    }
    if (songs.isEmpty) {
      return StateView.empty(
        key: const Key('search-empty'),
        title: 'Aucun résultat',
        message: 'Aucun morceau ne correspond à « ${value.query} ».',
      );
    }
    return ListView.separated(
      itemCount: songs.length,
      separatorBuilder: (context, index) => Divider(height: tokens.spaceXs),
      itemBuilder: (context, index) => _SongTile(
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

/// Ligne de résultat : titre, artistes et durée, sur la matière du thème.
/// Un `ListTile` au comportement de bouton natif (sémantique + cible ≥ 44 px).
class _SongTile extends StatelessWidget {
  const _SongTile({required this.song, required this.onPlay});

  final Song song;

  /// Démarre la lecture du morceau (voir `SearchView._playSong`).
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final durationSeconds = song.durationSeconds;
    return ListTile(
      onTap: onPlay,
      title: Text(
        song.title,
        style: textTheme.titleMedium?.copyWith(color: tokens.textPrimary),
      ),
      subtitle: Text(
        song.artists.join(', '),
        style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
      ),
      trailing: durationSeconds == null
          ? null
          : Text(
              _formatDuration(durationSeconds),
              style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
            ),
    );
  }
}

/// Durée `286 s` → `'4:46'` (affichage seul) — alias de test de
/// [formatClockDuration], la source unique du format `m:ss`.
String _formatDuration(int totalSeconds) =>
    formatClockDuration(Duration(seconds: totalSeconds));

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
