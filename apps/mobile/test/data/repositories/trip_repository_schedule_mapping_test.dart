import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('ScheduleItem JSON boundary', () {
    test('keeps the legacy constructor valid without schedule context', () {
      const schedule = ScheduleItem(
        id: 'schedule-1',
        tripId: 'trip-1',
        title: '기존 일정',
        description: '',
        startAt: '2026-11-01T05:30:00Z',
        endAt: '2026-11-01T06:45:00Z',
        sortOrder: 1,
        createdBy: 'member-1',
        status: 'confirmed',
      );

      expect(schedule.startAt, '2026-11-01T05:30:00Z');
      expect(schedule.stopId, isNull);
    });

    test('accepts an undated schedule and absent optional context', () {
      final schedule = ScheduleItem.fromJson({
        ..._modelJson,
        'startAt': null,
        'endAt': null,
      });

      expect(schedule.startAt, isNull);
      expect(schedule.endAt, isNull);
      expect(schedule.stopId, isNull);
      expect(schedule.departureStopId, isNull);
      expect(schedule.arrivalStopId, isNull);
      expect(schedule.localStartDate, isNull);
      expect(schedule.localStartTime, isNull);
      expect(schedule.timezone, isNull);
      expect(schedule.localEndDate, isNull);
      expect(schedule.localEndTime, isNull);
      expect(schedule.endTimezone, isNull);
    });

    test('preserves legacy instant strings and schedule context strings', () {
      final schedule = ScheduleItem.fromJson({
        ..._modelJson,
        'startAt': '2026-11-01T05:30:00Z',
        'endAt': '2026-11-01T06:45:00Z',
        'stopId': 'stop-1',
        'departureStopId': 'stop-1',
        'arrivalStopId': 'stop-2',
        'localStartDate': '2026-11-01',
        'localStartTime': '14:30:00',
        'timezone': 'Asia/Seoul',
        'localEndDate': '2026-11-01',
        'localEndTime': '15:45:00',
        'endTimezone': 'Asia/Tokyo',
      });

      expect(schedule.startAt, '2026-11-01T05:30:00Z');
      expect(schedule.endAt, '2026-11-01T06:45:00Z');
      expect(schedule.stopId, 'stop-1');
      expect(schedule.departureStopId, 'stop-1');
      expect(schedule.arrivalStopId, 'stop-2');
      expect(schedule.localStartDate, '2026-11-01');
      expect(schedule.localStartTime, '14:30:00');
      expect(schedule.timezone, 'Asia/Seoul');
      expect(schedule.localEndDate, '2026-11-01');
      expect(schedule.localEndTime, '15:45:00');
      expect(schedule.endTimezone, 'Asia/Tokyo');
    });
  });

  test('fractional workspace order survives disk and same-day move', () async {
    const key = ViewerWorkspaceKey(userId: 'member-1', tripId: 'trip-1');
    final directory = await Directory.systemTemp.createTemp('moyeo-move-');
    LocalCacheHelper.debugSetCacheDirectoryProvider(() async => directory);
    addTearDown(() async {
      LocalCacheHelper.debugSetCacheDirectoryProvider(null);
      await directory.delete(recursive: true);
    });
    final transport = _ScheduleTransport(fractional: true);
    final client = SupabaseClient(
      'http://test.invalid',
      'test-key',
      accessToken: () async => 'test-token',
      httpClient: transport,
    );
    addTearDown(client.dispose);
    final repository = TripRepository(
      client: client,
      currentUserIdReader: () => key.userId,
    );
    final workspace = _successValue(
      await repository.getTripWorkspace(key.tripId, includePhotos: false),
    );
    expect(workspace.schedules.map((s) => s.sortOrder), [8.5, 8.6]);
    await LocalCacheHelper.saveWorkspaceCache(key, workspace);
    final cached = await LocalCacheHelper.readWorkspaceCache(key);
    expect(cached?.schedules, workspace.schedules);
    final items = [...?cached?.schedules]..sort(compareSchedules);
    expect(items.map((s) => s.id), ['z', 'a']);
    const day = '2026-11-01';
    final move = ScheduleMove(items.first, {day: items}, (day: day, position: 1));
    final saved = _successValue(
      await ItineraryRepository(client: client).moveSchedule(move),
    );
    expect(transport.command['p_expected_days'], {day: {'z': 8.5, 'a': 8.6}});
    expect(transport.command['p_ordered_days'], {day: ['a', 'z']});
    expect(saved['z']?.sortOrder, 2);
    expect(saved['a']?.sortOrder, 1);
  });

  test(
    'workspace maps undated schedule server fields without fallbacks',
    () async {
      final transport = _ScheduleTransport();
      final client = SupabaseClient(
        'http://test.invalid',
        'test-key',
        accessToken: () async => 'test-token',
        httpClient: transport,
      );
      addTearDown(client.dispose);
      final repository = TripRepository(
        client: client,
        currentUserIdReader: () => 'member-1',
      );

      final workspace = _successValue(
        await repository.getTripWorkspace('trip-1', includePhotos: false),
      );
      final schedule = workspace.schedules.single;

      expect(schedule.startAt, isNull);
      expect(schedule.endAt, isNull);
      expect(schedule.stopId, 'stop-1');
      expect(schedule.departureStopId, 'stop-1');
      expect(schedule.arrivalStopId, 'stop-2');
      expect(schedule.localStartDate, '2026-11-01');
      expect(schedule.localStartTime, '14:30:00');
      expect(schedule.timezone, 'Asia/Seoul');
      expect(schedule.localEndDate, '2026-11-01');
      expect(schedule.localEndTime, '15:45:00');
      expect(schedule.endTimezone, 'Asia/Tokyo');
    },
  );
}

const _modelJson = <String, dynamic>{
  'id': 'schedule-1',
  'tripId': 'trip-1',
  'placeId': null,
  'title': '이동',
  'description': '',
  'sortOrder': 1,
  'createdBy': 'member-1',
  'status': 'confirmed',
};

T _successValue<T>(Result<T, Exception> result) {
  late final T value;
  result.when(
    success: (data) => value = data,
    failure: (error) => fail('expected success: $error'),
  );
  return value;
}

class _ScheduleTransport extends http.BaseClient {
  _ScheduleTransport({this.fractional = false});
  final bool fractional;
  late final Map<String, dynamic> command;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final payload = await request.finalize().bytesToString();
    final table = request.url.pathSegments.last;
    if (table == 'move_trip_schedule') command = jsonDecode(payload);
    final body = switch (table) {
      'move_trip_schedule' => [
        for (final entry in [('a', 1), ('z', 2)])
          {
            'id': entry.$1, 'trip_id': 'trip-1', 'sort_order': entry.$2,
            'local_start_date': '2026-11-01', 'local_end_date': null,
            'start_at': null, 'end_at': null,
          },
      ],
      'trips' => {
        'id': 'trip-1',
        'title': 'trip',
        'start_date': '2026-11-01',
        'end_date': '2026-11-02',
        'description': '',
        'base_currency': 'KRW',
      },
      'trip_members' => [
        {'user_id': 'member-1', 'role': 'owner', 'status': 'accepted'},
      ],
      'list_trip_member_displays' => [
        {'id': 'member-1', 'name': '멤버', 'avatar_url': null},
      ],
      'schedules' when fractional => [
        for (final entry in [('z', 8.5), ('a', 8.6)])
          {
            'id': entry.$1,
            'trip_id': 'trip-1',
            'title': '종일',
            'sort_order': entry.$2,
            'created_by': 'member-1',
            'status': 'confirmed',
            'local_start_date': '2026-11-01',
            'timezone': 'Asia/Seoul',
          },
      ],
      'schedules' => [
        {
          'id': 'schedule-1',
          'trip_id': 'trip-1',
          'place_id': null,
          'title': '이동',
          'description': '',
          'start_at': null,
          'end_at': null,
          'sort_order': 1,
          'created_by': 'member-1',
          'status': 'confirmed',
          'stop_id': 'stop-1',
          'departure_stop_id': 'stop-1',
          'arrival_stop_id': 'stop-2',
          'local_start_date': '2026-11-01',
          'local_start_time': '14:30:00',
          'timezone': 'Asia/Seoul',
          'local_end_date': '2026-11-01',
          'local_end_time': '15:45:00',
          'end_timezone': 'Asia/Tokyo',
        },
      ],
      _ => <Object>[],
    };
    final response = http.Response(
      jsonEncode(body),
      200,
      headers: const {'content-type': 'application/json'},
    );
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}
