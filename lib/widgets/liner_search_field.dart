/// Champ de recherche Liner (rapport §6.6 « Inputs », E-25, E-30 ; §7.2).
///
/// Barre de recherche de 32 px de haut et 220 px de large, rayon 9 :
/// - icône de loupe à gauche, champ au centre, bouton « effacer » à droite
///   (présent seulement quand le texte n'est pas vide) ;
/// - `Escape` vide le champ (raccourci Liner) ;
/// - libellé sémantique explicite (« Rechercher ») — jamais une loupe muette.
library;

import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/shared/widgets/liner_press_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';

/// Hauteur du champ Liner (32 px).
const double linerSearchFieldHeight = 32;

/// Largeur du champ Liner (220 px).
const double linerSearchFieldWidth = 220;

/// Rayon du champ Liner (9 px).
const double linerSearchFieldRadius = 9;

/// Champ de recherche Liner.
class LinerSearchField extends StatefulWidget {
  const LinerSearchField({
    super.key,
    required this.onChanged,
    this.initialValue = '',
    this.hint = 'Rechercher',
  });

  /// Rappelé à chaque frappe (le filtrage est fait par l'appelant).
  final ValueChanged<String> onChanged;

  /// Valeur initiale (restaurée, par exemple, depuis une préférence).
  final String initialValue;

  /// Texte d'aide affiché quand le champ est vide.
  final String hint;

  @override
  State<LinerSearchField> createState() => _LinerSearchFieldState();
}

class _LinerSearchFieldState extends State<LinerSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clear() {
    _controller.clear();
    widget.onChanged('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return Semantics(
      textField: true,
      label: widget.hint,
      child: SizedBox(
        width: linerSearchFieldWidth,
        height: linerSearchFieldHeight,
        child: Shortcuts(
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.escape): _ClearIntent(),
          },
          child: Actions(
            actions: <Type, Action<Intent>>{
              _ClearIntent: CallbackAction<_ClearIntent>(
                onInvoke: (_) {
                  _clear();
                  return null;
                },
              ),
            },
            child: TextField(
              key: const Key('liner-search-field'),
              controller: _controller,
              onChanged: (value) {
                widget.onChanged(value);
                setState(() {});
              },
              style: TextStyle(
                fontSize: tokens.textSizeMd,
                color: tokens.textPrimary,
                fontFamily: tokens.fontDefault,
              ),
              cursorColor: tokens.accentPrimary,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: tokens.borderWhiteAlpha14,
                hintText: widget.hint,
                hintStyle: TextStyle(
                  fontSize: tokens.textSizeMd,
                  color: tokens.textTertiary,
                  fontFamily: tokens.fontDefault,
                ),
                prefixIcon: Icon(
                  MingCuteIcons.searchLine,
                  size: 16,
                  color: tokens.textSecondary,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 28,
                  minHeight: 28,
                ),
                suffixIcon: _controller.text.isEmpty
                    ? null
                    : LinerPressScale(
                        child: IconButton(
                          key: const Key('liner-search-clear'),
                          icon: Icon(
                            MingCuteIcons.closeLine,
                            size: 16,
                            color: tokens.textSecondary,
                          ),
                          tooltip: 'Effacer la recherche',
                          onPressed: _clear,
                          splashRadius: 14,
                        ),
                      ),
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 28,
                  minHeight: 28,
                ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(linerSearchFieldRadius),
                  borderSide: BorderSide(color: tokens.borderWhiteAlpha14),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(linerSearchFieldRadius),
                  borderSide: BorderSide(color: tokens.borderWhiteAlpha14),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(linerSearchFieldRadius),
                  borderSide: BorderSide(color: tokens.accentPrimary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Intention « effacer » (raccourci `Escape`).
class _ClearIntent extends Intent {
  const _ClearIntent();
}
