import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:flutter/material.dart';

/// États transitoires partagés par tous les écrans : chargement, vide, erreur.
///
/// Un seul composant pour les trois états garantit la même composition
/// partout — centrement, espacements, cibles — et fait de [StateView.error]
/// la seule porte des messages d'erreur côté UI.
///
/// Motion : les changements d'état se fondent en `tokens.durationFast`, réduits
/// à 0 ms dès que `MediaQuery.disableAnimations` est actif (reduced motion) ;
/// sous reduced motion l'indicateur de chargement n'est de toute façon pas
/// animé — c'est un anneau statique.
class StateView extends StatelessWidget {
  /// Chargement : indicateur animé et libellé optionnel ; anneau statique
  /// (jamais d'animation) sous reduced-motion.
  const StateView.loading({super.key, this.label})
    : _kind = _StateViewKind.loading,
      title = null,
      message = null,
      action = null,
      actionLabel = null,
      artwork = null;

  /// État vide : titre, message optionnel, action optionnelle.
  const StateView.empty({
    super.key,
    required this.title,
    this.message,
    this.action,
    this.actionLabel,
    this.artwork,
  }) : assert(
         action == null || actionLabel != null,
         'StateView.empty : actionLabel est requis dès que action est fourni.',
       ),
       _kind = _StateViewKind.empty,
       label = null;

  /// Erreur : [message] est le texte affiché ; bouton « Réessayer » seulement
  /// si [onRetry] est fourni — aucun bouton, donc aucune fausse promesse.
  const StateView.error({
    super.key,
    required this.message,
    VoidCallback? onRetry,
    this.artwork,
  }) : _kind = _StateViewKind.error,
       label = null,
       title = null,
       action = onRetry,
       actionLabel = null;

  /// Libellé sous l'indicateur de chargement.
  final String? label;

  /// Titre de l'état vide.
  final String? title;

  /// Message secondaire (vide) ou message d'erreur (erreur).
  final String? message;

  /// Action secondaire (vide) ou nouvelle tentative (erreur).
  final VoidCallback? action;

  /// Libellé de [action] ; obligatoire avec une action dans l'état vide.
  final String? actionLabel;

  /// Artwork au-dessus du titre (vide/erreur) — logo discret des états
  /// vides (spec §9). `null` → aucun changement de comportement par
  /// défaut, ordre de rendu inchangé.
  final Widget? artwork;

  /// Seule copie écrite en dur du composant : libellé de repli du bouton de
  /// nouvelle tentative, en français comme le reste de l'app (« Réessayer »,
  /// même terme que les téléchargements) — à emmener dans la table de
  /// chaînes dès que l'app est localisée.
  static const String _retryLabel = 'Réessayer';

  final _StateViewKind _kind;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    // Reduced motion : toute animation du composant s'écroule à 0 ms.
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : tokens.durationFast;
    return Center(
      child: Padding(
        padding: EdgeInsets.all(tokens.spaceLg),
        child: AnimatedSwitcher(
          duration: motion,
          transitionBuilder: amFade,
          child: _body(context),
        ),
      ),
    );
  }

  /// Le corps porte la clé de l'état : deux États consécutifs occupent la même
  /// position dans l'arbre, c'est cette clé qui déclenche le fondu de
  /// [AnimatedSwitcher] — un rebuild du même état, lui, ne rejoue rien.
  Widget _body(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return switch (_kind) {
      _StateViewKind.loading => _loadingBody(context, tokens, textTheme),
      _StateViewKind.empty => _emptyBody(tokens, textTheme),
      _StateViewKind.error => _errorBody(tokens, textTheme),
    };
  }

  Widget _loadingBody(
    BuildContext context,
    AnymusicTokens tokens,
    TextTheme textTheme,
  ) {
    // Sous reduced-motion, aucune animation : un anneau d'or immobile tient
    // lieu d'indicateur, à la même place et de la même taille.
    final indicator = MediaQuery.disableAnimationsOf(context)
        ? SizedBox(
            key: const Key('static-loading-indicator'),
            width: tokens.spaceXl,
            height: tokens.spaceXl,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: tokens.goldAccent),
              ),
            ),
          )
        : const CircularProgressIndicator();
    return Column(
      key: const ValueKey<_StateViewKind>(_StateViewKind.loading),
      mainAxisSize: MainAxisSize.min,
      children: [
        indicator,
        if (label != null) ...[
          SizedBox(height: tokens.spaceMd),
          Text(label!, style: AppText.secondary),
        ],
      ],
    );
  }

  Widget _emptyBody(AnymusicTokens tokens, TextTheme textTheme) {
    // Géométrie du rapport §6.7 : min-h-300 seul, min-h-320 avec CTA
    // (gap-14 avant le bouton), titre 17/500 — 18/500 avec CTA — et
    // sous-titre 13 bridé à 320 px de large.
    //
    // Le minimum reste une contrainte : sous un parent déjà plus court
    // (feuille bornée), `enforce` le clamp à la place disponible — jamais
    // de débordement, et aucun LayoutBuilder (intrinsèques interdits sous
    // SliverFillRemaining).
    final hasAction = action != null;
    return ConstrainedBox(
      key: const ValueKey<_StateViewKind>(_StateViewKind.empty),
      constraints: BoxConstraints(minHeight: hasAction ? 320 : 300),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          artwork ?? const _Medallion(icon: Icons.music_note_outlined),
          const SizedBox(height: AppSpacing.lg),
          Text(title!, textAlign: TextAlign.center, style: AppText.h3),
          if (message != null) ...[
            SizedBox(height: tokens.spaceSm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(
                message!,
                textAlign: TextAlign.center,
                style: AppText.secondary.copyWith(fontSize: 14),
              ),
            ),
          ],
          if (hasAction) ...[
            const SizedBox(height: AppSpacing.xl),
            _actionButton(),
          ],
        ],
      ),
    );
  }

  Widget _errorBody(AnymusicTokens tokens, TextTheme textTheme) {
    return Column(
      key: const ValueKey<_StateViewKind>(_StateViewKind.error),
      mainAxisSize: MainAxisSize.min,
      children: [
        artwork ??
            const _Medallion(
              icon: Icons.cloud_off_outlined,
              accent: AppPalette.error,
            ),
        const SizedBox(height: AppSpacing.lg),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            message!,
            textAlign: TextAlign.center,
            style: AppText.bodyStrong.copyWith(color: tokens.errorColor),
          ),
        ),
        if (action != null) ...[
          const SizedBox(height: AppSpacing.xl),
          _actionButton(),
        ],
      ],
    );
  }

  /// Cible interactive unique du composant : rôle `button` explicite pour le
  /// lecteur d'écran et plancher de cible ≥ 44 px. `tapTargetSize: padded`
  /// seul ne suffit pas sous Windows : la densité compacte (−8 px) y rabaisse
  /// le bouton à **40 px mesurés** (rouge du fix-round T6), sous le plancher
  /// de 44 — la densité standard accompagne donc le `padded`, même pattern
  /// que les autres cibles desktop de l'app (fix T5/T6).
  Widget _actionButton() {
    return Semantics(
      button: true,
      // Action utile en pilule : dorée pour un état vide (créer, chercher),
      // au trait pour « Réessayer » (AnyAnime).
      child: actionLabel != null
          ? FilledButton(
              onPressed: action,
              style: FilledButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                visualDensity: VisualDensity.standard,
              ),
              child: Text(actionLabel!),
            )
          : OutlinedButton(
              onPressed: action,
              style: OutlinedButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.padded,
                visualDensity: VisualDensity.standard,
              ),
              child: const Text(_retryLabel),
            ),
    );
  }
}

enum _StateViewKind { loading, empty, error }

/// Médaillon d'état (AnyAnime) : icône dans un disque teinté, liseré doux.
class _Medallion extends StatelessWidget {
  const _Medallion({required this.icon, this.accent = AppPalette.gold});

  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: accent.withValues(alpha: 0.1),
          border: Border.all(color: accent.withValues(alpha: 0.25)),
        ),
        child: Icon(icon, size: 24, color: accent),
      ),
    );
  }
}
