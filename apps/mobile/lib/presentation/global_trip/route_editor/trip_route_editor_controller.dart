import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

class StopDateValidation {
  const StopDateValidation({this.startDateError, this.endDateError});

  final String? startDateError;
  final String? endDateError;

  bool get isValid => startDateError == null && endDateError == null;
  String? get message => startDateError ?? endDateError;
}

StopDateValidation validateStopDates(String? startDate, String? endDate) {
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
  final parsed = DateTime.utc(year, month, day);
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
    Exception? error;
    stopsResult.when(
      success: (value) => stops = value,
      failure: (value) => error = value,
    );
    roleResult.when(
      success: (value) => role = value,
      failure: (value) => error ??= value,
    );
    state = state.copyWith(
      stops: stops,
      role: role,
      clearRole: role == null,
      loading: false,
      error: error == null ? null : _message(error!),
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

  Future<void> add(GlobalDestinationSelection selection) async {
    if (!_guardMutation()) return;
    final operation = ++_operation;
    state = state.copyWith(mutating: true, clearError: true);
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
    if (error != null) return _fail(error!);
    final result = await _gateway.upsertStop(
      stopId: null,
      tripId: _tripId,
      destinationId: destinationId!,
      position: state.stops.length,
      localStartDate: null,
      localEndDate: null,
      timezone: selection.timezone,
    );
    if (!_isCurrent(operation)) return;
    result.when(success: (_) {}, failure: (value) => error = value);
    if (error != null) return _fail(error!);
    await _reloadAfterMutation(operation);
  }

  Future<bool> edit({
    required TripStop stop,
    required String? startDate,
    required String? endDate,
    required String? timezone,
  }) async {
    if (!_guardMutation()) return false;
    final dateValidation = validateStopDates(startDate, endDate);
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
    result.when(
      success: (stops) => state = state.copyWith(stops: stops, mutating: false),
      failure: _fail,
    );
  }

  Future<void> _reloadAfterMutation(int operation) async {
    final result = await _gateway.listStops(_tripId);
    if (!_isCurrent(operation)) return;
    result.when(
      success: (stops) => state = state.copyWith(stops: stops, mutating: false),
      failure: _fail,
    );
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
