// Les paroles suivent la ligne chantée dans leur propre liste, sans jamais
// faire défiler la page qui les contient (panneau « À l'écoute »).
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

void main() {
  shellTest('suivre une ligne ne déplace pas la liste parente', (t) async {
    final parent = ScrollController();
    addTearDown(parent.dispose);
    await t.pumpWidget(
      appWithPlayer(
        Material(
          child: ListView(
            controller: parent,
            children: [
              const SizedBox(height: 400),
              SizedBox(
                height: 300,
                child: LyricsView(
                  fontSize: 24,
                  lyrics: SongLyrics(
                    synced: true,
                    lines: [
                      for (var i = 0; i < 20; i++)
                        LyricLine(
                          start: Duration(seconds: i * 5),
                          text: 'Ligne $i',
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 600),
            ],
          ),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(LyricsView), findsOneWidget);
    expect(parent.offset, 0);
  });
}
