import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_models.dart' show ScheduleItem;
import 'package:moyeo/data/repositories/itinerary_repository.dart'
    show SavedScheduleMove;
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';

/// 검색 창에서 같은 후보를 다시 선택하면 첫 일정과 장소를 그대로 쓴다.
final class WishlistDraft {
  WishlistDraft({
    required this.scheduleId,
    required this.place,
    required this.title,
    required this.stopId,
  });

  final String scheduleId;
  final GooglePlaceSearchResult? place;
  final String title;
  final String? stopId;
  String? _placeId;
  int? _sortOrder;
}

final class GlobalItineraryState {
  const GlobalItineraryState({
    this.isLoading = false,
    this.isSaving = false,
    this.stops = const [],
    this.schedules = const [],
    this.scope = 'all',
    this.category = 'all',
    this.error,
  });

  final bool isLoading;
  final bool isSaving;
  final List<TripStop> stops;
  final List<GlobalSchedule> schedules;
  final String scope;
  final String category;
  final String? error;

  GlobalItineraryState copyWith({
    bool? isLoading,
    bool? isSaving,
    List<TripStop>? stops,
    List<GlobalSchedule>? schedules,
    String? scope,
    String? category,
    String? error,
    bool clearError = false,
  }) => GlobalItineraryState(
    isLoading: isLoading ?? this.isLoading,
    isSaving: isSaving ?? this.isSaving,
    stops: stops ?? this.stops,
    schedules: schedules ?? this.schedules,
    scope: scope ?? this.scope,
    category: category ?? this.category,
    error: clearError ? null : error ?? this.error,
  );
}

class GlobalItineraryController
    extends FamilyNotifier<GlobalItineraryState, String> {
  late GlobalItineraryGateway _gateway;
  int _generation = 0;
  final _movesDuringLoad = <String, ScheduleItem>{};

  @override
  GlobalItineraryState build(String arg) {
    _movesDuringLoad.clear();
    _gateway = ref.watch(globalItineraryGatewayProvider);
    ref.watch(currentUserProvider.select((user) => user?.id));
    final generation = ++_generation;
    ref.onDispose(() {
      if (_generation == generation) _generation++;
    });
    Future.microtask(() {
      if (_generation == generation) load();
    });
    return const GlobalItineraryState(isLoading: true);
  }

  void selectScope(String scope) {
    state = state.copyWith(scope: scope);
  }

  void selectCategory(String category) {
    state = state.copyWith(category: category);
  }

  void applyScheduleMove(Map<String, ScheduleItem> saved) {
    if (state.isLoading) _movesDuringLoad.addAll(saved);
    state = state.copyWith(
      schedules: [
        for (final item in state.schedules)
          saved[item.id]?.applyToCity(item) ?? item,
      ],
    );
  }

  Future<void> load() async {
    _movesDuringLoad.clear();
    final generation = ++_generation;
    state = state.copyWith(isLoading: true, clearError: true);
    final results = await Future.wait<Object>([
      _gateway.listStops(arg),
      _gateway.listSchedules(arg),
    ]);
    if (generation != _generation) return;

    final stopsResult = results[0] as Result<List<TripStop>, Exception>;
    final schedulesResult =
        results[1] as Result<List<GlobalSchedule>, Exception>;
    String? error;
    List<TripStop>? stops;
    List<GlobalSchedule>? schedules;
    stopsResult.when(
      success: (value) => stops = List.unmodifiable(value),
      failure: (exception) => error = exception.toString(),
    );
    schedulesResult.when(
      success:
          (value) =>
              schedules = List.unmodifiable([
                for (final item in value)
                  _movesDuringLoad[item.id]?.applyToCity(item) ?? item,
              ]),
      failure: (exception) => error ??= exception.toString(),
    );
    _movesDuringLoad.clear();
    state = state.copyWith(
      isLoading: false,
      stops: stops,
      schedules: schedules,
      error: error,
      clearError: error == null,
    );
  }

  Future<Result<void, Exception>> addWishlistPlace(WishlistDraft draft) async {
    final generation = ++_generation;
    state = state.copyWith(isSaving: true, clearError: true);
    final place = draft.place;
    final stopId = draft.stopId;
    final stop =
        stopId == null
            ? null
            : state.stops.where((item) => item.id == stopId).firstOrNull;
    if (draft._placeId == null && place != null && place.providerPlaceId != null) {
      final placeResult = await _gateway.createPlace(
        tripId: arg,
        name: place.name,
        address: place.address,
        latitude: place.latitude,
        longitude: place.longitude,
        category: place.category,
        memo: '',
        destinationId: stop?.destinationId,
        provider: place.provider,
        providerPlaceId: place.providerPlaceId!,
      );
      Exception? error;
      placeResult.when(
        success: (saved) => draft._placeId = saved.id,
        failure: (exception) => error = exception,
      );
      if (generation != _generation) {
        return Result.failure(Exception('stale itinerary operation'));
      }
      if (error != null) {
        state = state.copyWith(isSaving: false, error: '장소를 저장하지 못했어요.');
        return Result.failure(error!);
      }
    }
    final scheduleResult = await _gateway.createSchedule(
      scheduleId: draft.scheduleId,
      tripId: arg,
      title: draft.title,
      description: jsonEncode({
        'memo': place?.address ?? '',
        'links': <String>[],
        'category': place?.category ?? 'etc',
      }),
      sortOrder: draft._sortOrder ??= state.schedules.length + 1,
      status: 'wishlist',
      placeId: draft._placeId,
      stopId: stopId,
      localStartDate: null,
      localStartTime: null,
      timezone: null,
      localEndDate: null,
      localEndTime: null,
      endTimezone: null,
    );
    if (generation != _generation) {
      return Result.failure(Exception('stale itinerary operation'));
    }
    Exception? failure;
    scheduleResult.when(
      success:
          (saved) =>
              state = state.copyWith(
                isSaving: false,
                schedules: [
                  for (final item in state.schedules)
                    if (item.id != saved.id) item,
                  saved,
                ],
                clearError: true,
              ),
      failure: (error) {
        failure = error;
        state = state.copyWith(isSaving: false, error: '장소를 후보로 저장하지 못했어요.');
      },
    );
    return failure == null
        ? const Result.success(null)
        : Result.failure(failure!);
  }

  Future<Result<GlobalSchedule, Exception>> saveContext(
    ScheduleContextValue value,
  ) async {
    final generation = ++_generation;
    state = state.copyWith(isSaving: true, clearError: true);
    final result = await _gateway.saveScheduleContext(
      scheduleId: value.scheduleId,
      tripId: arg,
      stopId: value.stopId,
      departureStopId: value.departureStopId,
      arrivalStopId: value.arrivalStopId,
      localStartDate: value.localStartDate,
      localStartTime: value.localStartTime,
      timezone: value.timezone,
      localEndDate: value.localEndDate,
      localEndTime: value.localEndTime,
      endTimezone: value.endTimezone,
      status: value.status,
    );
    if (generation != _generation) {
      return Result.failure(Exception('stale itinerary operation'));
    }
    result.when(
      success: (saved) {
        final updated = [...state.schedules];
        final index = updated.indexWhere((item) => item.id == saved.id);
        if (index < 0) {
          updated.add(saved);
        } else {
          updated[index] = saved;
        }
        state = state.copyWith(
          isSaving: false,
          schedules: updated,
          clearError: true,
        );
      },
      failure: (error) {
        state = state.copyWith(isSaving: false, error: error.toString());
      },
    );
    return result;
  }
}

final globalItineraryControllerProvider = NotifierProvider.family<
  GlobalItineraryController,
  GlobalItineraryState,
  String
>(GlobalItineraryController.new);

/// Machine-consumed context payload shared by add, edit and wishlist-confirm.
/// Nullable date/time values are intentional and must not be replaced by a
/// fabricated midnight instant.
final class ScheduleContextValue {
  const ScheduleContextValue({
    required this.scheduleId,
    required this.status,
    this.stopId,
    this.departureStopId,
    this.arrivalStopId,
    this.localStartDate,
    this.localStartTime,
    this.timezone,
    this.localEndDate,
    this.localEndTime,
    this.endTimezone,
  });

  final String scheduleId;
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
}
