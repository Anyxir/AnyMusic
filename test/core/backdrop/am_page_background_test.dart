// Tests du fond vivant (habillage Lucid, 2026-12-24) : choix de la pochette
// source, un seul fond peint en bureau, réglages, mouvement et arrêt.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/shared/widgets/am_page_background.dart';
import 'package:anymusic/shared/widgets/lucid_backdrop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Image unie rouge de 40 × 40, produite sur place.
Future<ui.Image> _red() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 40, 40),
    Paint()..color = const Color(0xFFFF0000),
  );
  return recorder.endRecording().toImage(40, 40);
}

LucidBackdrop _backdrop(WidgetTester t) =>
    t.widget<LucidBackdrop>(find.byType(LucidBackdrop));

String? _url(WidgetTester t) {
  final image = _backdrop(t).image as ResizeImage?;
  return (image?.imageProvider as NetworkImage?)?.url;
}

LucidBackdropPainter _painter(WidgetTester t) =>
    t.widget<CustomPaint>(find.byKey(const Key('lucid-backdrop'))).painter!
        as LucidBackdropPainter;

void main() {
  Widget page(
    AmPageBackground child, {
    LucidAppearance look = const LucidAppearance(),
    bool desktop = false,
  }) => ProviderScope(
    overrides: [if (desktop) amDesktopModeProvider.overrideWithValue(true)],
    child: MaterialApp(
      home: LucidAppearanceScope(appearance: look, child: child),
    ),
  );

  group('AmPageBackground', () {
    const both = AmPageBackground(
      coverUrl: 'https://cdn.test/page.jpg',
      ambientUrl: 'https://cdn.test/track.jpg',
    );

    testWidgets('le morceau en cours donne ses couleurs par défaut', (t) async {
      await t.pumpWidget(page(both));
      expect(_url(t), 'https://cdn.test/track.jpg');
    });

    testWidgets('réglage « page ouverte » : la pochette de la page', (t) async {
      await t.pumpWidget(
        page(
          both,
          look: const LucidAppearance(imageSource: LucidImageSource.page),
        ),
      );
      expect(_url(t), 'https://cdn.test/page.jpg');
    });

    testWidgets('sans pochette : lueurs seules, aucune image', (t) async {
      await t.pumpWidget(page(const AmPageBackground(coverUrl: '')));
      expect(_backdrop(t).image, isNull);
      expect(_painter(t).texture, isNull);
    });

    testWidgets('bureau : seule l instance racine peint', (t) async {
      await t.pumpWidget(page(const AmPageBackground(), desktop: true));
      expect(find.byType(LucidBackdrop), findsNothing);
      await t.pumpWidget(
        page(const AmPageBackground(root: true), desktop: true),
      );
      expect(find.byType(LucidBackdrop), findsOneWidget);
    });

    testWidgets('fond noir uni : rien n est animé ni dessiné', (t) async {
      await t.pumpWidget(
        page(
          both,
          look: const LucidAppearance(background: LucidBackground.solid),
        ),
      );
      expect(find.byKey(const Key('lucid-backdrop')), findsNothing);
    });

    testWidgets('le fond ne capte aucun geste', (t) async {
      await t.pumpWidget(page(both));
      final ignore = t.widget<IgnorePointer>(
        find
            .ancestor(
              of: find.byType(LucidBackdrop),
              matching: find.byType(IgnorePointer),
            )
            .first,
      );
      expect(ignore.ignoring, isTrue);
    });
  });

  group('LucidBackdrop : mouvement', () {
    Widget backdrop({
      bool animate = true,
      bool reduce = false,
      LucidAppearance look = const LucidAppearance(),
    }) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: LucidBackdrop(image: null, animate: animate, appearance: look),
      ),
    );

    Future<double> elapsed(WidgetTester t) async {
      final time = _painter(t).time;
      final before = time.value;
      // Le fond mesure le temps réel : attente réelle, puis minuteries.
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await t.pump(const Duration(milliseconds: 100));
      return time.value - before;
    }

    testWidgets('animé : le temps avance ; figé : non', (t) async {
      await t.pumpWidget(backdrop());
      expect(await elapsed(t), greaterThan(0));

      await t.pumpWidget(
        backdrop(
          look: const LucidAppearance(background: LucidBackground.still),
        ),
      );
      expect(await elapsed(t), 0);
    });

    testWidgets('animations réduites : immobile', (t) async {
      await t.pumpWidget(backdrop(reduce: true));
      expect(await elapsed(t), 0);
    });

    testWidgets('fenêtre masquée : arrêt ; sans focus : selon le réglage', (
      t,
    ) async {
      addTearDown(
        () =>
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );
      await t.pumpWidget(backdrop());
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(await elapsed(t), greaterThan(0));

      await t.pumpWidget(
        backdrop(look: const LucidAppearance(pauseWhenInactive: true)),
      );
      expect(await elapsed(t), 0);

      await t.pumpWidget(backdrop());
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(await elapsed(t), 0);
    });
  });

  test('texture : disque de la couleur de la pochette, coins vides', () async {
    final cover = await _red();
    final texture = await renderCoverTexture(cover, const LucidAppearance());
    final ByteData bytes = (await texture.toByteData())!;
    int at(int x, int y, int channel) =>
        bytes.getUint8((y * texture.width + x) * 4 + channel);

    final c = texture.width ~/ 2;
    expect(at(c, c, 3), 255, reason: 'centre opaque');
    expect(at(c, c, 0), greaterThan(100), reason: 'rouge conservé');
    expect(at(c, c, 1), lessThan(20));
    expect(at(0, 0, 3), 0, reason: 'coin transparent');
  });
}
