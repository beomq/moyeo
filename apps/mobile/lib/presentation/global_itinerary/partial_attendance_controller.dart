import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';

final class PartialAttendanceState {
  const PartialAttendanceState({
    this.loading = false,
    this.saving = false,
    this.stops = const [],
    this.preference,
    this.followsTrip = true,
    this.startDate,
    this.endDate,
    this.changed = false,
    this.error,
  });

  final bool loading;
  final bool saving;
  final List<TripStop> stops;
  final PersonalItineraryPreference? preference;
  final bool followsTrip;
  final String? startDate;
  final String? endDate;
  final bool changed;
  final String? error;

  PartialAttendanceState copyWith({
    bool? loading,
    bool? saving,
    List<TripStop>? stops,
    PersonalItineraryPreference? preference,
    bool clearPreference = false,
    bool? followsTrip,
    String? startDate,
    String? endDate,
    bool clearDates = false,
    bool? changed,
    String? error,
    bool clearError = false,
  }) => PartialAttendanceState(
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    stops: stops ?? this.stops,
    preference: clearPreference ? null : preference ?? this.preference,
    followsTrip: followsTrip ?? this.followsTrip,
    startDate: clearDates ? null : startDate ?? this.startDate,
    endDate: clearDates ? null : endDate ?? this.endDate,
    changed: changed ?? this.changed,
    error: clearError ? null : error ?? this.error,
  );

  List<TripStop> get inferredStops => inferPersonalItineraryStops(
    stops: stops,
    startDate: startDate,
    endDate: endDate,
    followsTrip: followsTrip,
  );
}

/// Returns every dated city stop whose inclusive range overlaps the personal
/// range. Undated stops stay unknown rather than receiving fabricated dates.
List<TripStop> inferPersonalItineraryStops({
  required List<TripStop> stops,
  required String? startDate,
  required String? endDate,
  required bool followsTrip,
}) {
  if (followsTrip) {
    return List<TripStop>.unmodifiable(
      stops.where(
        (stop) =>
            _strictDate(stop.localStartDate) != null &&
            _strictDate(stop.localEndDate) != null,
      ),
    );
  }
  final personalStart = _strictDate(startDate);
  final personalEnd = _strictDate(endDate);
  if (personalStart == null ||
      personalEnd == null ||
      personalEnd.isBefore(personalStart)) {
    return const [];
  }
  return List<TripStop>.unmodifiable(
    stops.where((stop) {
      final stopStart = _strictDate(stop.localStartDate);
      final stopEnd = _strictDate(stop.localEndDate);
      if (stopStart == null || stopEnd == null || stopEnd.isBefore(stopStart)) {
        return false;
      }
      return !stopEnd.isBefore(personalStart) &&
          !stopStart.isAfter(personalEnd);
    }),
  );
}

class PartialAttendanceController
    extends FamilyNotifier<PartialAttendanceState, String> {
  static const _loadFailed = '내 여행 날짜를 불러오지 못했어요.';

  late GlobalItineraryGateway _gateway;
  int _generation = 0;

  @override
  PartialAttendanceState build(String arg) {
    _gateway = ref.watch(globalItineraryGatewayProvider);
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
    final preferenceLoader = _gateway.getMyPersonalItinerary;
    final results = await Future.wait<Object>([
      _gateway.listStops(arg),
      if (preferenceLoader != null) preferenceLoader(arg),
    ]);
    if (generation != _generation) return;

    List<TripStop>? stops;
    PersonalItineraryPreference? preference;
    String? error;
    (results[0] as Result<List<TripStop>, Exception>).when(
      success: (value) => stops = value,
      failure: (_) => error = _loadFailed,
    );
    if (results.length > 1) {
      (results[1] as Result<PersonalItineraryPreference?, Exception>).when(
        success: (value) => preference = value,
        failure: (_) => error ??= _loadFailed,
      );
    }
    if (stops == null || error != null) {
      state = state.copyWith(loading: false, error: error);
      return;
    }
    state = state.copyWith(
      loading: false,
      stops: List.unmodifiable(stops!),
      preference: preference,
      clearPreference: preference == null,
      followsTrip: preference?.followsTrip ?? true,
      startDate: preference?.startDate,
      endDate: preference?.endDate,
      clearDates: preference?.followsTrip ?? true,
      changed: false,
      clearError: true,
    );
  }

  void followTrip() {
    state = state.copyWith(
      followsTrip: true,
      clearDates: true,
      changed: true,
      clearError: true,
    );
  }

  void setDateRange({required String startDate, required String endDate}) {
    state = state.copyWith(
      followsTrip: false,
      startDate: startDate,
      endDate: endDate,
      changed: true,
      clearError: true,
    );
  }

  Future<Result<void, Exception>> saveCurrent({
    required String tripStartDate,
    required String tripEndDate,
  }) async {
    if (!state.changed) return const Result.success(null);
    final tripStart = _strictDate(tripStartDate);
    final tripEnd = _strictDate(tripEndDate);
    final start = _strictDate(state.startDate);
    final end = _strictDate(state.endDate);
    if (tripStart == null || tripEnd == null || tripEnd.isBefore(tripStart)) {
      return Result.failure(Exception('여행 기간을 확인할 수 없습니다.'));
    }
    if (!state.followsTrip &&
        (start == null ||
            end == null ||
            end.isBefore(start) ||
            start.isBefore(tripStart) ||
            end.isAfter(tripEnd))) {
      return Result.failure(Exception('내 일정은 여행 기간 안에서 선택해 주세요.'));
    }
    final saver = _gateway.setMyPersonalItinerary;
    if (saver == null) {
      return Result.failure(Exception('개인 일정 저장 기능을 사용할 수 없습니다.'));
    }

    final generation = ++_generation;
    state = state.copyWith(saving: true, clearError: true);
    final result = await saver(
      tripId: arg,
      startDate: state.followsTrip ? null : state.startDate,
      endDate: state.followsTrip ? null : state.endDate,
    );
    if (generation != _generation) {
      return Result.failure(Exception('stale personal itinerary operation'));
    }
    Exception? failure;
    PersonalItineraryPreference? saved;
    result.when(
      success: (value) => saved = value,
      failure: (exception) => failure = exception,
    );
    if (failure != null) {
      state = state.copyWith(saving: false, error: '내 여행 날짜를 저장하지 못했어요.');
      return Result.failure(failure!);
    }
    state = state.copyWith(
      saving: false,
      preference: saved,
      followsTrip: saved!.followsTrip,
      startDate: saved!.startDate,
      endDate: saved!.endDate,
      clearDates: saved!.followsTrip,
      changed: false,
      clearError: true,
    );
    return const Result.success(null);
  }
}

DateTime? _strictDate(String? value) {
  if (value == null || value.length != 10) return null;
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return null;
  final normalized =
      '${parsed.year.toString().padLeft(4, '0')}-'
      '${parsed.month.toString().padLeft(2, '0')}-'
      '${parsed.day.toString().padLeft(2, '0')}';
  return normalized == value
      ? DateTime(parsed.year, parsed.month, parsed.day)
      : null;
}

String formatPersonalItineraryDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

final partialAttendanceControllerProvider = NotifierProvider.family<
  PartialAttendanceController,
  PartialAttendanceState,
  String
>(PartialAttendanceController.new);
