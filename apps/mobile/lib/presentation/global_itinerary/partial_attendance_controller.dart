import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';

final class PartialAttendanceState {
  const PartialAttendanceState({
    this.loading = false,
    this.saving = false,
    this.stops = const [],
    this.schedules = const [],
    this.stopAttendance = const {},
    this.scheduleAttendance = const {},
    this.selectedStopId,
    this.status = 'attending',
    this.joinLocalDate = '',
    this.joinLocalTime = '',
    this.leaveLocalDate = '',
    this.leaveLocalTime = '',
    this.eventChanges = const {},
    this.error,
  });

  final bool loading;
  final bool saving;
  final List<TripStop> stops;
  final List<GlobalSchedule> schedules;
  final Map<String, List<StopAttendance>> stopAttendance;
  final Map<String, List<ScheduleAttendance>> scheduleAttendance;
  final String? selectedStopId;
  final String status;
  final String joinLocalDate;
  final String joinLocalTime;
  final String leaveLocalDate;
  final String leaveLocalTime;
  final Map<String, String> eventChanges;
  final String? error;

  PartialAttendanceState copyWith({
    bool? loading,
    bool? saving,
    List<TripStop>? stops,
    List<GlobalSchedule>? schedules,
    Map<String, List<StopAttendance>>? stopAttendance,
    Map<String, List<ScheduleAttendance>>? scheduleAttendance,
    String? selectedStopId,
    bool clearSelectedStopId = false,
    String? status,
    String? joinLocalDate,
    String? joinLocalTime,
    String? leaveLocalDate,
    String? leaveLocalTime,
    Map<String, String>? eventChanges,
    String? error,
    bool clearError = false,
  }) => PartialAttendanceState(
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    stops: stops ?? this.stops,
    schedules: schedules ?? this.schedules,
    stopAttendance: stopAttendance ?? this.stopAttendance,
    scheduleAttendance: scheduleAttendance ?? this.scheduleAttendance,
    selectedStopId:
        clearSelectedStopId ? null : selectedStopId ?? this.selectedStopId,
    status: status ?? this.status,
    joinLocalDate: joinLocalDate ?? this.joinLocalDate,
    joinLocalTime: joinLocalTime ?? this.joinLocalTime,
    leaveLocalDate: leaveLocalDate ?? this.leaveLocalDate,
    leaveLocalTime: leaveLocalTime ?? this.leaveLocalTime,
    eventChanges: eventChanges ?? this.eventChanges,
    error: clearError ? null : error ?? this.error,
  );
}

class PartialAttendanceController
    extends FamilyNotifier<PartialAttendanceState, String> {
  late GlobalItineraryGateway _gateway;
  String? _userId;
  int _generation = 0;

  @override
  PartialAttendanceState build(String arg) {
    _gateway = ref.watch(globalItineraryGatewayProvider);
    _userId = ref.watch(currentUserProvider.select((user) => user?.id));
    final generation = ++_generation;
    ref.onDispose(() {
      if (_generation == generation) _generation++;
    });
    Future.microtask(() {
      if (_generation == generation) load();
    });
    return const PartialAttendanceState(loading: true);
  }

  Future<void> load() async {
    final generation = ++_generation;
    state = state.copyWith(loading: true, clearError: true);
    final results = await Future.wait<Object>([
      _gateway.listStops(arg),
      _gateway.listSchedules(arg),
    ]);
    if (generation != _generation) return;
    final stopsResult = results[0] as Result<List<TripStop>, Exception>;
    final schedulesResult =
        results[1] as Result<List<GlobalSchedule>, Exception>;
    List<TripStop>? stops;
    List<GlobalSchedule>? schedules;
    String? error;
    stopsResult.when(
      success: (value) => stops = value,
      failure: (exception) => error = exception.toString(),
    );
    schedulesResult.when(
      success: (value) => schedules = value,
      failure: (exception) => error ??= exception.toString(),
    );
    if (stops == null || schedules == null) {
      state = state.copyWith(loading: false, error: error);
      return;
    }

    final attendanceResults = await Future.wait<Object>([
      for (final stop in stops!) _gateway.listStopAttendance(stop.id),
      for (final schedule in schedules!)
        _gateway.listScheduleAttendance(schedule.id),
    ]);
    if (generation != _generation) return;
    final stopRows = <String, List<StopAttendance>>{};
    final eventRows = <String, List<ScheduleAttendance>>{};
    for (var index = 0; index < stops!.length; index++) {
      final result =
          attendanceResults[index] as Result<List<StopAttendance>, Exception>;
      result.when(
        success: (rows) => stopRows[stops![index].id] = rows,
        failure: (exception) => error ??= exception.toString(),
      );
    }
    for (var index = 0; index < schedules!.length; index++) {
      final result =
          attendanceResults[stops!.length + index]
              as Result<List<ScheduleAttendance>, Exception>;
      result.when(
        success: (rows) => eventRows[schedules![index].id] = rows,
        failure: (exception) => error ??= exception.toString(),
      );
    }
    final selectedStopId =
        stops!.any((stop) => stop.id == state.selectedStopId)
            ? state.selectedStopId
            : stops!.firstOrNull?.id;
    state = state.copyWith(
      loading: false,
      stops: List.unmodifiable(stops!),
      schedules: List.unmodifiable(schedules!),
      stopAttendance: Map<String, List<StopAttendance>>.unmodifiable({
        for (final entry in stopRows.entries)
          entry.key: List<StopAttendance>.unmodifiable(entry.value),
      }),
      scheduleAttendance: Map<String, List<ScheduleAttendance>>.unmodifiable({
        for (final entry in eventRows.entries)
          entry.key: List<ScheduleAttendance>.unmodifiable(entry.value),
      }),
      selectedStopId: selectedStopId,
      clearSelectedStopId: selectedStopId == null,
      error: error,
      clearError: error == null,
    );
    _hydrateSelected();
  }

  void selectStop(String stopId) {
    if (state.selectedStopId == stopId) return;
    state = state.copyWith(selectedStopId: stopId);
    _hydrateSelected();
  }

  void setStatus(String value) => state = state.copyWith(status: value);
  void setJoinLocalDate(String value) =>
      state = state.copyWith(joinLocalDate: value);
  void setJoinLocalTime(String value) =>
      state = state.copyWith(joinLocalTime: value);
  void setLeaveLocalDate(String value) =>
      state = state.copyWith(leaveLocalDate: value);
  void setLeaveLocalTime(String value) =>
      state = state.copyWith(leaveLocalTime: value);

  void setEventStatus(String scheduleId, String status) {
    state = state.copyWith(
      eventChanges: {...state.eventChanges, scheduleId: status},
    );
  }

  String eventStatus(String scheduleId, [String? userId]) {
    final changed = state.eventChanges[scheduleId];
    if (changed != null) return changed;
    final identity = userId ?? _userId;
    for (final row in state.scheduleAttendance[scheduleId] ?? const []) {
      if (row.userId == identity) return row.status;
    }
    return 'declined';
  }

  void _hydrateSelected() {
    final stopId = state.selectedStopId;
    StopAttendance? mine;
    for (final row in state.stopAttendance[stopId] ?? const []) {
      if (row.userId == _userId) mine = row;
    }
    state = state.copyWith(
      status: mine?.status ?? 'attending',
      joinLocalDate: mine?.joinLocalDate ?? '',
      joinLocalTime: mine?.joinLocalTime ?? '',
      leaveLocalDate: mine?.leaveLocalDate ?? '',
      leaveLocalTime: mine?.leaveLocalTime ?? '',
      eventChanges: const {},
    );
  }

  Future<Result<void, Exception>> saveCurrent({required String userId}) {
    final stopId = state.selectedStopId;
    if (stopId == null) {
      return Future.value(Result.failure(Exception('참석 구간을 선택해 주세요.')));
    }
    final stop = state.stops.where((item) => item.id == stopId).firstOrNull;
    final hasBounds =
        _optional(state.joinLocalDate) != null ||
        _optional(state.leaveLocalDate) != null;
    return saveMyAttendance(
      userId: userId,
      stopId: stopId,
      status: state.status,
      joinLocalDate: _optional(state.joinLocalDate),
      joinLocalTime: _optional(state.joinLocalTime),
      leaveLocalDate: _optional(state.leaveLocalDate),
      leaveLocalTime: _optional(state.leaveLocalTime),
      timezone: hasBounds ? stop?.timezone : null,
      changedEvents: state.eventChanges,
    );
  }

  Future<Result<void, Exception>> saveMyAttendance({
    required String userId,
    required String stopId,
    required String status,
    required String? joinLocalDate,
    required String? joinLocalTime,
    required String? leaveLocalDate,
    required String? leaveLocalTime,
    required String? timezone,
    required Map<String, String> changedEvents,
  }) async {
    final generation = ++_generation;
    state = state.copyWith(saving: true, clearError: true);
    final stopResult = await _gateway.setMyStopAttendance(
      stopId: stopId,
      status: status,
      joinLocalDate: joinLocalDate,
      joinLocalTime: joinLocalTime,
      leaveLocalDate: leaveLocalDate,
      leaveLocalTime: leaveLocalTime,
      timezone: timezone,
    );
    if (generation != _generation) {
      return Result.failure(Exception('stale attendance operation'));
    }
    Exception? failure;
    stopResult.when(success: (_) {}, failure: (error) => failure = error);
    if (failure == null) {
      for (final event in changedEvents.entries) {
        final result = await _gateway.setMyScheduleAttendance(
          scheduleId: event.key,
          status: event.value,
        );
        if (generation != _generation) {
          return Result.failure(Exception('stale attendance operation'));
        }
        result.when(success: (_) {}, failure: (error) => failure ??= error);
        if (failure != null) break;
      }
    }
    if (failure != null) {
      state = state.copyWith(saving: false, error: failure.toString());
      return Result.failure(failure!);
    }
    await load();
    return const Result.success(null);
  }

  static String? _optional(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}

final partialAttendanceControllerProvider = NotifierProvider.family<
  PartialAttendanceController,
  PartialAttendanceState,
  String
>(PartialAttendanceController.new);
