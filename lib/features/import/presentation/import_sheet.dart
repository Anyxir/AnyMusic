// Feuille d'import de playlist (Tâches 13-14, plan import 2026-11-12).
// GlassModalSheet.show (medium) avec 4 écrans internes selon le statut :
// 1. saisie : champ lien + bouton Importer, erreurs paste_link_first / unsupported_link
// 2. course : barre de progression + sémantique live, fermeture libre (décision 0)
// 3. revue / confirmation : champ nom pré-rempli + maxLength:100, troncature visible
//    "X titres récupérés sur Y", liste pending avec score + motif en texte,
//    boutons "Tout sélectionner", "Tout ignorer", "Importer la sélection (N)"
// 4. fini : bandeau completed + "Ouvrir la playlist" (navigation détail) ; échec : message lisible
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/toast/am_toast.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/domain/import/import_job.dart';
import 'package:anymusic/domain/import/track_match.dart';
import 'package:anymusic/features/import/import_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';

/// Affiche la feuille d'import (GlassModalSheet, medium).
Future<void> showImportSheet(BuildContext context) async {
  await GlassModalSheet.show(
    context: context,
    // Mobile : par-dessus toute l'app, sinon la feuille est coupée par la
    // zone de contenu quand le clavier s'ouvre.
    useRootNavigator: !LucidShellScope.isActive(context),
    detents: const {GlassSheetDetent.fitted},
    builder: (_) => const _ImportSheet(),
  );
}

class _ImportSheet extends ConsumerStatefulWidget {
  const _ImportSheet();

  @override
  ConsumerState<_ImportSheet> createState() => _ImportSheetState();
}

class _ImportSheetState extends ConsumerState<_ImportSheet> {
  final _linkController = TextEditingController();
  final _nameController = TextEditingController();
  final _linkFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    // Riverpod 3 : hors de build, l'écoute passe par listenManual (fermée
    // automatiquement avec le widget).
    ref.listenManual<ImportJob?>(importControllerProvider, (previous, next) {
      if (next != null && next.name != null && _nameController.text.isEmpty) {
        _nameController.text = next.name!;
      }
      if (next != null && next.status == ImportJobStatus.completed && mounted) {
        _showCompleted(next.playlistId!, next.playlistTitle!);
      }
      if (next != null && next.status == ImportJobStatus.failed && mounted) {
        // L'erreur est affichée dans l'UI via le job
      }
    });
  }

  @override
  void dispose() {
    _linkController.dispose();
    _nameController.dispose();
    _linkFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final job = ref.watch(importControllerProvider);

    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Padding(
          // Le contenu reste au-dessus du clavier.
          padding:
              EdgeInsets.all(tokens.spaceMd) + MediaQuery.viewInsetsOf(context),
          child: job == null
              ? _InputView(
                  linkController: _linkController,
                  linkFocus: _linkFocus,
                  onSubmit: _onSubmitLink,
                )
              : _buildJobView(job, tokens),
        ),
      ),
    );
  }

  Future<void> _onSubmitLink() async {
    final url = _linkController.text.trim();
    if (url.isEmpty) {
      return;
    }
    ref.read(importControllerProvider.notifier).start(url);
  }

  Widget _buildJobView(ImportJob job, AnymusicTokens tokens) {
    return switch (job.status) {
      ImportJobStatus.running => _RunningView(job: job),
      ImportJobStatus.awaitingDecision => _ReviewView(
        job: job,
        nameController: _nameController,
      ),
      ImportJobStatus.finalizing => _RunningView(job: job),
      ImportJobStatus.completed => _CompletedView(
        playlistId: job.playlistId!,
        playlistTitle: job.playlistTitle!,
      ),
      ImportJobStatus.failed => _FailedView(
        failure: job.failure!,
        onRetry: () =>
            ref.read(importControllerProvider.notifier).start(job.url),
      ),
    };
  }

  void _showCompleted(String playlistId, String playlistTitle) {
    if (!mounted) return;
    // Pris avant la fermeture : la feuille n'existe plus quand on ouvre.
    final router = GoRouter.of(context);
    final bus = ref.read(amToastBusProvider);
    Navigator.of(context).pop();
    bus.emit(
      AmToastEvent(
        id: 'import',
        message: 'Playlist importée',
        description: playlistTitle,
        variant: AmToastVariant.success,
        duration: const Duration(seconds: 5),
        action: AmToastAction(
          label: 'Ouvrir',
          onTap: () => router.push('/playlist/$playlistId'),
        ),
      ),
    );
  }
}

/// Écran 1 : Saisie du lien
class _InputView extends StatelessWidget {
  const _InputView({
    required this.linkController,
    required this.linkFocus,
    required this.onSubmit,
  });

  final TextEditingController linkController;
  final FocusNode linkFocus;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Importer une playlist',
          style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
        ),
        SizedBox(height: tokens.spaceXs),
        Text(
          'Collez un lien YouTube, Spotify, Deezer, Apple Music ou SoundCloud',
          style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
        ),
        SizedBox(height: tokens.spaceMd),
        TextField(
          controller: linkController,
          focusNode: linkFocus,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'https://...',
            // `Icon` (et non `AppIcon`, simple texte) : centré dans
            // l'emplacement du préfixe.
            prefixIcon: Icon(
              MingCuteIcons.linkLine,
              size: 20,
              color: tokens.textSecondary,
            ),
            filled: true,
            fillColor: tokens.surfaceSmoked,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(tokens.radiusMd),
              borderSide: BorderSide.none,
            ),
            contentPadding: EdgeInsets.symmetric(
              horizontal: tokens.spaceMd,
              vertical: tokens.spaceSm,
            ),
          ),
          onSubmitted: (_) => onSubmit(),
        ),
        SizedBox(height: tokens.spaceSm),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: onSubmit,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.goldAccent,
              foregroundColor: tokens.backgroundDeep,
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.symmetric(vertical: tokens.spaceSm),
            ),
            child: Text('Importer', style: textTheme.labelLarge),
          ),
        ),
      ],
    );
  }
}

/// Écran 2 : Course (progression)
class _RunningView extends StatelessWidget {
  const _RunningView({required this.job});

  final ImportJob job;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Import en cours…',
          style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
        ),
        SizedBox(height: tokens.spaceMd),
        LinearProgressIndicator(
          key: const Key('import-progress'),
          backgroundColor: tokens.surfaceSmoked,
          valueColor: AlwaysStoppedAnimation(tokens.goldAccent),
          semanticsLabel: 'Progression de l\'import',
        ),
        SizedBox(height: tokens.spaceXs),
        Text(
          'Fermer cette fenêtre ne stoppe pas l\'import. Il continuera en arrière-plan.',
          style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
        ),
      ],
    );
  }
}

/// Écran 3 : Revue / Confirmation
class _ReviewView extends ConsumerWidget {
  const _ReviewView({required this.job, required this.nameController});

  final ImportJob job;
  final TextEditingController nameController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    final pending = job.matches
        .where((m) => m.isPending && m.hasCandidate)
        .toList();
    final approved = job.approvedCount;

    return LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        // Hauteur non bornée (tests, hôte sans détente) : on borne pour que
        // la liste `Flexible` ait une limite.
        constraints: BoxConstraints(
          maxHeight: constraints.maxHeight.isFinite
              ? constraints.maxHeight
              : 640,
        ),
        child: _reviewColumn(
          context,
          ref,
          tokens,
          textTheme,
          pending,
          approved,
        ),
      ),
    );
  }

  Widget _reviewColumn(
    BuildContext context,
    WidgetRef ref,
    AnymusicTokens tokens,
    TextTheme textTheme,
    List<TrackMatch> pending,
    int approved,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Revue de l\'import',
          style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
        ),
        if (job.isPartial)
          Padding(
            padding: EdgeInsets.only(top: tokens.spaceXs),
            child: Text(
              '${job.totalCount} titres récupérés sur ${job.sourceTotal} (limite source)',
              style: textTheme.bodyMedium?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
          ),
        SizedBox(height: tokens.spaceMd),

        TextField(
          controller: nameController,
          maxLength: 100,
          maxLengthEnforcement: MaxLengthEnforcement.enforced,
          decoration: InputDecoration(
            labelText: 'Nom de la playlist',
            hintText: job.name ?? 'Ma playlist',
            filled: true,
            fillColor: tokens.surfaceSmoked,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(tokens.radiusMd),
              borderSide: BorderSide.none,
            ),
            contentPadding: EdgeInsets.symmetric(
              horizontal: tokens.spaceMd,
              vertical: tokens.spaceSm,
            ),
            counterStyle: textTheme.bodySmall?.copyWith(
              color: tokens.textSecondary,
            ),
          ),
        ),
        SizedBox(height: tokens.spaceMd),

        if (pending.isNotEmpty) ...[
          Text(
            'Pistes à confirmer (${pending.length}) — sélectionnez pour importer',
            style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
          ),
          SizedBox(height: tokens.spaceXs),
          // La liste prend la place restante de la feuille (jamais de
          // hauteur fixe : en « medium » elle débordait de 217 px).
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: pending.length,
              separatorBuilder: (_, _) => SizedBox(height: tokens.spaceXs),
              itemBuilder: (context, index) {
                final match = pending[index];
                final candidate = match.candidates.isNotEmpty
                    ? match.candidates[match.selectedIndex ?? 0]
                    : match.candidates.first;
                return _PendingRow(
                  key: Key('import-review-row-$index'),
                  match: match,
                  candidate: candidate,
                  onChanged: (selected) => ref
                      .read(importControllerProvider.notifier)
                      .decide(job.matches.indexOf(match), selected),
                );
              },
            ),
          ),
          SizedBox(height: tokens.spaceMd),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      ref.read(importControllerProvider.notifier).selectNone(),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    foregroundColor: tokens.textSecondary,
                    side: BorderSide(color: tokens.hairlineBorder),
                  ),
                  child: Text('Tout ignorer', style: textTheme.labelLarge),
                ),
              ),
              SizedBox(width: tokens.spaceSm),
              Expanded(
                child: FilledButton(
                  onPressed: () =>
                      ref.read(importControllerProvider.notifier).selectAll(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    backgroundColor: tokens.goldAccent,
                    foregroundColor: tokens.backgroundDeep,
                  ),
                  child: Text('Tout sélectionner', style: textTheme.labelLarge),
                ),
              ),
            ],
          ),
        ],
        SizedBox(height: tokens.spaceMd),

        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('import-review-confirm'),
            onPressed: approved > 0
                ? () => ref
                      .read(importControllerProvider.notifier)
                      .confirm(nameController.text.trim())
                : null,
            style: FilledButton.styleFrom(
              backgroundColor: tokens.goldAccent,
              foregroundColor: tokens.backgroundDeep,
              minimumSize: const Size(44, 44),
              padding: EdgeInsets.symmetric(vertical: tokens.spaceSm),
            ),
            child: Text(
              'Importer la sélection ($approved)',
              style: textTheme.labelLarge,
            ),
          ),
        ),
      ],
    );
  }
}

class _PendingRow extends ConsumerWidget {
  const _PendingRow({
    super.key,
    required this.match,
    required this.candidate,
    required this.onChanged,
  });

  final TrackMatch match;
  final MatchCandidate candidate;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    final selected = match.selectedIndex != null;

    return Container(
      padding: EdgeInsets.all(tokens.spaceSm),
      decoration: BoxDecoration(
        color: tokens.surfaceSmoked,
        borderRadius: BorderRadius.circular(tokens.radiusMd),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Row(
        children: [
          Checkbox(
            value: selected,
            onChanged: (v) => onChanged(v ?? false),
            activeColor: tokens.goldAccent,
          ),
          SizedBox(width: tokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  match.track.title,
                  style: textTheme.bodyMedium?.copyWith(
                    color: tokens.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  match.track.artists.join(', '),
                  style: textTheme.bodySmall?.copyWith(
                    color: tokens.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: tokens.spaceSm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${candidate.score}%',
                style: textTheme.bodyMedium?.copyWith(
                  color: candidate.score >= 75
                      ? tokens.goldAccent
                      : tokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                _reasonLabel(match.reason),
                style: textTheme.bodySmall?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _reasonLabel(MatchReason? reason) {
    switch (reason) {
      case MatchReason.lowConfidence:
        return 'Confiance faible';
      case MatchReason.ambiguous:
        return 'Ambigu';
      case MatchReason.durationMismatch:
        return 'Durée différente';
      case MatchReason.noCatalogCandidates:
        return 'Pas de candidat';
      case MatchReason.catalogLookupFailed:
        return 'Erreur catalogue';
      default:
        return '';
    }
  }
}

/// Écran 4 : Fini (succès)
class _CompletedView extends StatelessWidget {
  const _CompletedView({required this.playlistId, required this.playlistTitle});

  final String playlistId;
  final String playlistTitle;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(
          MingCuteIcons.checkCircleLine,
          color: tokens.goldAccent,
          fontSize: 48,
        ),
        SizedBox(height: tokens.spaceMd),
        Text(
          'Playlist créée',
          style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
        ),
        SizedBox(height: tokens.spaceXs),
        Text(
          playlistTitle,
          style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
          textAlign: TextAlign.center,
        ),
        SizedBox(height: tokens.spaceMd),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            key: const Key('import-completed-open'),
            onPressed: () {
              Navigator.of(context).pop();
              context.push('/playlist/$playlistId');
            },
            style: FilledButton.styleFrom(
              backgroundColor: tokens.goldAccent,
              foregroundColor: tokens.backgroundDeep,
              minimumSize: const Size(44, 44),
            ),
            child: Text('Ouvrir la playlist', style: textTheme.labelLarge),
          ),
        ),
      ],
    );
  }
}

/// Écran 4 : Fini (échec)
class _FailedView extends StatelessWidget {
  const _FailedView({required this.failure, required this.onRetry});

  final ImportFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(
          MingCuteIcons.alertLine,
          color: tokens.errorColor,
          fontSize: 48,
        ),
        SizedBox(height: tokens.spaceMd),
        Text(
          'Import échoué',
          style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
        ),
        SizedBox(height: tokens.spaceXs),
        Text(
          _failureMessage(failure.reason),
          style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
          textAlign: TextAlign.center,
        ),
        SizedBox(height: tokens.spaceMd),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  foregroundColor: tokens.textSecondary,
                ),
                child: Text('Fermer', style: textTheme.labelLarge),
              ),
            ),
            SizedBox(width: tokens.spaceSm),
            Expanded(
              child: FilledButton(
                key: const Key('import-failure-message'),
                onPressed: onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.errorColor,
                  foregroundColor: tokens.backgroundDeep,
                  minimumSize: const Size(44, 44),
                ),
                child: Text('Réessayer', style: textTheme.labelLarge),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _failureMessage(ImportFailureReason reason) {
    switch (reason) {
      case ImportFailureReason.unsupportedHost:
        return 'Ce lien n\'est pas supporté. Utilisez YouTube, Spotify, Deezer, Apple Music ou SoundCloud.';
      case ImportFailureReason.fetchFailed:
        return 'Impossible de récupérer la playlist. Vérifiez qu\'elle est publique et accessible.';
      case ImportFailureReason.noTracks:
        return 'Aucun titre trouvé dans cette playlist.';
      case ImportFailureReason.matchingFailed:
        return 'Aucun titre n\'a pu être identifié dans le catalogue. Vérifiez votre connexion.';
      case ImportFailureReason.finalizeFailed:
        return 'Erreur lors de la création de la playlist locale.';
      case ImportFailureReason.catalogLookupFailed:
        return 'Erreur lors de la recherche dans le catalogue. Réessayez plus tard.';
    }
  }
}
