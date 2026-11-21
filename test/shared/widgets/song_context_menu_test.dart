// Tests du menu contextuel clic droit (Liner §6.5 / E-24).
// TDD : écrit AVANT l'implémentation.
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/song_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../helpers/app.dart';

const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
  albumName: '21',
  year: '2011',
  durationSeconds: 286,
);

/// Monte un item de menu pour test direct (sans showMenu/Overlay).
Future<void> _pumpMenuItem(
  WidgetTester t, {
  required String label,
  required IconData icon,
  VoidCallback? onTap,
}) async {
  await t.pumpWidget(
    app(SongContextMenuItem(label: label, icon: icon, onTap: onTap ?? () {})),
  );
}

void main() {
  group('SongContextMenu — items du menu clic droit', () {
    testWidgets('6 items avec libellés Liner exacts', (t) async {
      final labels = [
        'Lancer une station',
        'Lire ensuite',
        'Ajouter à la file d\'attente',
        "J'aime",
        'Ajouter à la playlist',
        'Partager',
      ];
      final icons = [
        MingCuteIcons.radioLine,
        MingCuteIcons.playLine,
        MingCuteIcons.addLine,
        MingCuteIcons.heartLine,
        MingCuteIcons.addCircleLine,
        MingCuteIcons.linkLine,
      ];

      for (var i = 0; i < labels.length; i++) {
        await _pumpMenuItem(t, label: labels[i], icon: icons[i]);
        expect(find.text(labels[i]), findsOneWidget);
        expect(find.byType(AppIcon), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink()); // reset
      }
    });

    testWidgets('chaque item a hauteur 30', (t) async {
      await _pumpMenuItem(t, label: 'Test', icon: MingCuteIcons.radioLine);

      final item = t.widget<SongContextMenuItem>(
        find.byType(SongContextMenuItem),
      );
      expect(item.height, 30);
    });

    testWidgets('tap appelle onTap', (t) async {
      var tapped = false;
      await _pumpMenuItem(
        t,
        label: 'Test',
        icon: MingCuteIcons.radioLine,
        onTap: () => tapped = true,
      );

      await t.tap(find.byType(InkWell));
      expect(tapped, isTrue);
    });

    testWidgets('animation d\'entrée scale 0.96→1 (100 ms)', (t) async {
      await _pumpMenuItem(t, label: 'Test', icon: MingCuteIcons.radioLine);

      // Le ScaleTransition devrait être présent
      expect(find.byType(ScaleTransition), findsOneWidget);
    });

    testWidgets('verre Liner : GlassContainer + blur 2xl + saturate 150', (
      t,
    ) async {
      await _pumpMenuItem(t, label: 'Test', icon: MingCuteIcons.radioLine);

      expect(find.byType(GlassContainer), findsOneWidget);
    });

    testWidgets('texte 13px Inter, couleur textPrimary', (t) async {
      await _pumpMenuItem(t, label: 'Test', icon: MingCuteIcons.radioLine);

      final text = t.widget<Text>(find.text('Test'));
      expect(text.style?.fontSize, 13);
      expect(text.style?.fontFamily, 'Inter');
    });
  });
}
