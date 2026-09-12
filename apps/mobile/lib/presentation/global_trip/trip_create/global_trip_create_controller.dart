import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

class GlobalTripCreateState {
  const GlobalTripCreateState({
    this.title = '',
    this.startDate,
    this.endDate,
    this.currency = 'KRW',
    this.destinations = const [],
    this.createdTripId,
    this.completedStopCount = 0,
    this.pendingDestinationId,
    this.saving = false,
    this.error,
  });

  final String title;
  final String? startDate;
  final String? endDate;
  final String currency;
  final List<GlobalDestinationSelection> destinations;
  final String? createdTripId;
  final int completedStopCount;
  final String? pendingDestinationId;
  final bool saving;
  final String? error;

  bool get canSubmit =>
      title.trim().isNotEmpty &&
      startDate != null &&
      endDate != null &&
      currency.trim().isNotEmpty &&
      destinations.isNotEmpty &&
      !saving;

  GlobalTripCreateState copyWith({
    String? title,
    String? startDate,
    String? endDate,
    String? currency,
    List<GlobalDestinationSelection>? destinations,
    String? createdTripId,
    int? completedStopCount,
    String? pendingDestinationId,
    bool? saving,
    String? error,
    bool clearError = false,
    bool clearPending = false,
  }) => GlobalTripCreateState(
    title: title ?? this.title,
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    currency: currency ?? this.currency,
    destinations: destinations ?? this.destinations,
    createdTripId: createdTripId ?? this.createdTripId,
    completedStopCount: completedStopCount ?? this.completedStopCount,
    pendingDestinationId:
        clearPending ? null : pendingDestinationId ?? this.pendingDestinationId,
    saving: saving ?? this.saving,
    error: clearError ? null : error ?? this.error,
  );
}

class GlobalTripCreateController
    extends AutoDisposeNotifier<GlobalTripCreateState> {
  var _operation = 0;
  var _active = true;

  @override
  GlobalTripCreateState build() {
    ref.watch(currentWorkspaceViewerProvider);
    _operation++;
    _active = true;
    ref.onDispose(() {
      _active = false;
      _operation++;
    });
    return const GlobalTripCreateState();
  }

  bool _isCurrent(int operation) => _active && operation == _operation;

  void setTitle(String value) =>
      state = state.copyWith(title: value, clearError: true);
  void setCurrency(String value) =>
      state = state.copyWith(currency: value.toUpperCase(), clearError: true);
  void setDates(DateTimeRangeValue range) =>
      state = state.copyWith(
        startDate: _date(range.start),
        endDate: _date(range.end),
        clearError: true,
      );
  void setDestinations(List<GlobalDestinationSelection> value) =>
      state = state.copyWith(destinations: List.of(value), clearError: true);

  Future<Result<String, Exception>> submit() async {
    if (!state.canSubmit) {
      final error = Exception('여행 제목, 전체 여행 날짜와 목적지를 모두 입력해 주세요.');
      state = state.copyWith(error: _message(error));
      return Result.failure(error);
    }
    final operation = ++_operation;
    state = state.copyWith(saving: true, clearError: true);
    final gateway = ref.read(globalTripGatewayProvider);

    var tripId = state.createdTripId;
    if (tripId == null) {
      final first = state.destinations.first;
      final creation = await gateway.createTrip(
        title: state.title.trim(),
        startDate: state.startDate!,
        endDate: state.endDate!,
        country: first.countryName,
        city: first.city?.name ?? first.rawLabel ?? '',
        currency: state.currency.trim(),
      );
      if (!_isCurrent(operation)) return _accountChanged();
      Exception? creationError;
      creation.when(
        success: (value) {
          tripId = value;
          state = state.copyWith(createdTripId: value);
        },
        failure: (error) => creationError = error,
      );
      if (creationError != null) return _fail(creationError!);
    }

    while (state.completedStopCount < state.destinations.length) {
      final index = state.completedStopCount;
      final selection = state.destinations[index];
      var destinationId = state.pendingDestinationId;
      if (destinationId == null) {
        Exception? confirmationError;
        final confirmation = await gateway.confirmDestination(
          tripId: tripId!,
          selection: selection,
        );
        if (!_isCurrent(operation)) return _accountChanged();
        confirmation.when(
          success: (confirmedId) {
            destinationId = confirmedId;
            state = state.copyWith(pendingDestinationId: confirmedId);
          },
          failure: (error) => confirmationError = error,
        );
        if (confirmationError != null) return _fail(confirmationError!);
      }

      Exception? stopError;
      final stop = await gateway.upsertStop(
        stopId: null,
        tripId: tripId!,
        destinationId: destinationId!,
        position: index,
        localStartDate: null,
        localEndDate: null,
        timezone: selection.timezone,
      );
      if (!_isCurrent(operation)) return _accountChanged();
      stop.when(success: (_) {}, failure: (error) => stopError = error);
      if (stopError != null) return _fail(stopError!);
      state = state.copyWith(completedStopCount: index + 1, clearPending: true);
    }

    state = state.copyWith(saving: false, clearError: true);
    return Result.success(tripId!);
  }

  Result<String, Exception> _accountChanged() =>
      Result.failure(Exception('로그인 사용자가 변경되었습니다.'));

  Result<String, Exception> _fail(Exception error) {
    state = state.copyWith(saving: false, error: _message(error));
    return Result.failure(error);
  }
}

class DateTimeRangeValue {
  const DateTimeRangeValue(this.start, this.end);
  final DateTime start;
  final DateTime end;
}

String _date(DateTime value) =>
    '${value.year}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
String _message(Exception error) =>
    error.toString().replaceFirst('Exception: ', '');

final globalTripCreateControllerProvider = AutoDisposeNotifierProvider<
  GlobalTripCreateController,
  GlobalTripCreateState
>(GlobalTripCreateController.new);
