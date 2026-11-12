import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:anymusic/shared/icons/app_icon.dart';

Widget _wrap(Widget child) => MaterialApp(home: child);

void main() {
  group('AppIcon', () {
    testWidgets('renders Text with MingCute fontFamily', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_wrap(const AppIcon(MingCuteIcons.musicLine)));

      final textFinder = find.byType(Text);
      expect(textFinder, findsOneWidget);

      final text = tester.widget<Text>(textFinder);
      // fontFamily résolu inclut le préfixe package/
      expect(text.style?.fontFamily, contains('MingCute'));
    });

    testWidgets('default fontSize is 24', (WidgetTester tester) async {
      await tester.pumpWidget(_wrap(const AppIcon(MingCuteIcons.musicLine)));

      final text = tester.widget<Text>(find.byType(Text));
      expect(text.style?.fontSize, 24);
    });

    testWidgets('fontSize parameter is respected', (WidgetTester tester) async {
      await tester.pumpWidget(
        _wrap(const AppIcon(MingCuteIcons.musicLine, fontSize: 32)),
      );

      final text = tester.widget<Text>(find.byType(Text));
      expect(text.style?.fontSize, 32);
    });

    testWidgets('color parameter overrides IconTheme', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          IconTheme(
            data: const IconThemeData(color: Colors.red),
            child: const AppIcon(MingCuteIcons.musicLine, color: Colors.blue),
          ),
        ),
      );

      final text = tester.widget<Text>(find.byType(Text));
      expect(text.style?.color, Colors.blue);
    });

    testWidgets('semanticsLabel appears in semantics tree', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        _wrap(const AppIcon(MingCuteIcons.musicLine, semanticsLabel: 'Music')),
      );

      final semantics = tester.getSemantics(find.byType(AppIcon));
      // label peut contenir des caractères de formatage, on vérifie la présence
      expect(semantics.label, contains('Music'));
    });

    test('const AppIcon compiles in const context', () {
      const icon = AppIcon(MingCuteIcons.musicLine);
      expect(icon.icon, MingCuteIcons.musicLine);
      expect(icon.fontSize, 24);
      expect(icon.color, isNull);
      expect(icon.semanticsLabel, isNull);
    });
  });
}
