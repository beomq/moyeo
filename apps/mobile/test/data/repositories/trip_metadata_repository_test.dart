import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _saved = {
  'id': 'trip-1',
  'affected_rows': 1,
  'title': '도쿄 여행',
  'start_date': '2026-12-18',
  'end_date': '2026-12-22',
  'description': '{"treasurerId":"user-2","customNote":"keep"}',
  'base_currency': 'CHF',
  'updated_at': '2026-12-18T00:00:00+00:00',
};

void main() {
  test('여행 정보 저장 중 연결이 끊겨도 결과 확인 실패를 돌려준다', () async {
    final fixture = _fixture();
    addTearDown(fixture.client.dispose);
    fixture.transport.disconnect = true;
    final result = await fixture.repository.patchTripMetadata(
      tripId: 'trip-1',
      patch: const TripDetailsPatch(
        title: '도쿄', startDate: '2026-12-18', endDate: '2026-12-22',
        cover: KeepTripCover(),
      ),
    );
    result.when(
      success: (_) => fail('응답 없는 저장'),
      failure: (error) => expect(error, isA<TripSaveUnconfirmed>()),
    );
    expect(fixture.transport.rpcBodies, hasLength(1));
  });

  test('treasurer assignment sends only the treasurer key', () async {
    final fixture = _fixture();
    addTearDown(fixture.client.dispose);

    final result = await fixture.repository.patchTripMetadata(
      tripId: 'trip-1',
      patch: const TripTreasurerPatch('user-2'),
    );

    expect(result, isA<Success<void, Exception>>());
    expect(fixture.transport.rpcBodies, [
      {
        'p_trip_id': 'trip-1',
        'p_patch': {'treasurer_id': 'user-2'},
      },
    ]);
  });

  test(
    'details edit keeps cover, currency and destinations out of the patch',
    () async {
      final fixture = _fixture();
      addTearDown(fixture.client.dispose);

      final result = await fixture.repository.patchTripMetadata(
        tripId: 'trip-1',
        patch: const TripDetailsPatch(
          title: '도쿄 여행',
          startDate: '2026-12-18',
          endDate: '2026-12-22',
          cover: KeepTripCover(),
        ),
      );

      expect(result, isA<Success<void, Exception>>());
      expect(fixture.transport.rpcBodies.single['p_patch'], {
        'title': '도쿄 여행',
        'start_date': '2026-12-18',
        'end_date': '2026-12-22',
      });
    },
  );

  test('removing the cover sends an explicit null cover path', () async {
    final fixture = _fixture();
    addTearDown(fixture.client.dispose);

    final result = await fixture.repository.patchTripMetadata(
      tripId: 'trip-1',
      patch: const TripDetailsPatch(
        title: '도쿄 여행',
        startDate: '2026-12-18',
        endDate: '2026-12-22',
        cover: RemoveTripCover(),
      ),
    );

    expect(result, isA<Success<void, Exception>>());
    final patch = fixture.transport.rpcBodies.single['p_patch'] as Map;
    expect(patch.containsKey('cover_image_path'), isTrue);
    expect(patch['cover_image_path'], isNull);
  });

  final invalidResponses = {
    'null': 'null',
    'empty body': '',
    'broken JSON': '{"id":',
    'scalar': 'true',
    'array': jsonEncode([_saved]),
    'missing id': '{"affected_rows":1}',
    'null id': '{"id":null,"affected_rows":1}',
    'numeric id': '{"id":1,"affected_rows":1}',
    'wrong trip': '{"id":"other","affected_rows":1}',
    'missing count': '{"id":"trip-1"}',
    'null count': '{"id":"trip-1","affected_rows":null}',
    'zero rows': '{"id":"trip-1","affected_rows":0}',
    'negative count': '{"id":"trip-1","affected_rows":-1}',
    'multiple rows': '{"id":"trip-1","affected_rows":2}',
    'string count': '{"id":"trip-1","affected_rows":"1"}',
    'boolean count': '{"id":"trip-1","affected_rows":true}',
    'double count': '{"id":"trip-1","affected_rows":1.0}',
  };
  for (final entry in invalidResponses.entries) {
    test('200 with ${entry.key} does not acknowledge a patch', () async {
      final fixture = _fixture();
      addTearDown(fixture.client.dispose);
      fixture.transport.body = entry.value;

      final result = await fixture.repository.patchTripMetadata(
        tripId: 'trip-1',
        patch: const TripTreasurerPatch('user-2'),
      );

      result.when(
        success: (_) => fail('invalid acknowledgement accepted'),
        failure: (error) {
          expect(error.toString(), 'Exception: 여행 정보 저장 결과를 확인할 수 없어요.');
        },
      );
      expect(fixture.transport.rpcBodies, hasLength(1));
    });
  }

  test('a previous trip acknowledgement cannot satisfy a new edit', () async {
    final fixture = _fixture();
    addTearDown(fixture.client.dispose);
    Future<Result<void, Exception>> save(String id) =>
        fixture.repository.patchTripMetadata(
          tripId: id,
          patch: const TripTreasurerPatch('user-2'),
        );

    expect(await save('trip-1'), isA<Success<void, Exception>>());
    expect(await save('trip-2'), isA<Failure<void, Exception>>());
    fixture.transport.body = jsonEncode({..._saved, 'id': 'trip-2'});
    expect(await save('trip-2'), isA<Success<void, Exception>>());
    expect(fixture.transport.rpcBodies.map((body) => body['p_trip_id']), [
      'trip-1',
      'trip-2',
      'trip-2',
    ]);
  });

  test('a server rejection is reported as a failure', () async {
    final fixture = _fixture(
      status: 403,
      response: {'code': '42501', 'message': 'trip_metadata_forbidden'},
    );
    addTearDown(fixture.client.dispose);

    final result = await fixture.repository.patchTripMetadata(
      tripId: 'trip-1',
      patch: const TripTreasurerPatch('user-2'),
    );

    result.when(
      success: (_) => fail('a rejected patch must not report success'),
      failure:
          (error) =>
              expect(error.toString(), contains('여행장만 여행 정보와 총무를 바꿀 수 있어요')),
    );
  });
}

_Fixture _fixture({int status = 200, Object response = _saved}) {
  final transport = _RecordingRpcClient(status, jsonEncode(response));
  final client = SupabaseClient(
    'http://test.invalid',
    'test-key',
    accessToken: () async => 'test-token',
    httpClient: transport,
  );
  return _Fixture(client, transport, TripMetadataRepository(client: client));
}

class _Fixture {
  const _Fixture(this.client, this.transport, this.repository);

  final SupabaseClient client;
  final _RecordingRpcClient transport;
  final TripMetadataRepository repository;
}

class _RecordingRpcClient extends http.BaseClient {
  _RecordingRpcClient(this.status, this.body);

  final int status;
  String body;
  bool disconnect = false;
  final List<Map<String, Object?>> rpcBodies = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final requestBody = await request.finalize().bytesToString();
    if (request.url.path.endsWith('/rpc/patch_trip_metadata')) {
      rpcBodies.add(jsonDecode(requestBody) as Map<String, Object?>);
      if (disconnect) throw http.ClientException('offline');
    }
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }
}
