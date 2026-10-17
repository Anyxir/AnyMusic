import 'package:anymusic/features/home/presentation/home_screen.dart';
import 'package:anymusic/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets("l'app démarre sur l'accueil du shell", (tester) async {
    await tester.pumpWidget(const ProviderScope(child: AnymusicApp()));
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
