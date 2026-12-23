/// Champ de recherche AnyMusic (rapport §6.6 « Inputs », E-25, E-30 ; §7.2).
///
/// Barre de recherche de 32 px de haut et 220 px de large, rayon 9 :
/// - icône de loupe à gauche, champ au centre, bouton « effacer » à droite
///   (présent seulement quand le texte n'est pas vide) ;
/// - `Escape` vide le champ (raccourci AnyMusic) ;
/// - libellé sémantique explicite (« Rechercher ») — jamais une loupe muette.
library;

import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';

/// Hauteur du champ AnyMusic (32 px).
const double amSearchFieldHeight = 32;

/// Largeur du champ AnyMusic (220 px).
const double amSearchFieldWidth = 220;

/// Rayon du champ AnyMusic (9 px).
const double amSearchFieldRadius = 9;

/// Champ de recherche AnyMusic.
class AmSearchField extends StatefulWidget {
  const AmSearchField({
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
  State<AmSearchField> createState() => _AmSearchFieldState();
}

class _AmSearchFieldState extends State<AmSearchField> {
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
    final tokens = context.amTokens;

    return Semantics(
      textField: true,
      label: widget.hint,
      child: SizedBox(
        width: amSearchFieldWidth,
        height: amSearchFieldHeight,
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
              key: const Key('am-search-field'),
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
                    : AmPressScale(
                        child: IconButton(
                          key: const Key('am-search-clear'),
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
                  borderRadius: BorderRadius.circular(amSearchFieldRadius),
                  borderSide: BorderSide(color: tokens.borderWhiteAlpha14),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(amSearchFieldRadius),
                  borderSide: BorderSide(color: tokens.borderWhiteAlpha14),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(amSearchFieldRadius),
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
