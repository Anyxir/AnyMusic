import 'package:anymusic/domain/import/import_job.dart';
import 'package:anymusic/domain/import/import_source.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/track_match.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/import/import_controller.dart';
import 'package:anymusic/features/import/presentation/import_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

class _ReviewNotifier extends ImportNotifier {
  @override
  ImportJob? build() => ImportJob(
    status: ImportJobStatus.awaitingDecision,
    url: 'https://open.spotify.com/playlist/x',
    source: ImportSource.spotify,
    name: 'Punisher',
    matches: [
      for (var i = 0; i < 11; i++)
        TrackMatch(
          track: ImportedTrack(title: 'Titre $i', artists: const ['Artiste']),
          status: MatchStatus.pending,
          candidates: [
            MatchCandidate(
              song: Song(id: 's$i', title: 'Titre $i', artists: const ['A']),
              score: 60,
            ),
          ],
        ),
    ],
  );
}

Widget _host({List overrides = const []}) => ProviderScope(
  overrides: [...overrides],
  child: app(
    Builder(
      builder: (context) => TextButton(
        key: const Key('open-import'),
        onPressed: () => showImportSheet(context),
        child: const Text('Importer'),
      ),
    ),
  ),
);

void main() {
  testWidgets('la feuille d\'import s\'ouvre sans erreur', (tester) async {
    await tester.pumpWidget(_host());
    await tester.tap(find.byKey(const Key('open-import')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(TextField), findsWidgets);
  });

  testWidgets('la revue de 11 pistes tient dans la feuille', (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(
        overrides: [importControllerProvider.overrideWith(_ReviewNotifier.new)],
      ),
    );
    await tester.tap(find.byKey(const Key('open-import')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('import-review-confirm')), findsOneWidget);
  });
}
