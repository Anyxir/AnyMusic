import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

void main() {
  testWidgets('une pochette de taille infinie remplit sa cellule', (t) async {
    await t.pumpWidget(
      app(
        const Center(
          child: SizedBox(
            width: 80,
            height: 80,
            child: SongCover(
              url: 'https://x.test/c.jpg',
              size: double.infinity,
            ),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byType(ClipRRect).first), const Size(80, 80));
  });
}
