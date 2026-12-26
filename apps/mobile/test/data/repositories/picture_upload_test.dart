import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/photo_pipeline.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A JPEG whose XMP block says where it was taken.
final _marked = Uint8List.fromList([
  0xFF,
  0xD8,
  0xFF,
  0xE1,
  ...[0, 'GPSLatitude=37.5'.length + 2],
  ...'GPSLatitude=37.5'.codeUnits,
  0xFF,
  0xDA,
  0,
  2,
  9,
  0xFF,
  0xD9,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<http.Request> sent;
  late TripRepository repository;

  setUp(() {
    sent = [];
    final client = SupabaseClient(
      'https://fixture.invalid',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        sent.add(request);
        final body =
            request.url.path.contains('/storage/')
                ? {'Key': 'trip-assets/x', 'Id': '1'}
                : {
                  'id': 'u',
                  'email': 'a@example.invalid',
                  'created_at': '2026-01-01T00:00:00Z',
                  'base_currency': 'KRW',
                };
        return http.Response(
          jsonEncode(body),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    repository = TripRepository(client: client, currentUserIdReader: () => 'u');
  });

  test('an upload does not carry the place the picture was taken', () async {
    final dir = await Directory.systemTemp.createTemp('picture');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/me.jpg').writeAsBytes(_marked);

    await repository.uploadAvatar(userId: 'u', file: file);

    final body = latin1.decode(sent.single.bodyBytes);
    expect(body, contains('\xFF\xD8'));
    expect(body, isNot(contains('GPSLatitude')));
  });

  test('a full address of our bucket is saved as its path', () async {
    await repository.updateProfile(
      userId: 'u',
      avatarUrl:
          'https://fixture.invalid/storage/v1/object/public/trip-assets/avatars/u/a.jpg',
    );

    final write = sent.singleWhere((r) => r.method == 'PATCH');
    expect(jsonDecode(write.body), {'avatar_url': 'avatars/u/a.jpg'});
  });

  test('the copy made for an upload is removed, also when it fails', () async {
    final dir = await Directory.systemTemp.createTemp('picture');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/me.jpg').writeAsBytes(_marked);
    late File copy;

    await expectLater(
      PhotoPipeline.uploadWithoutPlace<void>(file, (clean) async {
        copy = clean;
        throw StateError('refused');
      }),
      throwsStateError,
    );
    expect(copy.existsSync(), isFalse);
    expect(copy.parent.existsSync(), isFalse);

    await PhotoPipeline.uploadWithoutPlace(file, (clean) async => copy = clean);
    expect(copy.path, isNot(file.path));
    expect(copy.existsSync(), isFalse);
    expect(file.existsSync(), isTrue);
  });

  test('a picture that has to be encoded is named after its new form', () {
    for (final (name, encoded) in [
      ('a.gif', 'a.jpg'),
      ('a.bmp', 'a.jpg'),
      ('a.heif', 'a.heic'),
      ('a.JPG', 'a.JPG'),
      ('a.png', 'a.png'),
    ]) {
      expect(PhotoPipeline.compressTarget(name).name, encoded);
    }
  });

  test('a cover that cannot be cleaned is a failure, not a throw', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('flutter_image_compress'),
          (call) async => null,
        );
    final dir = await Directory.systemTemp.createTemp('picture');
    addTearDown(() => dir.delete(recursive: true));
    final file = await File('${dir.path}/broken.png').writeAsBytes([1, 2, 3]);
    final client = SupabaseClient(
      'https://fixture.invalid',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async => fail('nothing may be sent')),
    );
    addTearDown(client.dispose);

    final result = await TripMetadataRepository(
      client: client,
    ).patchTripMetadata(
      tripId: 't',
      patch: TripDetailsPatch(
        title: 'x',
        startDate: '2026-01-01',
        endDate: '2026-01-02',
        cover: ReplaceTripCover(file),
      ),
    );

    expect(result, isA<Failure<void, Exception>>());
  });
}
