import 'package:flutter/widgets.dart';

/// Marque les pages affichées dans la coquille de bureau Lucid : elles n'ont
/// alors ni barre de titre, ni fond, ni mini-lecteur à elles.
class LucidShellScope extends InheritedWidget {
  const LucidShellScope({required super.child, super.key});

  static bool isActive(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LucidShellScope>() != null;

  @override
  bool updateShouldNotify(LucidShellScope oldWidget) => false;
}
