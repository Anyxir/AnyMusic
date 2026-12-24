import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('aller-retour JSON : chaque réglage est conservé', () {
    const look = LucidAppearance(
      background: LucidBackground.still,
      imageSource: LucidImageSource.page,
      pauseWhenInactive: true,
      speed: 2,
      blur: 20,
      brightness: 80,
      saturation: 90,
      contrast: 110,
      goldGlow: 30,
      panelOpacity: 70,
      borderWidth: 2,
      panelGap: 4,
      panelRadius: 6,
      nowPlayingPanel: false,
      pageBanner: false,
    );
    expect(LucidAppearance.fromJson(look.toJson()), look);
    expect(look, isNot(const LucidAppearance()));
  });

  test('JSON abîmé : défauts et bornes, jamais d exception', () {
    final look = LucidAppearance.fromJson(const {
      'background': 'inconnu',
      'speed': 'vite',
      'blur': 9999,
      'panelGap': -3,
      'pageBanner': 1,
    });
    expect(look.background, LucidBackground.animated);
    expect(look.speed, 1);
    expect(look.blur, LucidAppearance.blurRange.$2);
    expect(look.panelGap, 0);
    expect(look.pageBanner, isTrue);
  });

  test('un changement est enregistré puis relu', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    first
        .read(lucidAppearanceProvider.notifier)
        .change((a) => a.copyWith(goldGlow: 40));
    expect(first.read(lucidAppearanceProvider).goldGlow, 40);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    first.dispose();

    final second = ProviderContainer();
    addTearDown(second.dispose);
    second.listen(lucidAppearanceProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(second.read(lucidAppearanceProvider).goldGlow, 40);
  });

  test('préférence illisible : défauts', () async {
    SharedPreferences.setMockInitialValues({kLucidAppearancePrefKey: '{oups'});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(lucidAppearanceProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(container.read(lucidAppearanceProvider), const LucidAppearance());
  });
}
