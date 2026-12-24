// Horloge des animations sans fin : cadence bornée, un répit après chaque
// image, arrêt complet sans abonné.
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('bat à la cadence prévue, quelle que soit celle de l écran', (
    t,
  ) async {
    await t.pumpWidget(const SizedBox());
    var a = 0, b = 0;
    void onA(double _) => a++;
    void onB(double _) => b++;
    AmPulse.instance
      ..add(onA)
      ..add(onB);
    // Écran à 240 Hz pendant une seconde.
    for (var i = 0; i < 240; i++) {
      await t.pump(const Duration(microseconds: 4167));
    }
    expect(a, inInclusiveRange(20, AmPulse.framesPerSecond + 1));
    expect(b, a, reason: 'un seul battement pour tous');

    AmPulse.instance
      ..remove(onA)
      ..remove(onB);
    expect(AmPulse.instance.isRunning, isFalse);
    final last = a;
    await t.pump(const Duration(seconds: 1));
    expect(a, last);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('sans nouvelle image, pas de nouveau battement', (t) async {
    await t.pumpWidget(const SizedBox());
    var n = 0;
    void on(double _) => n++;
    AmPulse.instance.add(on);
    // L'horloge avance sans dessin : fil occupé ou fenêtre masquée.
    await t.binding.delayed(const Duration(seconds: 2));
    expect(n, 1);
    AmPulse.instance.remove(on);
    await t.pump();
  });
}
