import 'package:moyeo/core/util/korean_schedule_time.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_models.dart' show ScheduleItem;
import 'package:supabase_flutter/supabase_flutter.dart';

export 'package:moyeo/data/models/global_schedule.dart';

part 'schedule_move.dart';

final class ItineraryRepository {
  ItineraryRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  Future<Result<List<GlobalSchedule>, Exception>> listSchedules(
    String tripId,
  ) => _capture(() async {
    final response = await _client
        .from('schedules')
        .select(
          '*,votes:schedule_votes('
          'id,trip_id,schedule_id,user_id,vote,created_at)',
        )
        .eq('trip_id', tripId)
        .order('sort_order', ascending: true)
        .order('id', ascending: true);
    return response.map(GlobalSchedule.fromJson).toList(growable: false);
  });

  /// Creates a schedule with a caller-assigned UUID in one INSERT.
  ///
  /// A duplicate UUID is treated as an idempotent retry only when the existing
  /// row has the exact same trip, owner, content, and context. No existing row
  /// is updated by this method.
  Future<Result<GlobalSchedule, Exception>> createSchedule({
    required String scheduleId,
    required String tripId,
    required String title,
    required String? description,
    required num sortOrder,
    required String status,
    required String? placeId,
    String? stopId,
    String? departureStopId,
    String? arrivalStopId,
    required String? localStartDate,
    required String? localStartTime,
    required String? timezone,
    required String? localEndDate,
    required String? localEndTime,
    required String? endTimezone,
  }) => _capture(() async {
    final userId = _currentUserIdFor(_client);
    final instants = _validateScheduleContext(
      stopId: stopId,
      departureStopId: departureStopId,
      arrivalStopId: arrivalStopId,
      localStartDate: localStartDate,
      localStartTime: localStartTime,
      timezone: timezone,
      localEndDate: localEndDate,
      localEndTime: localEndTime,
      endTimezone: endTimezone,
      status: status,
    );
    final payload = <String, Object?>{
      'id': scheduleId,
      'trip_id': tripId,
      'place_id': placeId,
      'title': title,
      'description': description,
      'start_at': instants.startAt,
      'end_at': instants.endAt,
      'sort_order': sortOrder,
      'created_by': userId,
      'status': status,
      'stop_id': stopId,
      'departure_stop_id': departureStopId,
      'arrival_stop_id': arrivalStopId,
      'local_start_date': localStartDate,
      'local_start_time': localStartTime,
      'timezone': timezone,
      'local_end_date': localEndDate,
      'local_end_time': localEndTime,
      'end_timezone': endTimezone,
    };

    try {
      final response =
          await _client.from('schedules').insert(payload).select().single();
      return GlobalSchedule.fromJson(response);
    } on PostgrestException catch (error) {
      if (error.code != '23505') rethrow;
      final response =
          await _client
              .from('schedules')
              .select()
              .eq('id', scheduleId)
              .single();
      final existing = GlobalSchedule.fromJson(response);
      if (!_matchesScheduleCreate(existing, payload)) {
        throw const FormatException(
          'schedule UUID belongs to a different payload',
        );
      }
      return existing;
    }
  });

  /// Creates a place tied to a confirmed destination/provider snapshot.
  /// A repeated [placeId] means an earlier answer was lost: the place is there.
  Future<Result<GlobalPlace, Exception>> createPlace({
    required String placeId,
    required String tripId,
    required String name,
    required String address,
    required double latitude,
    required double longitude,
    required String category,
    required String memo,
    required String? destinationId,
    required String provider,
    required String providerPlaceId,
  }) => _capture(() async {
    final userId = _currentUserIdFor(_client);
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw const FormatException('place requires real coordinates');
    }
    if ((destinationId != null && destinationId.isEmpty) ||
        provider.isEmpty ||
        providerPlaceId.isEmpty) {
      throw const FormatException('place identifiers must not be empty');
    }
    try {
      final response =
          await _client
              .from('places')
              .insert({
                'id': placeId,
                'trip_id': tripId,
                'name': name,
                'address': address,
                'lat': latitude,
                'lng': longitude,
                'category': category,
                'memo': memo,
                'created_by': userId,
                'destination_id': destinationId,
                'provider': provider,
                'provider_place_id': providerPlaceId,
              })
              .select()
              .single();
      return GlobalPlace.fromJson(response);
    } on PostgrestException catch (error) {
      if (error.code != '23505') rethrow;
      final response =
          await _client
              .from('places')
              .select()
              .eq('id', placeId)
              .eq('trip_id', tripId)
              .eq('created_by', userId)
              .single();
      return GlobalPlace.fromJson(response);
    }
  });

  /// Updates context on an existing schedule. It never inserts a schedule, so
  /// wishlist identity, memo, votes, and linked expenses remain untouched.
  Future<Result<GlobalSchedule, Exception>> saveScheduleContext({
    required String scheduleId,
    required String tripId,
    String? stopId,
    String? departureStopId,
    String? arrivalStopId,
    required String? localStartDate,
    required String? localStartTime,
    required String? timezone,
    required String? localEndDate,
    required String? localEndTime,
    required String? endTimezone,
    required String status,
  }) => _capture(() async {
    final instants = _validateScheduleContext(
      stopId: stopId,
      departureStopId: departureStopId,
      arrivalStopId: arrivalStopId,
      localStartDate: localStartDate,
      localStartTime: localStartTime,
      timezone: timezone,
      localEndDate: localEndDate,
      localEndTime: localEndTime,
      endTimezone: endTimezone,
      status: status,
    );

    final response = await _client.rpc(
      'upsert_schedule_context',
      params: {
        'p_schedule_id': scheduleId,
        'p_trip_id': tripId,
        'p_stop_id': stopId,
        'p_departure_stop_id': departureStopId,
        'p_arrival_stop_id': arrivalStopId,
        'p_local_start_date': localStartDate,
        'p_local_start_time': localStartTime,
        'p_timezone': timezone,
        'p_start_at': instants.startAt,
        'p_local_end_date': localEndDate,
        'p_local_end_time': localEndTime,
        'p_end_timezone': endTimezone,
        'p_end_at': instants.endAt,
        'p_status': status,
      },
    );
    final schedule = GlobalSchedule.fromJson(_map(response));
    if (schedule.id != scheduleId || schedule.tripId != tripId) {
      throw const FormatException(
        'upsert_schedule_context returned a different schedule',
      );
    }
    return schedule;
  });

  Future<Result<PersonalItineraryPreference?, Exception>>
  getMyPersonalItinerary(String tripId) => _capture(() async {
    final response =
        await _client
            .from('personal_itinerary_preferences')
            .select()
            .eq('trip_id', tripId)
            .maybeSingle();
    if (response == null) return null;
    return PersonalItineraryPreference.fromJson(response);
  });

  Future<Result<PersonalItineraryPreference, Exception>>
  setMyPersonalItinerary({
    required String tripId,
    required String? startDate,
    required String? endDate,
  }) => _capture(() async {
    final response = await _client.rpc(
      'set_my_personal_itinerary',
      params: {
        'p_trip_id': tripId,
        'p_start_date': startDate,
        'p_end_date': endDate,
      },
    );
    return PersonalItineraryPreference.fromJson(_map(response));
  });

  Future<Result<List<StopAttendance>, Exception>> listStopAttendance(
    String stopId,
  ) => _capture(() async {
    final response = await _client
        .from('stop_attendance')
        .select()
        .eq('stop_id', stopId)
        .order('user_id', ascending: true);
    return response.map(StopAttendance.fromJson).toList(growable: false);
  });

  Future<Result<StopAttendance, Exception>> setMyStopAttendance({
    required String stopId,
    required String status,
    required String? joinLocalDate,
    required String? joinLocalTime,
    required String? leaveLocalDate,
    required String? leaveLocalTime,
    required String? timezone,
  }) => _capture(() async {
    _validateAttendanceStatus(status);
    final joinAt = _attendanceInstant(
      localDate: joinLocalDate,
      localTime: joinLocalTime,
      timezone: timezone,
    );
    final leaveAt = _attendanceInstant(
      localDate: leaveLocalDate,
      localTime: leaveLocalTime,
      timezone: timezone,
    );
    if (joinAt != null &&
        leaveAt != null &&
        DateTime.parse(leaveAt).isBefore(DateTime.parse(joinAt))) {
      throw const FormatException('attendance leave precedes join');
    }
    if ((joinLocalDate != null || leaveLocalDate != null) && timezone == null) {
      throw const FormatException('attendance dates require a timezone');
    }
    if (joinLocalDate == null && leaveLocalDate == null && timezone != null) {
      throw const FormatException(
        'attendance without boundaries cannot have a timezone',
      );
    }

    final response = await _client.rpc(
      'set_my_stop_attendance',
      params: {
        'p_stop_id': stopId,
        'p_status': status,
        'p_join_local_date': joinLocalDate,
        'p_join_local_time': joinLocalTime,
        'p_leave_local_date': leaveLocalDate,
        'p_leave_local_time': leaveLocalTime,
        'p_timezone': timezone,
      },
    );
    return StopAttendance.fromJson(_map(response));
  });

  Future<Result<List<ScheduleAttendance>, Exception>> listScheduleAttendance(
    String scheduleId,
  ) => _capture(() async {
    final response = await _client
        .from('schedule_attendance')
        .select()
        .eq('schedule_id', scheduleId)
        .order('user_id', ascending: true);
    return response.map(ScheduleAttendance.fromJson).toList(growable: false);
  });

  Future<Result<ScheduleAttendance, Exception>> setMyScheduleAttendance({
    required String scheduleId,
    required String status,
  }) => _capture(() async {
    _validateAttendanceStatus(status);
    final response = await _client.rpc(
      'set_my_schedule_attendance',
      params: {'p_schedule_id': scheduleId, 'p_status': status},
    );
    return ScheduleAttendance.fromJson(_map(response));
  });

  Future<Result<List<GooglePlaceSearchResult>, Exception>> searchGooglePlaces({
    required String query,
    int maxResultCount = 5,
    String searchKind = 'place',
    required GoogleSearchContext context,
  }) => _capture(() async {
    final response = await _client.functions.invoke(
      'google-places',
      queryParameters: {'action': 'search'},
      body: {
        'query': query,
        'maxResultCount': maxResultCount,
        'searchKind': searchKind,
        'context': context.toJson(),
      },
      headers: const {'Content-Type': 'application/json'},
    );
    final body = _map(response.data);
    final results = body['results'];
    if (results is! List) {
      throw const FormatException('Google search results must be a list');
    }
    return results
        .map((item) => GooglePlaceSearchResult.fromJson(_map(item)))
        .toList(growable: false);
  });
}

String _currentUserIdFor(SupabaseClient client) {
  final userId = client.auth.currentUser?.id;
  if (userId == null) throw const FormatException('authentication required');
  return userId;
}

_ScheduleInstants _validateScheduleContext({
  required String? stopId,
  required String? departureStopId,
  required String? arrivalStopId,
  required String? localStartDate,
  required String? localStartTime,
  required String? timezone,
  required String? localEndDate,
  required String? localEndTime,
  required String? endTimezone,
  required String status,
}) {
  _validateScheduleStops(
    stopId: stopId,
    departureStopId: departureStopId,
    arrivalStopId: arrivalStopId,
  );
  if (status != 'confirmed' && status != 'wishlist') {
    throw const FormatException('invalid schedule status');
  }
  if (localEndDate != null && localStartDate == null) {
    throw const FormatException('a schedule end requires a start date');
  }
  final startAt = ZonedScheduleTime.toUtcIso8601(
    localDate: localStartDate,
    localTime: localStartTime,
    timezone: timezone,
  );
  final endAt = ZonedScheduleTime.toUtcIso8601(
    localDate: localEndDate,
    localTime: localEndTime,
    timezone: endTimezone,
  );
  if (startAt != null &&
      endAt != null &&
      DateTime.parse(endAt).isBefore(DateTime.parse(startAt))) {
    throw const FormatException('schedule end precedes schedule start');
  }
  return _ScheduleInstants(startAt, endAt);
}

bool _matchesScheduleCreate(
  GlobalSchedule existing,
  Map<String, Object?> payload,
) =>
    existing.id == payload['id'] &&
    existing.tripId == payload['trip_id'] &&
    existing.placeId == payload['place_id'] &&
    existing.title == payload['title'] &&
    existing.description == payload['description'] &&
    _sameInstant(existing.startAt, payload['start_at'] as String?) &&
    _sameInstant(existing.endAt, payload['end_at'] as String?) &&
    existing.sortOrder == payload['sort_order'] &&
    existing.createdBy == payload['created_by'] &&
    existing.status == payload['status'] &&
    existing.stopId == payload['stop_id'] &&
    existing.departureStopId == payload['departure_stop_id'] &&
    existing.arrivalStopId == payload['arrival_stop_id'] &&
    existing.localStartDate == payload['local_start_date'] &&
    existing.localStartTime == payload['local_start_time'] &&
    existing.timezone == payload['timezone'] &&
    existing.localEndDate == payload['local_end_date'] &&
    existing.localEndTime == payload['local_end_time'] &&
    existing.endTimezone == payload['end_timezone'];

bool _sameInstant(String? left, String? right) {
  if (left == null || right == null) return left == right;
  return DateTime.parse(left).isAtSameMomentAs(DateTime.parse(right));
}

final class _ScheduleInstants {
  const _ScheduleInstants(this.startAt, this.endAt);
  final String? startAt;
  final String? endAt;
}

String? _attendanceInstant({
  required String? localDate,
  required String? localTime,
  required String? timezone,
}) {
  if (localDate == null) {
    if (localTime != null) {
      throw const FormatException('attendance time requires a date');
    }
    return null;
  }
  return ZonedScheduleTime.toUtcIso8601(
    localDate: localDate,
    localTime: localTime,
    timezone: timezone,
  );
}

void _validateScheduleStops({
  required String? stopId,
  required String? departureStopId,
  required String? arrivalStopId,
}) {
  if (stopId != null && (departureStopId != null || arrivalStopId != null)) {
    throw const FormatException(
      'a schedule cannot be both a stop event and movement',
    );
  }
  if ((departureStopId == null) != (arrivalStopId == null)) {
    throw const FormatException('movement requires departure and arrival');
  }
  if (departureStopId != null && departureStopId == arrivalStopId) {
    throw const FormatException('movement stops must differ');
  }
}

void _validateAttendanceStatus(String status) {
  if (status != 'planned' && status != 'attending' && status != 'declined') {
    throw const FormatException('invalid attendance status');
  }
}

Future<Result<T, Exception>> _capture<T>(Future<T> Function() action) async {
  try {
    return Result.success(await action());
  } catch (error) {
    return Result.failure(
      error is Exception ? error : Exception(error.toString()),
    );
  }
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  throw const FormatException('backend response must be an object');
}
