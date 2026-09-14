import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
    'repository gateway serializes a new route stop with backend visit kind',
    () async {
      final transport = _RecordingClient();
      final client = SupabaseClient(
        'http://test.invalid',
        'test-key',
        accessToken: () async => 'test-token',
        httpClient: transport,
      );
      addTearDown(client.dispose);
      final gateway = RepositoryGlobalTripGateway(
        destinations: DestinationRepository(client: client),
        trips: TripRepository(client: client),
      );

      final result = await gateway.upsertStop(
        stopId: null,
        tripId: 'trip-1',
        destinationId: 'destination-1',
        position: 0,
        localStartDate: null,
        localEndDate: null,
        timezone: null,
      );

      result.when(
        success: (stop) => expect(stop.visitKind, 'visit'),
        failure: (error) => fail('expected gateway success: $error'),
      );
      final request = transport.request!;
      expect(request.url.path, '/rest/v1/rpc/upsert_trip_stop');
      expect(jsonDecode(transport.body), {
        'p_stop_id': null,
        'p_trip_id': 'trip-1',
        'p_destination_id': 'destination-1',
        'p_position': 0,
        'p_local_start_date': null,
        'p_local_end_date': null,
        'p_timezone': null,
        'p_visit_kind': 'visit',
      });
    },
  );

  test('repository gateway sends local dates and preserves timezone', () async {
    final transport = _RecordingClient();
    final client = SupabaseClient(
      'http://test.invalid',
      'test-key',
      accessToken: () async => 'test-token',
      httpClient: transport,
    );
    addTearDown(client.dispose);
    final gateway = RepositoryGlobalTripGateway(
      destinations: DestinationRepository(client: client),
      trips: TripRepository(client: client),
    );

    await gateway.upsertStop(
      stopId: null,
      tripId: 'trip-1',
      destinationId: 'destination-1',
      position: 1,
      localStartDate: '2026-06-03',
      localEndDate: '2026-06-07',
      timezone: 'Europe/Zurich',
    );

    expect(jsonDecode(transport.body), {
      'p_stop_id': null,
      'p_trip_id': 'trip-1',
      'p_destination_id': 'destination-1',
      'p_position': 1,
      'p_local_start_date': '2026-06-03',
      'p_local_end_date': '2026-06-07',
      'p_timezone': 'Europe/Zurich',
      'p_visit_kind': 'visit',
    });
  });
}

class _RecordingClient extends http.BaseClient {
  http.BaseRequest? request;
  String body = '';

  @override
  Future<http.StreamedResponse> send(http.BaseRequest incoming) async {
    request = incoming;
    body = await utf8.decoder.bind(incoming.finalize()).join();
    final response = jsonEncode({
      'id': 'stop-1',
      'trip_id': 'trip-1',
      'destination_id': 'destination-1',
      'position': 0,
      'local_start_date': null,
      'local_end_date': null,
      'timezone': null,
      'visit_kind': 'visit',
      'created_by': 'user-1',
      'created_at': '2026-09-12T12:34:56Z',
      'updated_at': '2026-09-12T12:34:56Z',
    });
    return http.StreamedResponse(
      Stream.value(utf8.encode(response)),
      200,
      headers: const {'content-type': 'application/json'},
      request: incoming,
    );
  }
}
