import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class ScheduleSetupStore {
  Future<bool> isPersonalSetupComplete({
    required String userId,
    required String tripId,
  });
  Future<void> setPersonalSetupComplete({
    required String userId,
    required String tripId,
  });
}

final class SharedPreferencesScheduleSetupStore implements ScheduleSetupStore {
  const SharedPreferencesScheduleSetupStore(this._preferences);
  final SharedPreferences _preferences;
  static const _prefix = 'schedule_setup.personal.v1';

  static String preferenceKey({
    required String userId,
    required String tripId,
  }) {
    final identity = base64Url.encode(utf8.encode(userId));
    final trip = base64Url.encode(utf8.encode(tripId));
    return '$_prefix.$identity.$trip';
  }

  @override
  Future<bool> isPersonalSetupComplete({
    required String userId,
    required String tripId,
  }) async =>
      _preferences.getBool(preferenceKey(userId: userId, tripId: tripId)) ==
      true;

  @override
  Future<void> setPersonalSetupComplete({
    required String userId,
    required String tripId,
  }) async {
    final saved = await _preferences.setBool(
      preferenceKey(userId: userId, tripId: tripId),
      true,
    );
    if (!saved) throw StateError('개인 일정 설정 상태를 저장하지 못했습니다.');
  }
}

final scheduleSetupStoreProvider = FutureProvider<ScheduleSetupStore>((
  ref,
) async {
  final preferences = await SharedPreferences.getInstance();
  return SharedPreferencesScheduleSetupStore(preferences);
});

final class ScheduleSetupState {
  const ScheduleSetupState({
    this.loading = false,
    this.saving = false,
    this.cityPeriodComplete,
    this.personalComplete,
    this.personalHasOverride = false,
    this.error,
  });

  final bool loading;
  final bool saving;
  final bool? cityPeriodComplete;
  final bool? personalComplete;
  final bool personalHasOverride;
  final String? error;

  bool get showCityPeriodPrompt =>
      !loading && error == null && cityPeriodComplete == false;
  bool get showPersonalPrompt =>
      !loading && error == null && personalComplete == false;

  ScheduleSetupState copyWith({
    bool? loading,
    bool? saving,
    bool? cityPeriodComplete,
    bool? personalComplete,
    bool? personalHasOverride,
    String? error,
    bool clearError = false,
  }) => ScheduleSetupState(
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    cityPeriodComplete: cityPeriodComplete ?? this.cityPeriodComplete,
    personalComplete: personalComplete ?? this.personalComplete,
    personalHasOverride: personalHasOverride ?? this.personalHasOverride,
    error: clearError ? null : error ?? this.error,
  );
}

class ScheduleSetupController
    extends FamilyNotifier<ScheduleSetupState, String> {
  late GlobalItineraryGateway _gateway;
  String? _userId;
  int _generation = 0;

  @override
  ScheduleSetupState build(String arg) {
    _gateway = ref.watch(globalItineraryGatewayProvider);
    _userId = ref.watch(currentUserProvider.select((user) => user?.id));
    final generation = ++_generation;
    var visible = true;
    ref.onCancel(() => visible = false);
    ref.onResume(() {
      visible = true;
      Future.microtask(() {
        if (visible && _generation == generation) load();
      });
    });
    ref.onDispose(() {
      if (_generation == generation) _generation++;
    });
    Future.microtask(() {
      if (visible && _generation == generation) load();
    });
    return const ScheduleSetupState(loading: true);
  }

  Future<void> load() async {
    final generation = ++_generation;
    final userId = _userId;
    state = const ScheduleSetupState(loading: true);

    bool locallyComplete = false;
    try {
      if (userId != null) {
        final store = await ref.read(scheduleSetupStoreProvider.future);
        locallyComplete = await store.isPersonalSetupComplete(
          userId: userId,
          tripId: arg,
        );
      }
    } catch (error) {
      if (generation != _generation) return;
      state = ScheduleSetupState(error: error.toString());
      return;
    }

    if (generation != _generation) return;
    final preferenceLoader = _gateway.getMyPersonalItinerary;
    final shared = tripStopsProvider(arg);
    final results = await Future.wait<Object>([
      ref.exists(shared) ? ref.read(shared) : _gateway.listStops(arg),
      if (userId != null && !locallyComplete && preferenceLoader != null)
        preferenceLoader(arg),
    ]);
    if (generation != _generation) return;

    List<TripStop>? stops;
    PersonalItineraryPreference? preference;
    Exception? failure;
    (results[0] as Result<List<TripStop>, Exception>).when(
      success: (value) => stops = value,
      failure: (error) => failure = error,
    );
    if (results.length > 1) {
      (results[1] as Result<PersonalItineraryPreference?, Exception>).when(
        success: (value) => preference = value,
        failure: (error) => failure ??= error,
      );
    }
    if (failure != null || stops == null) {
      state = ScheduleSetupState(error: failure.toString());
      return;
    }

    final hasOverride = preference != null && !preference!.followsTrip;
    final hasPersistedChoice = preference != null;
    if (generation != _generation) return;
    if (failure != null) {
      state = ScheduleSetupState(error: failure.toString());
      return;
    }
    state = ScheduleSetupState(
      cityPeriodComplete: cityPeriodSetupIsComplete(stops!),
      personalComplete:
          userId == null ? null : locallyComplete || hasPersistedChoice,
      personalHasOverride: hasOverride,
    );
  }

  Future<void> confirmPersonalMatchesTrip() async {
    if (state.loading || state.saving || state.personalHasOverride) return;
    final saver = _gateway.setMyPersonalItinerary;
    if (_userId != null && saver != null) {
      final generation = _generation;
      state = state.copyWith(saving: true, clearError: true);
      final result = await saver(tripId: arg, startDate: null, endDate: null);
      if (generation != _generation) return;
      Exception? failure;
      result.when(success: (_) {}, failure: (error) => failure = error);
      if (failure != null) {
        state = state.copyWith(saving: false, error: failure.toString());
        return;
      }
    }
    await _persistPersonalCompletion();
  }

  Future<void> markPersonalScheduleChanged() => _persistPersonalCompletion();

  Future<void> _persistPersonalCompletion() async {
    final userId = _userId;
    if (userId == null) return;
    final generation = _generation;
    state = state.copyWith(saving: true, clearError: true);
    try {
      final store = await ref.read(scheduleSetupStoreProvider.future);
      await store.setPersonalSetupComplete(userId: userId, tripId: arg);
      if (generation != _generation) return;
      state = state.copyWith(
        saving: false,
        personalComplete: true,
        clearError: true,
      );
    } catch (error) {
      if (generation != _generation) return;
      state = state.copyWith(saving: false, error: error.toString());
    }
  }
}

final scheduleSetupControllerProvider = NotifierProvider.family<
  ScheduleSetupController,
  ScheduleSetupState,
  String
>(ScheduleSetupController.new);

bool cityPeriodSetupIsComplete(List<TripStop> stops) {
  if (stops.isEmpty) return false;
  return stops.every((stop) {
    final start = _strictDate(stop.localStartDate);
    final end = _strictDate(stop.localEndDate);
    return start != null && end != null && !end.isBefore(start);
  });
}

DateTime? _strictDate(String? value) {
  if (value == null ||
      value.length != 10 ||
      value[4] != '-' ||
      value[7] != '-' ||
      int.tryParse(value.substring(0, 4)) == null ||
      int.tryParse(value.substring(5, 7)) == null ||
      int.tryParse(value.substring(8, 10)) == null) {
    return null;
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null ||
      parsed.year.toString().padLeft(4, '0') != value.substring(0, 4) ||
      parsed.month.toString().padLeft(2, '0') != value.substring(5, 7) ||
      parsed.day.toString().padLeft(2, '0') != value.substring(8, 10)) {
    return null;
  }
  return parsed;
}
