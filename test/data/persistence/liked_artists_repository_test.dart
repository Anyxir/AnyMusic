// Tests du dépôt artistes aimés (design refonte 2026-11-16) : persistance
// SharedPreferences JSON, watch réactif, JSON corrompu → liste vide.
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/persistence/liked_artists_repository.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SharedPreferencesLikedArtistsRepository', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('ajout puis list : ordre d insertion', () async {
      final repo = SharedPreferencesLikedArtistsRepository();
      await repo.add(const LikedArtist(id: 'a1', name: 'Artist 1'));
      await repo.add(const LikedArtist(id: 'a2', name: 'Artist 2'));
      final result = await repo.list();
      expect(result, isA<Ok<List<LikedArtist>, Failure>>());
      final list = (result as Ok<List<LikedArtist>, Failure>).value;
      expect(list.length, 2);
      expect(list[0].id, 'a1');
      expect(list[1].id, 'a2');
    });

    test('add idempotent : deux memes id = une seule entree (nom mis a jour)', () async {
      final repo = SharedPreferencesLikedArtistsRepository();
      await repo.add(const LikedArtist(id: 'a1', name: 'Artist 1'));
      await repo.add(const LikedArtist(id: 'a1', name: 'Artist 1 Updated'));
      final result = await repo.list();
      final list = (result as Ok<List<LikedArtist>, Failure>).value;
      expect(list.length, 1);
      expect(list[0].name, 'Artist 1 Updated');
    });

    test('remove supprime ; retirer un id absent ne plante pas', () async {
      final repo = SharedPreferencesLikedArtistsRepository();
      await repo.add(const LikedArtist(id: 'a1', name: 'Artist 1'));
      await repo.remove('a1');
      final list = (await repo.list() as Ok<List<LikedArtist>, Failure>).value;
      expect(list, isEmpty);
      // id absent
      await repo.remove('unknown');
      expect((await repo.list() as Ok<List<LikedArtist>, Failure>).value, isEmpty);
    });

    test('watch : emission a chaque mutation', () async {
      final repo = SharedPreferencesLikedArtistsRepository();
      await repo.list(); // pré-charge
      final emitted = <List<LikedArtist>>[];
      final sub = repo.watch().listen(emitted.add);
      await Future<void>.delayed(Duration.zero);
      await repo.add(const LikedArtist(id: 'a1', name: 'Artist 1'));
      await Future<void>.delayed(Duration.zero);
      expect(emitted.last.length, 1);
      await repo.add(const LikedArtist(id: 'a2', name: 'Artist 2'));
      await Future<void>.delayed(Duration.zero);
      expect(emitted.last.length, 2);
      await sub.cancel();
    });

    test('JSON corrompu sous la cle → liste vide, aucune exception', () async {
      SharedPreferences.setMockInitialValues({
        kLikedArtistsPrefKey: '{pas du json}',
      });
      final repo = SharedPreferencesLikedArtistsRepository();
      final result = await repo.list();
      final list = (result as Ok<List<LikedArtist>, Failure>).value;
      expect(list, isEmpty);
    });

    test('persistance survive reload : nouvel instance relit les donnees', () async {
      final repo1 = SharedPreferencesLikedArtistsRepository();
      await repo1.add(const LikedArtist(id: 'a1', name: 'Artist 1'));
      // Nouvelle instance = lecture depuis SharedPreferences
      final repo2 = SharedPreferencesLikedArtistsRepository();
      final list = (await repo2.list() as Ok<List<LikedArtist>, Failure>).value;
      expect(list.length, 1);
      expect(list[0].id, 'a1');
    });
  });
}