import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/trip_pictures.dart';
import 'package:moyeo/presentation/common_widgets/app_network_image.dart';

class _Cache implements BaseCacheManager {
  final removed = <String>[];
  int emptied = 0;

  @override
  Future<void> removeFile(String key) async => removed.add(key);
  @override
  Future<void> emptyCache() async => emptied++;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DateTime now;
  late List<List<String>> asked;
  late PictureLinks links;

  setUp(() {
    now = DateTime(2026);
    asked = [];
    links = PictureLinks((paths, life) async {
      expect(life, const Duration(hours: 1));
      asked.add(paths);
      return {
        for (final p in paths)
          p: 'https://files.invalid/$p?token=${asked.length}',
      };
    }, now: () => now);
  });

  test('old full addresses are read as their path, others stay', () {
    const base = 'https://x.invalid/storage/v1/object';
    for (final kind in ['public', 'sign', 'authenticated']) {
      expect(
        tripPicturePath(
          '$base/$kind/trip-assets/trips/t/photos/a%20b.jpg?token=s',
        ),
        'trips/t/photos/a b.jpg',
      );
    }
    expect(tripPicturePath('avatars/u/a.jpg'), 'avatars/u/a.jpg');
    expect(tripPicturePath('https://lh3.googleusercontent.com/p'), isNull);
    expect(
      storedPicture('https://lh3.googleusercontent.com/p'),
      'https://lh3.googleusercontent.com/p',
    );
  });

  test('one screen asks once, and a link is renewed near its end', () async {
    await Future.wait([links.link('trips/t/a'), links.link('trips/t/b')]);
    expect(asked, [
      ['trips/t/a', 'trips/t/b'],
    ]);

    now = now.add(const Duration(minutes: 50));
    expect(await links.link('trips/t/a'), endsWith('token=1'));
    // Back after a while in the background: the hour is over.
    now = now.add(const Duration(minutes: 20));
    expect(await links.link('trips/t/a'), endsWith('token=2'));
  });

  for (final always in [false, true]) {
    test('a refused link is replaced once (refused again: $always)', () async {
      final fetched = <Uri>[];
      final service = SignedFileService(
        links,
        client: MockClient((request) async {
          fetched.add(request.url);
          return http.Response('x', always || fetched.length == 1 ? 400 : 200);
        }),
      );

      final response = await service.get('trips/t/a');

      expect(response.statusCode, always ? 400 : 200);
      expect(fetched.map((u) => u.queryParameters['token']), ['1', '2']);
      expect(response.validTill.difference(DateTime.now()).inDays, 29);
    });
  }

  test('a failed download does not name the link', () async {
    final service = SignedFileService(
      links,
      client: MockClient((r) async => throw http.ClientException('x', r.url)),
    );
    await expectLater(
      service.get('trips/t/a'),
      throwsA(predicate((e) => !'$e'.contains('token'))),
    );
  });

  TripPictures pictures(_Cache cache) => TripPictures(
    links: links,
    cache: cache,
    keys:
        () async => [
          'trip-assets/trips/kept/photos/a',
          'trip-assets/trips/gone/photos/b',
          'trip-assets/shopping/gone/item/c',
          'trip-assets/avatars/u/d',
        ],
  );

  test('leaving or being removed drops that trip\'s pictures only', () async {
    final cache = _Cache();
    await pictures(cache).keepOnlyTrips({'kept'});
    expect(cache.removed, [
      'trip-assets/trips/gone/photos/b',
      'trip-assets/shopping/gone/item/c',
    ]);

    cache.removed.clear();
    await pictures(cache).dropTrip('kept');
    expect(cache.removed, ['trip-assets/trips/kept/photos/a']);
  });

  test('signing out or another account empties the cache', () async {
    final cache = _Cache();
    final subject = pictures(cache);
    // A start that finds nobody signed in.
    await subject.accountIs(null);
    expect(cache.emptied, 1);
    await subject.accountIs('a');
    await subject.accountIs('a');
    expect(cache.emptied, 1);
    await subject.accountIs(null);
    expect(cache.emptied, 2);
    await subject.accountIs('b');
    await subject.accountIs('c');
    expect(cache.emptied, 3);
  });

  test('the cache key is bucket and path, whatever address was stored', () {
    final cache = _Cache();
    TripPictures.shared = pictures(cache);
    addTearDown(() => TripPictures.shared = null);
    for (final stored in [
      'trips/t/photos/a.jpg',
      'https://x.invalid/storage/v1/object/public/trip-assets/trips/t/photos/a.jpg',
    ]) {
      final provider = AppNetworkImage.providerFor(stored);
      expect(provider.cacheKey, 'trip-assets/trips/t/photos/a.jpg');
      expect(provider.url, 'trips/t/photos/a.jpg');
      expect(provider.cacheManager, same(cache));
    }
    expect(AppNetworkImage.providerFor('https://g.invalid/p').cacheKey, isNull);
  });
}
