// Garde-source du pont média système (vague 2026-10-23) : la discipline des
// imports qui tient la couche propre —
//
// - `media_session_bridge.dart` (contrat + pont) est **pur** : ni
//   `flutter_media_session`, ni `media_kit` — vérifiable sans plateforme ;
// - `flutter_media_session_port.dart` est le **seul** fichier qui importe
//   `flutter_media_session` (même confinement que media_kit dans son
//   moteur) ;
// - le listener (couche feature) ne connaît que le contrat : il lit
//   `mediaSessionPortProvider`, jamais l'implémentation de production.
//
// Comme `media_kit_wiring_test`, cette garde lit le source : le Player
// natif et les canaux de la plateforme ne sont jamais instanciés en test.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _bridgePath = 'lib/features/player/media_session_bridge.dart';
const String _listenerPath = 'lib/features/player/media_session_listener.dart';
const String _portPath = 'lib/data/media/flutter_media_session_port.dart';

/// Fichiers de lib/ qui ont le droit d'importer `flutter_media_session`.
const List<String> _mediaSessionAllowedFiles = [_portPath];

void main() {
  test('le contrat et le pont restent purs : ni flutter_media_session, ni '
      'media_kit', () {
    final bridge = _importsOf(_bridgePath);

    expect(
      bridge,
      isNot(contains('flutter_media_session')),
      reason:
          'le pont est un contrat pur : la traduction vers les canaux '
          'vit dans le port de production uniquement',
    );
    expect(
      bridge,
      isNot(contains('media_kit')),
      reason: 'media_kit reste confiné dans media_kit_playback_engine.dart',
    );
  });

  test(
    'le port de production est le seul à importer flutter_media_session',
    () {
      final port = File(_portPath).readAsStringSync();

      expect(
        port,
        contains(
          "import 'package:flutter_media_session/flutter_media_session.dart'",
        ),
        reason: 'le port de production traduit bien vers flutter_media_session',
      );
      expect(
        port,
        contains('implements MediaSessionPort'),
        reason: 'le port implémente bien le contrat pur du pont',
      );

      // Aucun autre fichier de lib/ n'importe le package.
      final offenders = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll('\\', '/');
        if (_mediaSessionAllowedFiles.contains(path)) continue;
        if (entity.readAsStringSync().contains(
          'package:flutter_media_session',
        )) {
          offenders.add(path);
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            'flutter_media_session doit rester confiné dans le port de '
            'production (confinement identique à media_kit)',
      );
    },
  );

  test('le listener ne connaît que le contrat : il lit le provider '
      'surchargé, jamais l\'implémentation de production', () {
    final listener = File(_listenerPath).readAsStringSync();

    expect(
      _importsOf(_listenerPath),
      isNot(contains('flutter_media_session')),
      reason:
          'la feature ne dépend que du contrat MediaSessionPort — '
          "l'implémentation est injectée à la composition (main.dart)",
    );
    expect(
      listener,
      contains('mediaSessionPortProvider'),
      reason: 'le listener lit bien le port par le provider surchargeable',
    );
  });
}

/// Uniquement les lignes `import`/`export` du fichier — la prose des
/// doc-comments peut citer un package sans le dépendre réellement.
String _importsOf(String path) =>
    File(path)
        .readAsStringSync()
        .split('\n')
        .where((line) => line.trimLeft().startsWith('import '))
        .join('\n');
