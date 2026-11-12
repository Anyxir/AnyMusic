import 'package:flutter/widgets.dart';

/// Icône générique lisant `fontFamily` / `fontPackage` depuis [IconData].
/// Miroir de `SFIcon` (flutter_sficon 1.3.0) mais sans dépendre des
/// champs privés `SFIcons._kFontFamily` / `SFIcons._kFontPackage`.
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.fontSize = 24,
    this.color,
    this.semanticsLabel,
  });

  final IconData icon;
  final double fontSize;
  final Color? color;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final effectiveColor = color ?? iconTheme.color!;

    final text = Text(
      String.fromCharCode(icon.codePoint),
      style: TextStyle(
        inherit: false,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontSize: fontSize,
        color: effectiveColor,
      ),
      semanticsLabel: semanticsLabel,
    );

    return semanticsLabel != null
        ? Semantics(label: semanticsLabel!, child: text)
        : text;
  }
}
