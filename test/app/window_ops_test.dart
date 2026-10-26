// Couture fenêtre (retour 2026-10-26) — comportement NATIF de la bascule
// agrandir/restaurer.
//
// Contrat : `WindowManagerOps.toggleMaximize()` doit déléguer à Windows —
// `maximize()` / `unmaximize()` du plugin `window_manager`, qui postent
// `WM_SYSCOMMAND` (`SC_MAXIMIZE` / `SC_RESTORE`) : animations natives,
// maximisation sur la zone de travail, état snap gérés par le système.
//
// Jamais de `setBounds` (ancien bug 2026-10-26 : l'animation custom en
// Dart remplaçait le natif — les bornes s'écrasaient et les animations
// Windows disparaissaient). La source du plugin prouve que `Maximize()` /
// `Unmaximize()` ne mutent aucun style de fenêtre (seuls `SetResizable`
// et le plein écran touchent `WS_THICKFRAME`) : la note historique
// « maximize() réinitialise WS_CAPTION » était fausse.
//
// Hôte de test : canal `window_manager` simulé (journal des MethodCall +
// réponse pilotée pour `isMaximized`) — aucun runner Windows réel.
import 'package:anymusic/app/window/window_ops.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('window_manager');

  late List<MethodCall> log;
  late bool platformMaximized;

  setUp(() {
    log = <MethodCall>[];
    platformMaximized = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          log.add(call);
          if (call.method == 'isMaximized') return platformMaximized;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('basculer hors agrandi appelle maximize() natif, sans '
      'setBounds', (tester) async {
    final ops = WindowManagerOps();

    await ops.toggleMaximize();

    expect(log.map((call) => call.method), ['isMaximized', 'maximize']);
    expect(log[1].arguments, <String, dynamic>{'vertically': false});
  });

  testWidgets('basculer agrandi appelle unmaximize() natif, sans setBounds', (
    tester,
  ) async {
    platformMaximized = true;
    final ops = WindowManagerOps();

    await ops.toggleMaximize();

    expect(log.map((call) => call.method), ['isMaximized', 'unmaximize']);
  });

  testWidgets('aucune borne ni frame d\'animation Dart n\'est calculée '
      '(le système gère)', (tester) async {
    platformMaximized = false;
    final ops = WindowManagerOps();

    await ops.toggleMaximize();

    expect(
      log.where((call) => call.method == 'setBounds'),
      isEmpty,
      reason: 'setBounds écrase les limites de restauration de Windows',
    );
  });
}
