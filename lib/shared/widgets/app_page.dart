// Mise en page des écrans : en-tête à grand titre (au lieu de l'AppBar
// Material générique), en-têtes de section, marges adaptatives et largeur
// de lecture maximale sur grand écran.

import 'package:anymusic/core/theme/glass.dart';

import 'package:flutter/material.dart';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';

/// Écran racine d'un onglet : fond noir, en-tête à grand titre fixe,
/// corps libre en dessous. Le corps reçoit les insets de la barre basse
/// via MediaQuery (Scaffold.extendBody de la coquille).
class AppPage extends StatelessWidget {
  const AppPage({
    required this.title,
    required this.body,
    super.key,
    this.subtitle,
    this.actions = const [],
    this.bottom,
    this.floatingActionButton,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  /// Bandeau sous le titre (sélecteur de vue, champ de recherche…).
  final Widget? bottom;
  final Widget body;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) {
    return AmbientBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: floatingActionButton,
        body: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeader(
                title: title,
                subtitle: subtitle,
                actions: actions,
                bottom: bottom,
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

/// En-tête d'écran : grand titre, sous-titre, actions alignées à droite.
class PageHeader extends StatelessWidget {
  const PageHeader({
    required this.title,
    super.key,
    this.subtitle,
    this.actions = const [],
    this.bottom,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final gutter = AppSpacing.pageGutter(width);
    final compact = width < AppBreakpoints.compact;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        compact ? AppSpacing.md : AppSpacing.xl,
        gutter - AppSpacing.sm,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Sous-écran (ex. Paramètres sous Profil) : retour visible.
              if (ModalRoute.of(context)?.impliesAppBarDismissal ?? false)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpacing.sm),
                  child: IconButton(
                    tooltip: 'Retour',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: compact
                            ? AppText.h1.copyWith(fontSize: 28)
                            : AppText.h1,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(subtitle!, style: AppText.secondary),
                    ],
                  ],
                ),
              ),
              ...actions,
            ],
          ),
          if (bottom != null) ...[
            const SizedBox(height: AppSpacing.lg),
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.sm),
              child: bottom!,
            ),
          ],
        ],
      ),
    );
  }
}

/// Titre de section (+ action optionnelle à droite, ex. « Tout voir »).
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    required this.title,
    super.key,
    this.trailing,
    this.padding,
    this.eyebrow,
  });

  final String title;
  final String? eyebrow;
  final Widget? trailing;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding ?? EdgeInsets.zero,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (eyebrow != null) ...[
                  Text(eyebrow!.toUpperCase(), style: AppText.overline),
                  const SizedBox(height: AppSpacing.xs),
                ],
                Semantics(
                  header: true,
                  child: Text(title, style: AppText.section),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Centre le contenu et borne sa largeur (lecture confortable en large).
class ContentWidth extends StatelessWidget {
  const ContentWidth({required this.child, super.key, this.maxWidth = 1280});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Padding bas à ajouter aux listes : barre de navigation flottante
/// (incluse dans MediaQuery.padding par la coquille) + respiration.
double bottomListInset(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + AppSpacing.xl;

/// Nombre de colonnes d'une grille d'affiches pour une largeur donnée.
int posterColumns(double width, {double minTile = 150}) =>
    (width / minTile).floor().clamp(2, 10);
