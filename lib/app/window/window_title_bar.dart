/// Barre de titre Windows personnalisée (retour 2026-10-25, P6).
///
/// Posée par le chemin Windows de `main()` via
/// `AnymusicApp(withWindowTitleBar: true)` (gate `Platform.isWindows`) :
/// la fenêtre natif est ouverte en `TitleBarStyle.hidden`, la barre
/// système est remplacée par cette ligne de verre — **hauteur 44** (jeton
/// `size44`, plancher souple : le titre grandit avec l'échelle de texte,
/// jamais calé).
///
/// Contrat d'interaction :
/// - zone de titre = **glisser** → `startDragging()`,
///   **double-appui** → `toggleMaximize()`, curseur **par défaut** (flèche,
///   pas de `MouseRegion move`) ;
/// - boutons 44×44 : réduire, agrandir ↔ restaurer (flux
///   `maximizedChanged`), fermer — sémantique `button` + libellé explicite
///   (jamais d'icône nue). **Aucun `tooltip`** : `Tooltip` exige un
///   ancêtre `Overlay`, absent ici (barre au-dessus du routeur) — il
///   cassait les boutons (retour 2026-10-26) ;
/// - animations (retour 2026-10-26) : **fermer** et **réduire** déclenchent
///   un fondu Flutter (`windowAnimatingProvider`) avant l'opération réelle ;
///   **agrandir/restaurer** anime les dimensions de la fenêtre
///   (`windowAnimationFrames`) ;
/// - survol : **fond or** `goldAccent` + glyphe `backgroundDeep` ; fermer
///   garde sa pastille rouge `errorColor` (destructif = danger). Le glyphe
///   et le libellé restent les canaux non-couleur.
///
/// Aucune valeur de style hors [AnymusicTokens] ; aucune dépendance à
/// `window_manager` : la barre ne lit que `windowOpsProvider`.
library;

import 'dart:async';

import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_sficon/flutter_sficon.dart';

/// Ligne de fenêtre au-dessus du routeur (jamais montée ailleurs qu'à la
/// racine du `builder` de `MaterialApp.router`).
class WindowTitleBar extends ConsumerWidget {
  const WindowTitleBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final ops = ref.watch(windowOpsProvider);

    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: tokens.size44),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tokens.surfaceGlass,
          border: Border(bottom: BorderSide(color: tokens.hairlineBorder)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Zone de titre : déplacer + appui double. Sémantique
            // **honnête** (règle du dépôt) : ni rôle `button`, ni libellé
            // d'action — un appui seul ne fait rien ; le hint décrit les
            // deux gestes. Curseur **par défaut** (flèche) : pas de
            // MouseRegion `move` (retour 2026-10-26), le glisser reste.
            Expanded(
              child: Semantics(
                container: true,
                label: 'Fenêtre AnyMusic',
                hint: 'Glisser pour déplacer, double-appui pour agrandir',
                sortKey: const OrdinalSortKey(0),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (_) => ops.startDragging(),
                  onDoubleTap: () => ops.toggleMaximize(),
                  child: Padding(
                    padding: EdgeInsets.only(left: tokens.spaceMd),
                    child: Text(
                      'AnyMusic',
                      style: textTheme.titleSmall?.copyWith(
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _windowButton(
              key: const Key('window-minimize'),
              label: 'Réduire la fenêtre',
              icon: ControlIcons.windowMinimize,
              onPressed: () {
                // Réduction animée (retour 2026-10-26) : fondu Flutter
                // puis minimisation. Jamais de `setBounds` — cela
                // écraserait les limites de restauration de Windows.
                if (ref.read(windowAnimatingProvider)) return;
                ref.read(windowAnimatingProvider.notifier).startAnimating();
                unawaited(
                  Future<void>.delayed(tokens.durationBase).then((_) async {
                    await ops.minimize();
                    // La fenêtre restaurée doit être visible à nouveau.
                    ref.read(windowAnimatingProvider.notifier).stopAnimating();
                  }),
                );
              },
              tokens: tokens,
              sortIndex: 1,
            ),
            // Agrandi ↔ restaurer : l'état vient du flux (bascule du
            // système compris), le libellé suit — jamais la couleur seule.
            StreamBuilder<bool>(
              initialData: ops.maximized,
              stream: ops.maximizedChanged,
              builder: (context, snapshot) {
                final isMaximized = snapshot.data ?? ops.maximized;
                return isMaximized
                    ? _windowButton(
                        key: const Key('window-restore'),
                        label: 'Restaurer la fenêtre',
                        icon: ControlIcons.windowRestore,
                        onPressed: () => ops.toggleMaximize(),
                        tokens: tokens,
                        sortIndex: 2,
                      )
                    : _windowButton(
                        key: const Key('window-maximize'),
                        label: 'Agrandir la fenêtre',
                        icon: ControlIcons.windowMaximize,
                        onPressed: () => ops.toggleMaximize(),
                        tokens: tokens,
                        sortIndex: 2,
                      );
              },
            ),
            _windowButton(
              key: const Key('window-close'),
              label: 'Fermer la fenêtre',
              icon: ControlIcons.windowClose,
              onPressed: () {
                // Garde anti-double-appui : la séquence est déjà lancée.
                if (ref.read(windowAnimatingProvider)) return;
                // Fermeture animée (retour 2026-10-26) : le fondu
                // précède la fermeture réelle. L'écorce Windows regarde
                // `windowAnimatingProvider` pour animer l'opacité.
                ref.read(windowAnimatingProvider.notifier).startAnimating();
                unawaited(
                  Future<void>.delayed(tokens.durationBase)
                      .then((_) => ops.close()),
                );
              },
              tokens: tokens,
              sortIndex: 3,
              danger: true,
            ),
          ],
        ),
      ),
    );
  }
}

/// Bouton de fenêtre : cible 44 px EXACTE (`fixedSize` + `minimumSize` +
/// `tapTargetSize: shrinkWrap` — M3 re-gonfle sinon à 48, mesure du
/// dépôt), sémantique portée **au-dehors** de l'`IconButton` (clé =
/// nœud testable, comme les tuiles de playlist).
///
/// **Aucun `tooltip`** (retour 2026-10-26) : `IconButton(tooltip:)`
/// construit un `Tooltip` qui exige un ancêtre `Overlay`, et la barre vit
/// dans le `builder` au-dessus du routeur — sans Overlay. Le tooltip y
/// cassait les boutons (assertion en debug, `Overlay.of()` qui lève au
/// tap en release). Le libellé sémantique (ici) porte déjà l'information
/// pour le lecteur d'écran ; le titre natif fait le reste.
///
/// Survol : **fond `goldAccent`** + glyphe en `backgroundDeep` (contraste
/// sur l'or) — jamais une icône blanche. [danger] (fermer) garde sa
/// pastille `errorColor` + glyphe `textPrimary` (contraste sur le rouge).
/// L'état survol n'est pas un état sémantique : il est transitoire, et
/// l'action reste annoncée par le libellé.
Widget _windowButton({
  required Key key,
  required String label,
  required IconData icon,
  required VoidCallback onPressed,
  required AnymusicTokens tokens,
  required double sortIndex,
  bool danger = false,
}) {
  return Semantics(
    key: key,
    button: true,
    label: label,
    sortKey: OrdinalSortKey(sortIndex),
    child: IconButton(
      // `styleFrom` prend des couleurs simples : les états (survol) se
      // déclinent en `copyWith` de propriétés — même couple que le T3.
      style:
          IconButton.styleFrom(
            // Cible 44 EXACTE : Material 3 impose `fixedSize` 48×48 et le
            // tap target « padded » (_InputPadding) re-gonfle à 48 — sans
            // `shrinkWrap`, la barre ferait 48 de haut au lieu du jeton
            // `size44` (mesure du dépôt : il faut les trois).
            fixedSize: const Size(44, 44),
            minimumSize: const Size(44, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(tokens.radiusSm),
            ),
          ).copyWith(
            foregroundColor: WidgetStateProperty.resolveWith<Color?>(
              (states) => !states.contains(WidgetState.hovered)
                  ? tokens.textSecondary
                  : danger
                  ? tokens.textPrimary
                  : tokens.backgroundDeep,
            ),
            backgroundColor: WidgetStateProperty.resolveWith<Color?>(
              (states) => !states.contains(WidgetState.hovered)
                  ? null
                  : danger
                  ? tokens.errorColor
                  : tokens.goldAccent,
            ),
          ),
      onPressed: onPressed,
      // Pas de `color:` explicite : la couleur suit le style du bouton
      // (survol inclus) par l'IconTheme, là où `SFIcon` la lit. Taille =
      // jeton `iconAction` (20 px), pas la valeur par défaut 24 (trop
      // grosse dans une barre de 44, retour 2026-10-26).
      icon: SFIcon(icon, fontSize: tokens.iconAction),
    ),
  );
}
