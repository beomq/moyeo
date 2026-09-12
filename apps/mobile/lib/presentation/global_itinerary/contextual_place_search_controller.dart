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
  final String? error;

  ContextualPlaceSearchState copyWith({
    String? stopId,
    bool clearStopId = false,
    bool? global,
    bool? loading,
    bool? saving,
    List<GooglePlaceSearchResult>? results,
    GooglePlaceSearchResult? pendingUnassigned,
    bool clearPendingUnassigned = false,
    String? error,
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
    final generation = ++_generation;
    ref.onDispose(() {
      if (_generation == generation) _generation++;
    });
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
    if (query.isEmpty) return;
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
      failure: (error) {
        state = state.copyWith(loading: false, error: error.toString());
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
    if (!belongsToSelectedScope(place)) {
      state = state.copyWith(pendingUnassigned: place, clearError: true);
      return false;
    }
    return _savePlace(place, state.stopId);
  }

  void cancelUnassignedReview() {
    state = state.copyWith(clearPendingUnassigned: true);
  }

  Future<bool> confirmUnassigned() async {
    final place = state.pendingUnassigned;
    if (place == null) return false;
    return _savePlace(place, null);
  }

  Future<bool> _savePlace(GooglePlaceSearchResult place, String? stopId) async {
    final callback = arg.onPlaceSelected;
    if (callback == null) return true;
    final generation = ++_generation;
    state = state.copyWith(saving: true, clearError: true);
    final result = await callback(place, stopId);
    if (generation != _generation) return false;
    var succeeded = false;
    result.when(
      success: (_) {
        succeeded = true;
        state = state.copyWith(
          saving: false,
          clearPendingUnassigned: true,
          clearError: true,
        );
      },
      failure: (error) {
        state = state.copyWith(saving: false, error: error.toString());
      },
    );
    return succeeded;
  }

  Future<bool> saveManual(String rawName) async {
    final name = rawName.trim();
    final callback = arg.onManualSave;
    if (name.isEmpty || callback == null) return false;
    final generation = ++_generation;
    state = state.copyWith(saving: true, clearError: true);
    final result = await callback(name, null);
    if (generation != _generation) return false;
    var succeeded = false;
    result.when(
      success: (_) {
        succeeded = true;
        state = state.copyWith(saving: false, clearError: true);
      },
      failure: (error) {
        state = state.copyWith(saving: false, error: error.toString());
      },
    );
    return succeeded;
  }
}

final contextualPlaceSearchControllerProvider = NotifierProvider.autoDispose
    .family<
      ContextualPlaceSearchController,
      ContextualPlaceSearchState,
      ContextualPlaceSearchArgs
    >(ContextualPlaceSearchController.new);
