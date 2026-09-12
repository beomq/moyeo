import 'package:flutter/foundation.dart';
import 'package:moyeo/data/models/global_destination.dart';

@immutable
final class TripStop {
  const TripStop({
    required this.id,
    required this.tripId,
    required this.destinationId,
    required this.position,
    required this.localStartDate,
    required this.localEndDate,
    required this.timezone,
    required this.visitKind,
    required this.createdBy,
    required this.createdAt,
    required this.updatedAt,
    required this.destination,
  });

  factory TripStop.fromJson(Map<String, dynamic> json) {
    final destinationJson = json['destination'];
    if (destinationJson != null && destinationJson is! Map) {
      throw const FormatException('destination must be an object or null');
    }

    return TripStop(
      id: _requiredString(json, 'id'),
      tripId: _requiredString(json, 'trip_id'),
      destinationId: _requiredString(json, 'destination_id'),
      position: _requiredInt(json, 'position'),
      localStartDate: _nullableString(json, 'local_start_date'),
      localEndDate: _nullableString(json, 'local_end_date'),
      timezone: _nullableString(json, 'timezone'),
      visitKind: _requiredString(json, 'visit_kind'),
      createdBy: _nullableString(json, 'created_by'),
      createdAt: _requiredString(json, 'created_at'),
      updatedAt: _requiredString(json, 'updated_at'),
      destination:
          destinationJson == null
              ? null
              : DestinationIdentity.fromJson(
                Map<String, dynamic>.from(destinationJson),
              ),
    );
  }

  final String id;
  final String tripId;
  final String destinationId;
  final int position;

  /// PostgreSQL `date` serialized as YYYY-MM-DD; never converted to an instant.
  final String? localStartDate;
  final String? localEndDate;
  final String? timezone;
  final String visitKind;
  final String? createdBy;
  final String createdAt;
  final String updatedAt;

  /// Present on list reads; RPC upserts return the bare `trip_stops` row.
  final DestinationIdentity? destination;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TripStop &&
          id == other.id &&
          tripId == other.tripId &&
          destinationId == other.destinationId &&
          position == other.position &&
          localStartDate == other.localStartDate &&
          localEndDate == other.localEndDate &&
          timezone == other.timezone &&
          visitKind == other.visitKind &&
          createdBy == other.createdBy &&
          createdAt == other.createdAt &&
          updatedAt == other.updatedAt &&
          destination == other.destination;

  @override
  int get hashCode => Object.hash(
    id,
    tripId,
    destinationId,
    position,
    localStartDate,
    localEndDate,
    timezone,
    visitKind,
    createdBy,
    createdAt,
    updatedAt,
    destination,
  );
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

int _requiredInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw FormatException('$key must be an integer');
}
