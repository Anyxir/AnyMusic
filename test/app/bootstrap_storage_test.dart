// Tests du bootstrap du stockage privé (fix revue T10, doc honnête de
// `main.dart`) : `productionStorageDirectory()` n'a AUCUN repli — un hôte
// sans implémentation `path_provider` (canal natif manquant) est remonté
// **typé** `StorageInitializationException`, jamais une
// `MissingPluginException` brute muette.
//
// Aucun montage d'app complète ici : la fonction est purement de bootstrap,
// l'échec attendu est le seul comportement franchissant la frontière. La
// plateforme de test n'ayant pas de canal natif pour `path_provider`, le
// vrai plugin répond `MissingPluginException` — exactement l'entrée visée
// (le test red si quelqu'un remet un repli « test/localappdata » qui
// avalerait l'échec).
import 'package:anymusic/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Le harnais n'a pas de canal natif ; avec le binding initialisé, la
  // méthode du plugin remonte MissingPluginException — exactement l'entrée
  // visée par le contrat. Le test red si quelqu'un remet un repli « hôte de
  // test » qui avalerait l'échec.
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'productionStorageDirectory sans plugin : échec TYPÉ, jamais un repli',
    () async {
      // Sur l'hôte de test, `getApplicationSupportDirectory` remonte
      // MissingPluginException (aucun canal natif) : le contrat exige la
      // traduction en StorageInitializationException.
      Object? raised;
      await Future<void>(() async {
        try {
          await productionStorageDirectory();
        } catch (error) {
          raised = error;
        }
      });

      expect(
        raised,
        isA<StorageInitializationException>(),
        reason: 'l’échec de stockage est remonté typé, avec message lisible',
      );
      // Message lisible : la cause originale est conservée DANS l'exception
      // (rapport de crash complet), jamais un toString vide.
      final storage = raised! as StorageInitializationException;
      expect(
        storage.cause,
        isA<Exception>(),
        reason: 'cause originale conservée',
      );
      expect(
        storage.toString(),
        contains('AnyMusic ne peut pas démarrer sans son stockage privé'),
      );
    },
  );
}
