import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';

final class ContextualPlaceSearchArgs {
  const ContextualPlaceSearchArgs({
    required this.tripId,
    required this.stops,
    this.initialStopId,
    this.onPlaceSelected,
    this.onManualSave,
  });

  final String tripId;
  final List<TripStop> stops;
  final String? initialStopId;
  final Future<Result<void, Exception>> Function(
    GooglePlaceSearchResult place,
    String? stopId,
  )?
  onPlaceSelected;
  final Future<Result<void, Exception>> Function(String name, String? stopId)?
  onManualSave;
}

enum PlaceSearchFailure { search, save }

final class ContextualPlaceSearchState {
  const ContextualPlaceSearchState({
    this.stopId,
    this.global = false,
    this.loading = false,
    this.saving = false,
    this.results = const [],
    this.pendingUnassigned,
    this.error,
  });

  final String? stopId;
  final bool global;
  final bool loading;
  final bool saving;
  final List<GooglePlaceSearchResult> results;
  final GooglePlaceSearchResult? pendingUnassigned;
  final PlaceSearchFailure? error;

  ContextualPlaceSearchState copyWith({
    String? stopId,
    bool clearStopId = false,
    bool? global,
    bool? loading,
    bool? saving,
    List<GooglePlaceSearchResult>? results,
    GooglePlaceSearchResult? pendingUnassigned,
    bool clearPendingUnassigned = false,
    PlaceSearchFailure? error,
    bool clearError = false,
  }) => ContextualPlaceSearchState(
    stopId: clearStopId ? null : stopId ?? this.stopId,
    global: global ?? this.global,
    loading: loading ?? this.loading,
    saving: saving ?? this.saving,
    results: results ?? this.results,
    pendingUnassigned:
        clearPendingUnassigned
            ? null
            : pendingUnassigned ?? this.pendingUnassigned,
    error: clearError ? null : error ?? this.error,
  );
}

class ContextualPlaceSearchController
    extends
        AutoDisposeFamilyNotifier<
          ContextualPlaceSearchState,
          ContextualPlaceSearchArgs
        > {
  late GlobalItineraryGateway _gateway;
  int _generation = 0;

  @override
  ContextualPlaceSearchState build(ContextualPlaceSearchArgs arg) {
    _gateway = ref.watch(globalItineraryGatewayProvider);
    ref.watch(currentUserProvider.select((user) => user?.id));
    _generation++;
    ref.onDispose(() => _generation++);
    final initial =
        arg.initialStopId != null &&
                arg.stops.any((stop) => stop.id == arg.initialStopId)
            ? arg.initialStopId
            : arg.stops.firstOrNull?.id;
    return ContextualPlaceSearchState(stopId: initial);
  }

  TripStop? get selectedStop =>
      arg.stops.where((stop) => stop.id == state.stopId).firstOrNull;

  void selectStop(String stopId) {
    if (state.saving) return;
    _generation++;
    state = state.copyWith(
      stopId: stopId,
      global: false,
      loading: false,
      clearPendingUnassigned: true,
      clearError: true,
    );
  }

  void selectGlobal() {
    if (state.saving) return;
    _generation++;
    state = state.copyWith(
      global: true,
      loading: false,
      clearPendingUnassigned: true,
      clearError: true,
    );
  }

  Future<void> search(String rawQuery) async {
    final query = rawQuery.trim();
    if (state.saving || query.isEmpty) return;
    final generation = ++_generation;
    final stop = selectedStop;
    state = state.copyWith(
      loading: true,
      clearError: true,
      clearPendingUnassigned: true,
    );
    final result = await _gateway.searchGooglePlaces(
      query: query,
      context: GoogleSearchContext(
        tripId: arg.tripId,
        stopId: state.global ? null : stop?.id,
        cityId: state.global ? null : stop?.destination?.cityId,
      ),
    );
    if (generation != _generation) return;
    result.when(
      success: (items) {
        state = state.copyWith(
          loading: false,
          results: List.unmodifiable(items),
          clearError: true,
        );
      },
      failure: (_) {
        state = state.copyWith(loading: false, error: PlaceSearchFailure.search);
      },
    );
  }

  bool belongsToSelectedScope(GooglePlaceSearchResult place) {
    final stop = selectedStop;
    if (state.global || stop == null) return false;
    final context = place.searchContext;
    if (context?.stopId != null) return context!.stopId == state.stopId;
    final cityId = stop.destination?.cityId;
    return cityId != null && context?.cityId == cityId;
  }

  Future<bool> select(GooglePlaceSearchResult place) async {
    if (state.saving) return false;
    if (!belongsToSelectedScope(place)) {
      state = state.copyWith(pendingUnassigned: place, clearError: true);
      return false;
    }
    return _savePlace(place, state.stopId);
  }

  void cancelUnassignedReview() {
    if (state.saving) return;
    state = state.copyWith(clearPendingUnassigned: true);
  }

  Future<bool> confirmUnassigned() async {
    final place = state.pendingUnassigned;
    if (place == null || state.saving) return false;
    return _savePlace(place, null);
  }

  Future<bool> _savePlace(GooglePlaceSearchResult place, String? stopId) async {
    final callback = arg.onPlaceSelected;
    if (callback == null) return true;
    return _save(() => callback(place, stopId));
  }

  Future<bool> saveManual(String rawName) async {
    final name = rawName.trim();
    final callback = arg.onManualSave;
    if (state.saving || name.isEmpty || callback == null) return false;
    return _save(() => callback(name, null));
  }

  // 저장이 끝날 때까지 새 검색이나 범위 변경으로 응답을 무효화하지 않는다.
  Future<bool> _save(Future<Result<void, Exception>> Function() write) async {
    final generation = ++_generation;
    state = state.copyWith(loading: false, saving: true, clearError: true);
    final result = await write();
    if (generation != _generation) return false;
    final saved = result is Success;
    state = state.copyWith(
      saving: false,
      clearPendingUnassigned: saved,
      clearError: saved,
      error: saved ? null : PlaceSearchFailure.save,
    );
    return saved;
  }
}

final contextualPlaceSearchControllerProvider = NotifierProvider.autoDispose
    .family<
      ContextualPlaceSearchController,
      ContextualPlaceSearchState,
      ContextualPlaceSearchArgs
    >(ContextualPlaceSearchController.new);
