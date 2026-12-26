import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/trip_pictures.dart';

/// What is on the device is checked as files in the tripPictures folder, not
/// as cache records.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  var run = 0;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pictures');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => root.path,
        );
  });
  tearDown(() => root.delete(recursive: true));

  JsonCacheInfoRepository recordsFor(String name) {
    final records = JsonCacheInfoRepository(databaseName: name);
    addTearDown(() async {
      // Restarts and trip lookups can open the same repository more than once.
      // Only the last close cancels the timer and awaits the JSON write.
      await records.openCompleter?.future;
      while (records.openConnections > 0) {
        await records.close();
      }
    });
    return records;
  }

  int files() {
    final folder = Directory('${root.path}/tripPictures');
    return folder.existsSync()
        ? folder
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => !file.path.endsWith('.owner'))
            .length
        : 0;
  }

  PictureLinks links([Future<void>? gate]) => PictureLinks((paths, life) async {
    await gate;
    return {for (final p in paths) p: 'https://files.invalid/$p?token=1'};
  });

  TripPictures pictures(PictureLinks held, {Future<void>? download}) {
    run++;
    return TripPictures.over(
      held,
      records: recordsFor('records$run'),
      client: MockClient((request) async {
        await download;
        return http.Response.bytes(Uint8List(64), 200);
      }),
    );
  }

  Future<void> receive(TripPictures held, String path) =>
      held.cache.getSingleFile(path, key: TripPictures.cacheKey(path));

  Future<TripPictures> signedIn() async {
    final held = pictures(links());
    await held.accountIs('a');
    for (final path in [
      'trips/kept/photos/a.jpg',
      'trips/gone/photos/b.jpg',
      'shopping/gone/i/c.jpg',
      'avatars/a/d.jpg',
    ]) {
      await receive(held, path);
    }
    // Records are written after the file is handed out.
    await pumpEventQueue();
    expect(files(), 4);
    return held;
  }

  for (final (name, next) in [
    ('signing out', null),
    ('another account', 'b'),
  ]) {
    test('$name leaves no file', () async {
      final held = await signedIn();
      await held.accountIs(next);
      expect(files(), 0);
    });
  }

  test('leaving a trip removes that trip\'s files', () async {
    final held = await signedIn();
    await held.dropTrip('gone');
    expect(files(), 2);
  });

  for (final (name, during) in <(String, Future<void> Function(TripPictures))>[
    ('signing out', (held) => held.accountIs(null)),
    ('leaving the trip', (held) => held.dropTrip('t')),
  ]) {
    test('a download that ends after $name is not kept', () async {
      final download = Completer<void>();
      final held = pictures(links(), download: download.future);
      await held.accountIs('a');
      final asked = receive(
        held,
        'trips/t/photos/a.jpg',
      ).then((_) {}, onError: (_) {});
      await Future<void>.delayed(const Duration(milliseconds: 100));

      await during(held);
      download.complete();
      await asked;
      await pumpEventQueue();

      expect(files(), 0);
    });
  }

  test('a link asked for before signing out is not handed out', () async {
    final signing = Completer<void>();
    final held = links(signing.future);
    final link = held.link('trips/t/a');
    final refused = expectLater(link, throwsStateError);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    held.clear();
    signing.complete();

    await refused;
  });

  test('the refused answer is read to its end before asking again', () async {
    var drained = false;
    var calls = 0;
    final service = SignedFileService(
      links(),
      client: MockClient.streaming((request, body) async {
        calls++;
        if (calls > 1) return http.StreamedResponse(const Stream.empty(), 200);
        final refused = StreamController<List<int>>(
          onListen: () => drained = true,
        );
        unawaited(refused.close());
        return http.StreamedResponse(refused.stream, 400);
      }),
    );

    await service.get('trips/t/a');

    expect(calls, 2);
    expect(drained, isTrue);
  });

  Future<FileInfo> shown(TripPictures held, String path) async =>
      await held.cache
              .getFileStream(path, key: TripPictures.cacheKey(path))
              .firstWhere((r) => r is FileInfo)
          as FileInfo;

  test('a download that breaks off leaves no half file', () async {
    final held = TripPictures.over(
      links(),
      records: recordsFor('broken'),
      client: MockClient.streaming((request, body) async {
        Stream<List<int>> half() async* {
          yield Uint8List(16);
          throw http.ClientException('cut');
        }

        return http.StreamedResponse(half(), 200);
      }),
    );
    await held.accountIs('a');

    await receive(held, 'trips/t/photos/a.jpg').then((_) {}, onError: (_) {});
    await pumpEventQueue();

    expect(files(), 0);
  });

  test('a picture read from disk is also dropped by a later removal', () async {
    final records = recordsFor('restart');
    final first = TripPictures.over(
      links(),
      records: records,
      client: MockClient((r) async => http.Response.bytes(Uint8List(64), 200)),
    );
    await first.accountIs('a');
    await shown(first, 'trips/t/photos/a.jpg');
    await pumpEventQueue();

    // The next start of the app: nothing was downloaded in this process, and
    // a resized copy may still be written from the file that is here.
    final held = links();
    final again = TripPictures.over(
      held,
      records: records,
      client: MockClient((r) async => fail('the file is here')),
    );
    await shown(again, 'trips/t/photos/a.jpg');
    held.clear();

    expect(held.stale('trips/t/photos/a.jpg'), isTrue);
  });

  test('the next account keeps a download it joined', () async {
    final download = Completer<void>();
    final held = pictures(links(), download: download.future);
    await held.accountIs('a');
    final first = shown(
      held,
      'trips/t/photos/a.jpg',
    ).then((_) {}, onError: (_) {});
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await held.accountIs(null);
    await held.accountIs('b');
    final second = shown(held, 'trips/t/photos/a.jpg');
    await Future<void>.delayed(const Duration(milliseconds: 100));

    download.complete();
    final received = await second;
    await first;
    await pumpEventQueue();

    expect(await received.file.exists(), isTrue);
    expect(files(), 1);
  });

  test('downloads wait until the last account\'s pictures are gone', () async {
    final emptying = Completer<void>();
    final held = links();
    final subject = TripPictures(
      links: held,
      cache: _Slow(emptying.future),
      keys: () async => [],
      owner: PictureOwner.memory('a'),
    );
    await subject.accountIs('a');
    final removal = subject.accountIs(null);
    var fetched = 0;
    final service = SignedFileService(
      held,
      client: MockClient((request) async {
        fetched++;
        return http.Response('x', 200);
      }),
    );

    final next = service.get('trips/t/photos/a.jpg');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(fetched, 0);

    emptying.complete();
    await removal;
    await next;
    expect(fetched, 1);
  });

  // A switch from a to b that the app did not live to finish: a's files are
  // there and the folder still says a.
  for (final (name, next, kept) in [
    ('another account', 'b', 0),
    ('the same account', 'a', 2),
    ('nobody signed in', null, 0),
  ]) {
    test('a start after a broken switch, as $name', () async {
      final records = recordsFor('left-$name');
      TripPictures start() => TripPictures.over(
        links(),
        records: records,
        client: MockClient(
          (r) async => http.Response.bytes(Uint8List(64), 200),
        ),
      );
      final before = start();
      await before.accountIs('a');
      await receive(before, 'trips/t/photos/a.jpg');
      await receive(before, 'avatars/a/d.jpg');
      await pumpEventQueue();
      expect(files(), 2);

      await start().accountIs(next);

      expect(files(), kept);
    });
  }

  test('the cache of the version before is emptied once', () async {
    final folder = Directory('${root.path}/libCachedImageData');
    int left() =>
        folder.existsSync()
            ? folder.listSync(recursive: true).whereType<File>().length
            : 0;
    Future<void> leftBehind() async {
      for (final name in ['a.jpg', 'b.jpg']) {
        await File('${folder.path}/$name').create(recursive: true);
      }
    }

    await leftBehind();
    await pictures(links()).accountIs('a');
    expect(left(), 0);

    // Later starts leave what the app keeps there for outside addresses.
    await leftBehind();
    await pictures(links()).accountIs('a');
    expect(left(), 2);
  });

  // The app quit with a's pictures on the device, and the mark is damaged.
  for (final (name, mark) in <(String, List<int>)>[
    ('cannot be read', [0xFF, 0xFE, 0xFD]),
    ('was left empty by a full disk', []),
  ]) {
    for (final next in ['b', null]) {
      test('a mark that $name empties the folder for $next', () async {
        final records = recordsFor('mark-${mark.length}-$next');
        TripPictures start() => TripPictures.over(
          links(),
          records: records,
          client: MockClient(
            (r) async => http.Response.bytes(Uint8List(64), 200),
          ),
        );
        final before = start();
        await before.accountIs('a');
        await receive(before, 'trips/t/photos/a.jpg');
        await pumpEventQueue();
        await File('${root.path}/tripPictures/.owner').writeAsBytes(mark);

        await start().accountIs(next);

        expect(files(), 0);
      });
    }
  }

  test('emptied for nobody is a word, not an empty file', () async {
    await pictures(links()).accountIs(null);

    final mark = File('${root.path}/tripPictures/.owner');
    expect(await mark.readAsString(), isNotEmpty);
  });

  test(
    'a mark that cannot be written hides nothing and empties again',
    () async {
      String? held;
      var full = true;
      final cache = _Counting();
      TripPictures start() => TripPictures(
        links: links(),
        cache: cache,
        keys: () async => [],
        owner: PictureOwner(() async => held, (String? owner) async {
          if (owner != null && full) throw const FileSystemException('full');
          held = owner;
        }),
      );

      // Completes: downloads are not held back by the mark.
      await start().accountIs('a');
      full = false;
      await start().accountIs('a');

      expect(cache.emptied, 2);
      expect(held, 'a');
    },
  );
}

class _Slow implements BaseCacheManager {
  _Slow(this.until);

  final Future<void> until;

  @override
  Future<void> emptyCache() => until;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Counting implements BaseCacheManager {
  int emptied = 0;

  @override
  Future<void> emptyCache() async => emptied++;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
