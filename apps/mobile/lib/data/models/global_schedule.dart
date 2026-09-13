import 'package:flutter/foundation.dart';

@immutable
final class GlobalSchedule {
  const GlobalSchedule({
    required this.id,
    required this.tripId,
    required this.placeId,
    required this.title,
    required this.description,
    required this.startAt,
    required this.endAt,
    required this.sortOrder,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    required this.status,
    required this.stopId,
    required this.departureStopId,
    required this.arrivalStopId,
    required this.localStartDate,
    required this.localStartTime,
    required this.timezone,
    required this.localEndDate,
    required this.localEndTime,
    required this.endTimezone,
    required this.votes,
  });

  factory GlobalSchedule.fromJson(Map<String, dynamic> json) => GlobalSchedule(
    id: _requiredString(json, 'id'),
    tripId: _requiredString(json, 'trip_id'),
    placeId: _nullableString(json, 'place_id'),
    title: _requiredString(json, 'title'),
    description: _nullableString(json, 'description'),
    startAt: _nullableString(json, 'start_at'),
    endAt: _nullableString(json, 'end_at'),
    sortOrder: _requiredNum(json, 'sort_order'),
    createdBy: _requiredString(json, 'created_by'),
    createdAt: _requiredString(json, 'created_at'),
    updatedAt: _requiredString(json, 'updated_at'),
    status: _requiredString(json, 'status'),
    stopId: _nullableString(json, 'stop_id'),
    departureStopId: _nullableString(json, 'departure_stop_id'),
    arrivalStopId: _nullableString(json, 'arrival_stop_id'),
    localStartDate: _nullableString(json, 'local_start_date'),
    localStartTime: _nullableString(json, 'local_start_time'),
    timezone: _nullableString(json, 'timezone'),
    localEndDate: _nullableString(json, 'local_end_date'),
    localEndTime: _nullableString(json, 'local_end_time'),
    endTimezone: _nullableString(json, 'end_timezone'),
    votes: _objects(
      json,
      'votes',
      isRequired: false,
    ).map(ScheduleVoteRecord.fromJson).toList(growable: false),
  );

  final String id;
  final String tripId;
  final String? placeId;
  final String title;
  final String? description;

  /// Existing schedule memo field retained under its historical column name.
  String get memo => description ?? '';

  final String? startAt;
  final String? endAt;
  final num sortOrder;
  final String createdBy;
  final String createdAt;
  final String updatedAt;
  final String status;
  final String? stopId;
  final String? departureStopId;
  final String? arrivalStopId;
  final String? localStartDate;
  final String? localStartTime;
  final String? timezone;
  final String? localEndDate;
  final String? localEndTime;
  final String? endTimezone;
  final List<ScheduleVoteRecord> votes;

  bool get isMovement => departureStopId != null && arrivalStopId != null;
  bool get isAllDay => localStartDate != null && localStartTime == null;
  bool get isUndated => localStartDate == null;
}

@immutable
final class ScheduleVoteRecord {
  const ScheduleVoteRecord({
    required this.id,
    required this.tripId,
    required this.scheduleId,
    required this.userId,
    required this.vote,
    required this.createdAt,
  });

  factory ScheduleVoteRecord.fromJson(Map<String, dynamic> json) =>
      ScheduleVoteRecord(
        id: _requiredString(json, 'id'),
        tripId: _requiredString(json, 'trip_id'),
        scheduleId: _requiredString(json, 'schedule_id'),
        userId: _requiredString(json, 'user_id'),
        vote: _requiredBool(json, 'vote'),
        createdAt: _requiredString(json, 'created_at'),
      );

  final String id;
  final String tripId;
  final String scheduleId;
  final String userId;
  final bool vote;
  final String createdAt;
}

@immutable
final class StopAttendance {
  const StopAttendance({
    required this.stopId,
    required this.userId,
    required this.status,
    required this.joinLocalDate,
    required this.joinLocalTime,
    required this.leaveLocalDate,
    required this.leaveLocalTime,
    required this.timezone,
    required this.updatedAt,
  });

  factory StopAttendance.fromJson(Map<String, dynamic> json) => StopAttendance(
    stopId: _requiredString(json, 'stop_id'),
    userId: _requiredString(json, 'user_id'),
    status: _requiredString(json, 'status'),
    joinLocalDate: _nullableString(json, 'join_local_date'),
    joinLocalTime: _nullableString(json, 'join_local_time'),
    leaveLocalDate: _nullableString(json, 'leave_local_date'),
    leaveLocalTime: _nullableString(json, 'leave_local_time'),
    timezone: _nullableString(json, 'timezone'),
    updatedAt: _requiredString(json, 'updated_at'),
  );

  final String stopId;
  final String userId;
  final String status;
  final String? joinLocalDate;
  final String? joinLocalTime;
  final String? leaveLocalDate;
  final String? leaveLocalTime;
  final String? timezone;
  final String updatedAt;
}

@immutable
final class PersonalItineraryPreference {
  const PersonalItineraryPreference({
    required this.tripId,
    required this.userId,
    required this.startDate,
    required this.endDate,
    required this.updatedAt,
  });

  factory PersonalItineraryPreference.fromJson(Map<String, dynamic> json) =>
      PersonalItineraryPreference(
        tripId: _requiredString(json, 'trip_id'),
        userId: _requiredString(json, 'user_id'),
        startDate: _nullableString(json, 'start_date'),
        endDate: _nullableString(json, 'end_date'),
        updatedAt: _requiredString(json, 'updated_at'),
      );

  final String tripId;
  final String userId;

  /// Null together means the member explicitly follows the full trip dates.
  final String? startDate;
  final String? endDate;
  final String updatedAt;

  bool get followsTrip => startDate == null && endDate == null;
}

@immutable
final class ScheduleAttendance {
  const ScheduleAttendance({
    required this.scheduleId,
    required this.userId,
    required this.status,
    required this.updatedAt,
  });

  factory ScheduleAttendance.fromJson(Map<String, dynamic> json) =>
      ScheduleAttendance(
        scheduleId: _requiredString(json, 'schedule_id'),
        userId: _requiredString(json, 'user_id'),
        status: _requiredString(json, 'status'),
        updatedAt: _requiredString(json, 'updated_at'),
      );

  final String scheduleId;
  final String userId;
  final String status;
  final String updatedAt;
}

@immutable
final class GlobalPlace {
  const GlobalPlace({
    required this.id,
    required this.tripId,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.category,
    required this.memo,
    required this.review,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    required this.destinationId,
    required this.provider,
    required this.providerPlaceId,
  });

  factory GlobalPlace.fromJson(Map<String, dynamic> json) => GlobalPlace(
    id: _requiredString(json, 'id'),
    tripId: _requiredString(json, 'trip_id'),
    name: _requiredString(json, 'name'),
    address: _nullableString(json, 'address'),
    latitude: _requiredDouble(json, 'lat'),
    longitude: _requiredDouble(json, 'lng'),
    category: _requiredString(json, 'category'),
    memo: _nullableString(json, 'memo'),
    review: _nullableString(json, 'review'),
    createdBy: _requiredString(json, 'created_by'),
    createdAt: _requiredString(json, 'created_at'),
    updatedAt: _requiredString(json, 'updated_at'),
    destinationId: _nullableString(json, 'destination_id'),
    provider: _requiredString(json, 'provider'),
    providerPlaceId: _requiredString(json, 'provider_place_id'),
  );

  final String id;
  final String tripId;
  final String name;
  final String? address;
  final double latitude;
  final double longitude;
  final String category;
  final String? memo;
  final String? review;
  final String createdBy;
  final String createdAt;
  final String updatedAt;
  final String? destinationId;
  final String provider;
  final String providerPlaceId;
}

@immutable
final class GoogleSearchContext {
  const GoogleSearchContext({required this.tripId, this.stopId, this.cityId});

  factory GoogleSearchContext.fromJson(Map<String, dynamic> json) =>
      GoogleSearchContext(
        tripId: _requiredString(json, 'tripId'),
        stopId: _nullableString(json, 'stopId'),
        cityId: _nullableString(json, 'cityId'),
      );

  final String tripId;
  final String? stopId;
  final String? cityId;

  Map<String, Object> toJson() => {
    'tripId': tripId,
    if (stopId != null) 'stopId': stopId!,
    if (cityId != null) 'cityId': cityId!,
  };
}

@immutable
final class GooglePlaceSearchResult {
  const GooglePlaceSearchResult({
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.category,
    required this.coverImage,
    required this.photoName,
    required this.photoUrl,
    required this.provider,
    required this.providerPlaceId,
    required this.countryIso2,
    required this.admin1Name,
    required this.cityName,
    required this.searchContext,
  });

  factory GooglePlaceSearchResult.fromJson(Map<String, dynamic> json) =>
      GooglePlaceSearchResult(
        name: _requiredString(json, 'name'),
        address: _requiredString(json, 'address'),
        latitude: _requiredDouble(json, 'lat'),
        longitude: _requiredDouble(json, 'lng'),
        category: _requiredString(json, 'category'),
        coverImage: _requiredString(json, 'coverImage'),
        photoName: _nullableString(json, 'photoName'),
        photoUrl: _nullableString(json, 'photoUrl'),
        provider: _requiredString(json, 'provider'),
        providerPlaceId: _nullableString(json, 'providerPlaceId'),
        countryIso2: _nullableString(json, 'countryIso2'),
        admin1Name: _nullableString(json, 'admin1Name'),
        cityName: _nullableString(json, 'cityName'),
        searchContext:
            json['searchContext'] == null
                ? null
                : GoogleSearchContext.fromJson(
                  _object(json['searchContext'], 'searchContext'),
                ),
      );

  final String name;
  final String address;
  final double latitude;
  final double longitude;
  final String category;
  final String coverImage;
  final String? photoName;
  final String? photoUrl;
  final String provider;
  final String? providerPlaceId;
  final String? countryIso2;
  final String? admin1Name;
  final String? cityName;
  final GoogleSearchContext? searchContext;
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('$key must be a string');
}

String? _nullableString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('$key must be a string or null');
}

num _requiredNum(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is num) return value;
  throw FormatException('$key must be numeric');
}

double _requiredDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is num) return value.toDouble();
  throw FormatException('$key must be numeric');
}

bool _requiredBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is bool) return value;
  throw FormatException('$key must be a boolean');
}

Map<String, dynamic> _object(Object? value, String key) {
  if (value is Map) return Map<String, dynamic>.from(value);
  throw FormatException('$key must be an object');
}

List<Map<String, dynamic>> _objects(
  Map<String, dynamic> json,
  String key, {
  required bool isRequired,
}) {
  final value = json[key];
  if (value == null && !isRequired) return const [];
  if (value is! List) throw FormatException('$key must be a list');
  return value.map((item) => _object(item, key)).toList(growable: false);
}
