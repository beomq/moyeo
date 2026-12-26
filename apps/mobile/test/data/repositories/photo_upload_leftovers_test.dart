import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;
  late Directory picked;
  late File original;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('temp');
    picked = await Directory.systemTemp.createTemp('picked');
    original = await File(
      '${picked.path}/me.jpg',
    ).writeAsBytes([0xFF, 0xD8, 0xFF, 0xDA, 0, 2, 9, 0xFF, 0xD9]);
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => temp.path,
    );
  });
  tearDown(() async {
    await temp.delete(recursive: true);
    await picked.delete(recursive: true);
  });

  /// [works] copies are written; the next one cannot be made.
  Future<TripRepository> repository({
    required bool storageWorks,
    int works = 2,
  }) async {
    var made = 0;
    final client = SupabaseClient(
      'https://fixture.invalid',
      'key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final storage = request.url.path.contains('/storage/');
        final body =
            storage
                ? (storageWorks
                    ? {'Key': 'trip-assets/x', 'Id': '1'}
                    : {'message': 'refused', 'statusCode': '400'})
                : {
                  'id': 'p',
                  'trip_id': 't',
                  'original_url': 'trips/t/photos/p/original.jpg',
                  'compressed_url': 'trips/t/photos/p/compressed.webp',
                  'thumbnail_url': 'trips/t/photos/p/thumb.webp',
                  'uploaded_by': 'u',
                };
        return http.Response(
          jsonEncode(body),
          storage && !storageWorks ? 400 : 200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    final expires = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    String part(Map<String, Object> value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    await client.auth.recoverSession(
      jsonEncode({
        'access_token': '${part({'alg': 'none'})}.${part({'exp': expires})}.x',
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': expires,
        'refresh_token': 'r',
        'user': {
          'id': 'u',
          'aud': 'authenticated',
          'app_metadata': <String, Object>{},
          'user_metadata': <String, Object>{},
          'created_at': '2026-01-01T00:00:00Z',
        },
      }),
    );
    return TripRepository(
      client: client,
      currentUserIdReader: () => 'u',
      encodeWebp: (source, target, {required edge, required quality}) async {
        if (made++ >= works) return null;
        await File(target).writeAsBytes([1, 2, 3]);
        return target;
      },
    );
  }

  List<String> leftIn(Directory dir) => [
    for (final entry in dir.listSync(recursive: true)) entry.path,
  ];

  for (final storageWorks in [true, false]) {
    test('nothing made for an upload stays (stored: $storageWorks)', () async {
      final subject = await repository(storageWorks: storageWorks);

      final result = await subject.uploadPhoto(tripId: 't', file: original);

      expect(
        result,
        storageWorks
            ? isA<Success<Photo, Exception>>()
            : isA<Failure<Photo, Exception>>(),
      );
      expect(leftIn(temp), isEmpty);
      // What the user picked is theirs, and a second try reads it again.
      expect(leftIn(picked), [original.path]);
    });
  }

  test('a half made set of copies does not stay either', () async {
    final subject = await repository(storageWorks: true, works: 1);

    await expectLater(
      subject.uploadPhoto(tripId: 't', file: original),
      throwsException,
    );

    expect(leftIn(temp), isEmpty);
    expect(original.existsSync(), isTrue);
  });
}
