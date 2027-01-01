import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';

class StopDateValidation {
  const StopDateValidation({this.startDateError, this.endDateError});

  final String? startDateError;
  final String? endDateError;

  bool get isValid => startDateError == null && endDateError == null;
  String? get message => startDateError ?? endDateError;
}

final class TripDateBounds {
  const TripDateBounds({required this.start, required this.end});

  final DateTime start;
  final DateTime end;

  static TripDateBounds? parse(String startDate, String endDate) {
    final start = _parseCivilDate(startDate);
    final end = _parseCivilDate(endDate);
    if (start == null || end == null || end.isBefore(start)) return null;
    return TripDateBounds(start: start, end: end);
  }

  bool contains(DateTime date) => !date.isBefore(start) && !date.isAfter(end);
}

StopDateValidation validateStopDates(
  String? startDate,
  String? endDate, {
  TripDateBounds? tripBounds,
}) {
  const invalidDate = 'YYYY-MM-DD 형식의 올바른 날짜를 입력해 주세요.';
  const missingStart = '시작일도 입력하거나 두 날짜를 모두 비워 주세요.';
  const missingEnd = '종료일도 입력하거나 두 날짜를 모두 비워 주세요.';

  final start = _parseCivilDate(startDate);
  final end = _parseCivilDate(endDate);
  var startError = startDate != null && start == null ? invalidDate : null;
  var endError = endDate != null && end == null ? invalidDate : null;

  if (startDate == null && endDate != null) startError = missingStart;
  if (startDate != null && endDate == null) endError = missingEnd;
  if (start != null && end != null && end.isBefore(start)) {
    endError = '종료일은 시작일보다 빠를 수 없어요.';
  }
  if (start != null && end != null && tripBounds != null) {
    if (!tripBounds.contains(start)) {
      startError = '도시 기간은 여행 기간 밖으로 지정할 수 없어요.';
    }
    if (!tripBounds.contains(end)) {
      endError = '도시 기간은 여행 기간 밖으로 지정할 수 없어요.';
    }
  }

  return StopDateValidation(startDateError: startError, endDateError: endError);
}

DateTime? _parseCivilDate(String? value) {
  if (value == null || value.length != 10) return null;
  for (var index = 0; index < value.length; index++) {
    if (index == 4 || index == 7) {
      if (value.codeUnitAt(index) != 45) return null;
      continue;
    }
    final codeUnit = value.codeUnitAt(index);
    if (codeUnit < 48 || codeUnit > 57) return null;
  }
  final year = int.parse(value.substring(0, 4));
  final month = int.parse(value.substring(5, 7));
  final day = int.parse(value.substring(8, 10));
  if (year == 0) return null;
  final parsed = DateTime(year, month, day);
  return parsed.year == year && parsed.month == month && parsed.day == day
      ? parsed
      : null;
}

class TripRouteEditorState {
  const TripRouteEditorState({
    this.stops = const [],
    this.role,
    this.loading = true,
    this.mutating = false,
    this.error,
  });
  final List<TripStop> stops;
  final String? role;
  final bool loading;
  final bool mutating;
  final String? error;

  bool get canMutate => role == 'owner' || role == 'editor';

  TripRouteEditorState copyWith({
    List<TripStop>? stops,
    String? role,
    bool clearRole = false,
    bool? loading,
    bool? mutating,
    String? error,
    bool clearError = false,
  }) => TripRouteEditorState(
    stops: stops ?? this.stops,
    role: clearRole ? null : role ?? this.role,
    loading: loading ?? this.loading,
    mutating: mutating ?? this.mutating,
    error: clearError ? null : error ?? this.error,
  );

  bool get hasOverlap {
    for (var left = 0; left < stops.length; left++) {
      final aStart = DateTime.tryParse(stops[left].localStartDate ?? '');
      final aEnd = DateTime.tryParse(stops[left].localEndDate ?? '');
      if (aStart == null || aEnd == null) continue;
      for (var right = left + 1; right < stops.length; right++) {
        final bStart = DateTime.tryParse(stops[right].localStartDate ?? '');
        final bEnd = DateTime.tryParse(stops[right].localEndDate ?? '');
        if (bStart == null || bEnd == null) continue;
        if (!aEnd.isBefore(bStart) && !bEnd.isBefore(aStart)) return true;
      }
    }
    return false;
  }
}

class TripRouteEditorController
    extends AutoDisposeFamilyNotifier<TripRouteEditorState, String> {
  late GlobalTripGateway _gateway;
  late String _tripId;
  WorkspaceViewerIdentity? _viewer;
  var _operation = 0;
  var _active = true;

  @override
  TripRouteEditorState build(String arg) {
    _tripId = arg;
    _viewer = ref.watch(currentWorkspaceViewerProvider);
    _gateway = ref.watch(globalTripGatewayProvider);
    final buildOperation = ++_operation;
    _active = true;
    ref.onDispose(() {
      _active = false;
      _operation++;
    });
    Future.microtask(() {
      if (_isCurrent(buildOperation)) unawaited(load());
    });
    return const TripRouteEditorState();
  }

  bool _isCurrent(int operation) => _active && operation == _operation;

  Future<void> load() async {
    if (!_active) return;
    final operation = ++_operation;
    state = state.copyWith(loading: true, clearRole: true, clearError: true);
    final viewer = _viewer;
    final stopsFuture = _gateway.listStops(_tripId);
    final roleFuture =
        viewer == null
            ? Future.value(const Result<String?, Exception>.success(null))
            : _gateway.acceptedRoleFor(tripId: _tripId, userId: viewer.userId);
    final stopsResult = await stopsFuture;
    final roleResult = await roleFuture;
    if (!_isCurrent(operation)) return;

    List<TripStop>? stops;
    String? role;
    String? error;
    stopsResult.when(
      success: (value) => stops = value,
      failure: (_) => error = '방문 도시와 날짜를 불러오지 못했어요.',
    );
    roleResult.when(
      success: (value) => role = value,
      failure: (_) => error ??= '여행 멤버 정보를 확인하지 못했어요.',
    );
    state = state.copyWith(
      stops: stops,
      role: role,
      clearRole: role == null,
      loading: false,
      error: error,
      clearError: error == null,
    );
  }

  bool _guardMutation() {
    if (!state.canMutate) {
      state = state.copyWith(error: '여행 구간을 변경할 권한이 없습니다.');
      return false;
    }
    if (state.mutating) return false;
    return true;
  }

  Future<void> add(GlobalDestinationSelection selection) =>
      _addSelections([selection], includeProgressInError: false);

  Future<void> addAll(List<GlobalDestinationSelection> selections) =>
      _addSelections(selections, includeProgressInError: true);

  Future<void> _addSelections(
    List<GlobalDestinationSelection> selections, {
    required bool includeProgressInError,
  }) async {
    if (selections.isEmpty || !_guardMutation()) return;
    final operation = ++_operation;
    final initialStopCount = state.stops.length;
    final addedStops = <TripStop>[];
    state = state.copyWith(mutating: true, clearError: true);

    for (final selection in selections) {
      String? destinationId;
      Exception? error;
      final confirmation = await _gateway.confirmDestination(
        tripId: _tripId,
        selection: selection,
      );
      if (!_isCurrent(operation)) return;
      confirmation.when(
        success: (value) => destinationId = value,
        failure: (value) => error = value,
      );
      if (error != null) {
        return _finishAddFailure(
          error!,
          selections.length,
          addedStops,
          includeProgressInError: includeProgressInError,
        );
      }

      TripStop? addedStop;
      final result = await _gateway.upsertStop(
        stopId: null,
        tripId: _tripId,
        destinationId: destinationId!,
        position: initialStopCount + addedStops.length,
        localStartDate: null,
        localEndDate: null,
        timezone: selection.timezone,
      );
      if (!_isCurrent(operation)) return;
      result.when(
        success: (value) => addedStop = value,
        failure: (value) => error = value,
      );
      if (error != null) {
        return _finishAddFailure(
          error!,
          selections.length,
          addedStops,
          includeProgressInError: includeProgressInError,
        );
      }
      addedStops.add(addedStop!);
    }

    await _reloadAfterMutation(operation);
  }

  void _finishAddFailure(
    Exception error,
    int requestedCount,
    List<TripStop> addedStops, {
    required bool includeProgressInError,
  }) {
    final detail = _message(error);
    final message =
        includeProgressInError
            ? '$requestedCount곳 중 ${addedStops.length}곳을 추가한 뒤 중단했어요. $detail'
            : detail;
    state = state.copyWith(
      stops: [...state.stops, ...addedStops],
      loading: false,
      mutating: false,
      error: message,
    );
    if (addedStops.isNotEmpty &&
        _viewer == ref.read(currentWorkspaceViewerProvider)) {
      _invalidateStopData();
      _refreshWorkspace();
    }
  }

  Future<bool> edit({
    required TripStop stop,
    required String? startDate,
    required String? endDate,
    required String? timezone,
    TripDateBounds? tripBounds,
  }) async {
    if (!_guardMutation()) return false;
    if ((startDate != null || endDate != null) && tripBounds == null) {
      state = state.copyWith(error: '여행 기간을 확인할 수 없어 도시 기간을 저장하지 않았어요.');
      return false;
    }
    final dateValidation = validateStopDates(
      startDate,
      endDate,
      tripBounds: tripBounds,
    );
    if (!dateValidation.isValid) {
      state = state.copyWith(error: dateValidation.message);
      return false;
    }
    final operation = ++_operation;
    state = state.copyWith(mutating: true, clearError: true);
    Exception? error;
    final result = await _gateway.upsertStop(
      stopId: stop.id,
      tripId: _tripId,
      destinationId: stop.destinationId,
      position: stop.position,
      localStartDate: startDate,
      localEndDate: endDate,
      timezone: timezone,
    );
    if (!_isCurrent(operation)) return false;
    result.when(success: (_) {}, failure: (value) => error = value);
    if (error != null) {
      _fail(error!);
      return false;
    }
    await _reloadAfterMutation(operation);
    return _isCurrent(operation);
  }

  Future<void> remove(TripStop stop) async {
    if (!_guardMutation()) return;
    final operation = ++_operation;
    state = state.copyWith(mutating: true, clearError: true);
    Exception? error;
    final result = await _gateway.deleteStop(stop.id);
    if (!_isCurrent(operation)) return;
    result.when(success: (_) {}, failure: (value) => error = value);
    if (error != null) return _fail(error!);
    await _reloadAfterMutation(operation);
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    if (!_guardMutation()) return;
    if (oldIndex < newIndex) newIndex--;
    if (oldIndex == newIndex) return;
    final ordered = List<TripStop>.of(state.stops);
    final moved = ordered.removeAt(oldIndex);
    ordered.insert(newIndex, moved);
    final operation = ++_operation;
    state = state.copyWith(mutating: true, clearError: true);
    final result = await _gateway.reorderStops(
      tripId: _tripId,
      orderedStopIds: ordered.map((stop) => stop.id).toList(),
    );
    if (!_isCurrent(operation)) return;
    Exception? error;
    result.when(success: (_) {}, failure: (value) => error = value);
    if (error != null) return _fail(error!);
    await _reloadAfterMutation(operation);
  }

  Future<void> _reloadAfterMutation(int operation) async {
    // The write succeeded even if its readback fails. Revoke old currencies
    // and forecasts, including on date-only edits, before the shared read.
    if (_viewer != ref.read(currentWorkspaceViewerProvider)) return;
    _invalidateStopData();
    final shared = tripStopsProvider(_tripId);
    final result =
        await (ref.exists(shared)
            ? ref.read(shared)
            : _gateway.listStops(_tripId));
    if (!_isCurrent(operation)) return;
    result.when(
      success: (stops) {
        state = state.copyWith(stops: stops, mutating: false);
        _refreshWorkspace();
      },
      failure: (_) {
        state = state.copyWith(
          mutating: false,
          error: '변경은 저장했지만 방문 도시와 날짜를 다시 불러오지 못했어요.',
        );
      },
    );
  }

  void _invalidateStopData() {
    invalidateTripDestinationCurrencies(ref, _tripId);
    ref.invalidate(scheduleSetupControllerProvider(_tripId));
  }

  void _refreshWorkspace() {
    ref.invalidate(currentUserTripWorkspaceProvider(_tripId));
  }

  void _fail(Exception error) =>
      state = state.copyWith(
        loading: false,
        mutating: false,
        error: _message(error),
      );
}

String _message(Exception error) =>
    error.toString().replaceFirst('Exception: ', '');

final tripRouteEditorControllerProvider = NotifierProvider.autoDispose
    .family<TripRouteEditorController, TripRouteEditorState, String>(
      TripRouteEditorController.new,
    );
