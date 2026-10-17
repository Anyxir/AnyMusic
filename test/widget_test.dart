import 'package:anymusic/features/home/presentation/home_screen.dart';
import 'package:anymusic/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets("l'app démarre sur l'accueil du shell", (tester) async {
    await tester.pumpWidget(const ProviderScope(child: AnymusicApp()));
    expect(find.byType(HomeScreen), findsOneWidget);
    // Surface de test par défaut : 800 px de large → la coquille montre le
    // rail (barre réservée aux fenêtres compactes, < 600 px).
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
