import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';

enum ScheduleScopeKind { stop, movement, unassigned }

final class ScheduleContextEditorArgs {
  const ScheduleContextEditorArgs({
    required this.schedule,
    required this.stops,
    required this.confirmingWishlist,
  });

  final GlobalSchedule schedule;
  final List<TripStop> stops;
  final bool confirmingWishlist;
}

final class ScheduleContextEditorState {
  const ScheduleContextEditorState({
    required this.scope,
    required this.undated,
    required this.allDay,
    this.stopId,
    this.departureStopId,
    this.arrivalStopId,
    this.localStartDate = '',
    this.localStartTime = '',
    this.localEndDate = '',
    this.localEndTime = '',
    this.validation,
  });

  final ScheduleScopeKind scope;
  final String? stopId;
  final String? departureStopId;
  final String? arrivalStopId;
  final bool undated;
  final bool allDay;
  final String localStartDate;
  final String localStartTime;
  final String localEndDate;
  final String localEndTime;
  final String? validation;

  ScheduleContextEditorState copyWith({
    ScheduleScopeKind? scope,
    String? stopId,
    bool clearStopId = false,
    String? departureStopId,
    bool clearDepartureStopId = false,
    String? arrivalStopId,
    bool clearArrivalStopId = false,
    bool? undated,
    bool? allDay,
    String? localStartDate,
    String? localStartTime,
    String? localEndDate,
    String? localEndTime,
    String? validation,
    bool clearValidation = false,
  }) => ScheduleContextEditorState(
    scope: scope ?? this.scope,
    stopId: clearStopId ? null : stopId ?? this.stopId,
    departureStopId:
        clearDepartureStopId ? null : departureStopId ?? this.departureStopId,
    arrivalStopId:
        clearArrivalStopId ? null : arrivalStopId ?? this.arrivalStopId,
    undated: undated ?? this.undated,
    allDay: allDay ?? this.allDay,
    localStartDate: localStartDate ?? this.localStartDate,
    localStartTime: localStartTime ?? this.localStartTime,
    localEndDate: localEndDate ?? this.localEndDate,
    localEndTime: localEndTime ?? this.localEndTime,
    validation: clearValidation ? null : validation ?? this.validation,
  );
}

class ScheduleContextEditorController
    extends
        AutoDisposeFamilyNotifier<
          ScheduleContextEditorState,
          ScheduleContextEditorArgs
        > {
  @override
  ScheduleContextEditorState build(ScheduleContextEditorArgs arg) {
    final schedule = arg.schedule;
    return ScheduleContextEditorState(
      scope:
          schedule.isMovement
              ? ScheduleScopeKind.movement
              : schedule.stopId != null
              ? ScheduleScopeKind.stop
              : ScheduleScopeKind.unassigned,
      stopId: schedule.stopId,
      departureStopId: schedule.departureStopId,
      arrivalStopId: schedule.arrivalStopId,
      undated: schedule.isUndated,
      allDay: schedule.isAllDay,
      localStartDate: schedule.localStartDate ?? '',
      localStartTime: ZonedScheduleTime.minutes(schedule.localStartTime) ?? '',
      localEndDate: schedule.localEndDate ?? '',
      localEndTime: ZonedScheduleTime.minutes(schedule.localEndTime) ?? '',
    );
  }

  void selectScope(ScheduleScopeKind value) {
    state = state.copyWith(scope: value, clearValidation: true);
  }

  void selectStop(String? value) {
    state = state.copyWith(
      stopId: value,
      clearStopId: value == null,
      clearValidation: true,
    );
  }

  void selectDepartureStop(String? value) {
    state = state.copyWith(
      departureStopId: value,
      clearDepartureStopId: value == null,
      clearValidation: true,
    );
  }

  void selectArrivalStop(String? value) {
    state = state.copyWith(
      arrivalStopId: value,
      clearArrivalStopId: value == null,
      clearValidation: true,
    );
  }

  void setUndated(bool value) {
    state = state.copyWith(undated: value, clearValidation: true);
  }

  void setAllDay(bool value) {
    state = state.copyWith(allDay: value, clearValidation: true);
  }

  void setStartDate(String value) {
    state = state.copyWith(localStartDate: value, clearValidation: true);
  }

  void setStartTime(String value) {
    state = state.copyWith(localStartTime: value, clearValidation: true);
  }

  void setEndDate(String value) {
    state = state.copyWith(localEndDate: value, clearValidation: true);
  }

  void setEndTime(String value) {
    state = state.copyWith(localEndTime: value, clearValidation: true);
  }

  ScheduleContextValue? submit() {
    final startDate = _optional(state.localStartDate);
    final startTime = _optional(state.localStartTime);
    final endDate = _optional(state.localEndDate);
    final endTime = _optional(state.localEndTime);
    if (state.scope == ScheduleScopeKind.stop && state.stopId == null) {
      return _invalid('일정 구간을 선택해 주세요.');
    }
    if (state.scope == ScheduleScopeKind.movement &&
        (state.departureStopId == null || state.arrivalStopId == null)) {
      return _invalid('출발과 도착 구간을 모두 선택해 주세요.');
    }
    if (state.departureStopId != null &&
        state.departureStopId == state.arrivalStopId) {
      return _invalid('출발과 도착 구간은 달라야 합니다.');
    }
    if (!state.undated && startDate == null) {
      return _invalid('현지 날짜를 입력해 주세요.');
    }
    if (!state.undated && !_validDate(startDate!)) {
      return _invalid('현지 날짜 형식을 확인해 주세요.');
    }
    if (!state.undated && endDate != null && !_validDate(endDate)) {
      return _invalid('종료 날짜 형식을 확인해 주세요.');
    }
    if (!state.undated &&
        !state.allDay &&
        startTime != null &&
        !_validTime(startTime)) {
      return _invalid('시작 시각 형식을 확인해 주세요.');
    }
    if (!state.undated &&
        !state.allDay &&
        endTime != null &&
        !_validTime(endTime)) {
      return _invalid('종료 시각 형식을 확인해 주세요.');
    }

    final startStop = switch (state.scope) {
      ScheduleScopeKind.stop => _stop(state.stopId),
      ScheduleScopeKind.movement => _stop(state.departureStopId),
      ScheduleScopeKind.unassigned => null,
    };
    final endStop =
        state.scope == ScheduleScopeKind.movement
            ? _stop(state.arrivalStopId)
            : startStop;
    // 구간에 시간대가 비어 있어도 같은 구간의 일정에 이미 있는 값은 쓸 수 있다.
    // 구간이 바뀌면 이전 도시의 시간대를 옮기지 않는다.
    final original = arg.schedule;
    final startZone = startStop?.timezone ??
        (startStop != null &&
                startStop.id == (original.departureStopId ?? original.stopId)
            ? original.timezone
            : null);
    final endZone = endStop?.timezone ??
        (endStop != null &&
                endStop.id == (original.arrivalStopId ?? original.stopId)
            ? original.endTimezone ??
                (state.scope == ScheduleScopeKind.stop ? startZone : null)
            : null);
    if (!state.undated && startZone == null) {
      return _invalid(
        state.scope == ScheduleScopeKind.unassigned
            ? '미배정 일정은 날짜 미정으로 저장하거나 구간을 선택해 주세요.'
            : '시간대가 확인된 구간만 날짜를 지정할 수 있습니다.',
      );
    }
    state = state.copyWith(clearValidation: true);
    return ScheduleContextValue(
      scheduleId: arg.schedule.id,
      status: arg.confirmingWishlist ? 'confirmed' : arg.schedule.status,
      stopId: state.scope == ScheduleScopeKind.stop ? state.stopId : null,
      departureStopId:
          state.scope == ScheduleScopeKind.movement
              ? state.departureStopId
              : null,
      arrivalStopId:
          state.scope == ScheduleScopeKind.movement
              ? state.arrivalStopId
              : null,
      localStartDate: state.undated ? null : startDate,
      localStartTime:
          state.undated || state.allDay
              ? null
              : _preserveSeconds(startTime, arg.schedule.localStartTime),
      timezone: startZone,
      localEndDate: state.undated ? null : endDate,
      localEndTime:
          state.undated || state.allDay
              ? null
              : _preserveSeconds(endTime, arg.schedule.localEndTime),
      endTimezone: endZone,
    );
  }

  ScheduleContextValue? _invalid(String message) {
    state = state.copyWith(validation: message);
    return null;
  }

  TripStop? _stop(String? id) =>
      arg.stops.where((stop) => stop.id == id).firstOrNull;

  // 구간이나 날짜만 고칠 때 표시하지 않은 초를 버리지 않는다.
  static String? _preserveSeconds(String? input, String? original) =>
      input == ZonedScheduleTime.minutes(original) ? original : input;

  static String? _optional(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static bool _validDate(String value) {
    final parts = value.split('-');
    if (parts.length != 3 ||
        parts[0].length != 4 ||
        parts[1].length != 2 ||
        parts[2].length != 2) {
      return false;
    }
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final day = int.tryParse(parts[2]);
    if (year == null || month == null || day == null) return false;
    final parsed = DateTime.utc(year, month, day);
    return parsed.year == year && parsed.month == month && parsed.day == day;
  }

  static bool _validTime(String value) {
    final parts = value.split(':');
    if (parts.length != 2 || parts[0].length != 2 || parts[1].length != 2) {
      return false;
    }
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    return hour != null && minute != null && hour < 24 && minute < 60;
  }
}

final scheduleContextEditorControllerProvider = NotifierProvider.autoDispose
    .family<
      ScheduleContextEditorController,
      ScheduleContextEditorState,
      ScheduleContextEditorArgs
    >(ScheduleContextEditorController.new);
