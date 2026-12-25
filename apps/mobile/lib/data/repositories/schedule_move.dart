part of 'itinerary_repository.dart';

/// One confirmed drag, retaining its preconditions separately from the preview.
final class ScheduleMove {
  ScheduleMove(
    this.original,
    Map<String, List<ScheduleItem>> days,
    ({String day, int position}) target,
  ) {
    final source =
        days.entries
            .singleWhere((entry) => entry.value.any((s) => s.id == original.id))
            .key;
    final moved = source == target.day ? original : _shift(target.day);
    for (final day in days.entries) {
      final items = day.value;
      expected[day.key] = {for (final item in items) item.id: item.sortOrder};
      final order = items.where((s) => s.id != original.id).toList();
      if (day.key == target.day) {
        order.insert(target.position.clamp(0, order.length), moved);
      }
      ordered[day.key] = [for (final item in order) item.id];
      for (final (index, item) in order.indexed) {
        preview[item.id] = item.copyWith(sortOrder: index + 1);
      }
    }
  }

  final ScheduleItem original;
  final expected = <String, Map<String, num>>{};
  final ordered = <String, List<String>>{};
  final preview = <String, ScheduleItem>{};

  ScheduleItem _shift(String target) {
    DateTime civil(String day) {
      final parsed = DateTime.parse('${day}T00:00:00Z');
      if (parsed.toIso8601String().split('T').first != day) {
        throw const FormatException('invalid schedule day');
      }
      return parsed;
    }

    final source =
        original.localStartDate ??
        inKoreanTime(original.startAt)?.substring(0, 10);
    if (source == null) throw const FormatException('undated schedule');
    final delta = civil(target).difference(civil(source));
    String? legacy(String? value) {
      final instant = inKoreanTime(value);
      if (instant == null) return null;
      final date = civil(instant.substring(0, 10)).add(delta);
      return '${date.toIso8601String().split('T').first}${instant.substring(10)}';
    }

    final start = original.localStartDate == null ? null : target;
    final end = original.localEndDate;
    final shiftedEnd =
        end == null
            ? null
            : civil(end).add(delta).toIso8601String().split('T').first;
    final instants = _validateScheduleContext(
      stopId: original.stopId,
      departureStopId: original.departureStopId,
      arrivalStopId: original.arrivalStopId,
      localStartDate: start,
      localStartTime: original.localStartTime,
      timezone: original.timezone,
      localEndDate: shiftedEnd,
      localEndTime: original.localEndTime,
      endTimezone: original.endTimezone,
      status: original.status,
    );
    return original.copyWith(
      localStartDate: start,
      localEndDate: shiftedEnd,
      startAt: start == null ? legacy(original.startAt) : instants.startAt,
      endAt: end == null ? legacy(original.endAt) : instants.endAt,
    );
  }
}

/// Apply only the columns owned by a move, retaining votes and newer edits.
extension SavedScheduleMove on ScheduleItem {
  ScheduleItem applyTo(ScheduleItem current) => current.copyWith(
    sortOrder: sortOrder,
    localStartDate: localStartDate,
    localEndDate: localEndDate,
    startAt: startAt,
    endAt: endAt,
  );

  GlobalSchedule applyToCity(GlobalSchedule current) => GlobalSchedule(
    id: current.id,
    tripId: current.tripId,
    placeId: current.placeId,
    title: current.title,
    description: current.description,
    startAt: startAt,
    endAt: endAt,
    sortOrder: sortOrder,
    createdBy: current.createdBy,
    createdAt: current.createdAt,
    updatedAt: current.updatedAt,
    status: current.status,
    stopId: current.stopId,
    departureStopId: current.departureStopId,
    arrivalStopId: current.arrivalStopId,
    localStartDate: localStartDate,
    localStartTime: current.localStartTime,
    timezone: current.timezone,
    localEndDate: localEndDate,
    localEndTime: current.localEndTime,
    endTimezone: current.endTimezone,
    votes: current.votes,
  );
}

extension ScheduleMoves on ItineraryRepository {
  Future<Result<Map<String, ScheduleItem>, Exception>> moveSchedule(
    ScheduleMove move,
  ) => _capture(() async {
    final before = move.original;
    final after = move.preview[before.id];
    final Object? response = await _client.rpc(
      'move_trip_schedule',
      params: {
        'p_trip_id': before.tripId,
        'p_schedule_id': before.id,
        'p_expected_days': move.expected,
        'p_ordered_days': move.ordered,
        'p_context': {
          'start_at': before.startAt,
          'end_at': before.endAt,
          'local_end_date': before.localEndDate,
          'new_start_at': after?.startAt,
          'new_end_at': after?.endAt,
          // By which the days above were told apart; without it the server
          // takes UTC, as older versions of the app do.
          'legacy_timezone': legacyScheduleZone,
        },
      },
    );
    if (response is! List || response.length != move.preview.length) {
      throw const FormatException('incomplete schedule move');
    }
    final saved = <String, ScheduleItem>{};
    for (final value in response) {
      final row = _map(value);
      final item = move.preview[row['id']];
      if (item == null ||
          saved.containsKey(item.id) ||
          !row.keys.toSet().containsAll(const [
            'local_start_date',
            'local_end_date',
            'start_at',
            'end_at',
          ]) ||
          row['trip_id'] != before.tripId ||
          row['sort_order'] != item.sortOrder ||
          row['local_start_date'] != item.localStartDate ||
          row['local_end_date'] != item.localEndDate ||
          !_sameInstant(item.startAt, row['start_at']) ||
          !_sameInstant(item.endAt, row['end_at'])) {
        throw const FormatException('unexpected schedule move');
      }
      saved[item.id] = item.copyWith(
        startAt: row['start_at'],
        endAt: row['end_at'],
      );
    }
    return saved;
  });
}
