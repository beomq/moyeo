import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GlobalTripCreateState {
  const GlobalTripCreateState({
    this.title = '',
    this.startDate,
    this.endDate,
    this.currency = 'KRW',
    this.destinations = const [],
    this.destinationDates = const {},
    this.createdTripId,
    this.completedStopCount = 0,
    this.pendingDestinationId,
    this.saving = false,
    this.failure,
  });

  final String title;
  final String? startDate;
  final String? endDate;
  final String currency;
  final List<GlobalDestinationSelection> destinations;
  final Map<String, DestinationDateRange> destinationDates;
  final String? createdTripId;
  final int completedStopCount;
  final String? pendingDestinationId;
  final bool saving;
  final Exception? failure;

  String? get error => failure == null ? null : _message(failure!);

  bool get requiresLogin => switch (failure) {
    AuthSessionMissingException() || AuthInvalidJwtException() => true,
    AuthException(statusCode: '401') => true,
    AuthException(:final code) => const {
      'bad_jwt',
      'invalid_jwt',
      'session_expired',
      'session_not_found',
      'refresh_token_not_found',
      'refresh_token_already_used',
    }.contains(code),
    PostgrestException(:final code) => const {
      '401',
      'PGRST301',
      'PGRST302',
      'PGRST303',
    }.contains(code),
    _ => false,
  };

  Set<String> get invalidDestinationDateKeys {
    final overallStart = startDate;
    final overallEnd = endDate;
    if (overallStart == null || overallEnd == null) return const {};
    return {
      for (final selection in destinations)
        if (destinationDates[selection.key] case final dates?)
          if (dates.startDate.compareTo(overallStart) < 0 ||
              dates.endDate.compareTo(overallEnd) > 0)
            selection.key,
    };
  }

  bool get canSubmit =>
      title.trim().isNotEmpty &&
      startDate != null &&
      endDate != null &&
      currency.trim().isNotEmpty &&
      destinations.isNotEmpty &&
      invalidDestinationDateKeys.isEmpty &&
      !saving;

  GlobalTripCreateState copyWith({
    String? title,
    String? startDate,
    String? endDate,
    String? currency,
    List<GlobalDestinationSelection>? destinations,
    Map<String, DestinationDateRange>? destinationDates,
    String? createdTripId,
    int? completedStopCount,
    String? pendingDestinationId,
    bool? saving,
    Exception? failure,
    bool clearError = false,
    bool clearPending = false,
  }) => GlobalTripCreateState(
    title: title ?? this.title,
    startDate: startDate ?? this.startDate,
    endDate: endDate ?? this.endDate,
    currency: currency ?? this.currency,
    destinations: destinations ?? this.destinations,
    destinationDates: destinationDates ?? this.destinationDates,
    createdTripId: createdTripId ?? this.createdTripId,
    completedStopCount: completedStopCount ?? this.completedStopCount,
    pendingDestinationId:
        clearPending ? null : pendingDestinationId ?? this.pendingDestinationId,
    saving: saving ?? this.saving,
    failure: clearError ? null : failure ?? this.failure,
  );
}

class GlobalTripCreateController
    extends AutoDisposeNotifier<GlobalTripCreateState> {
  var _operation = 0;
  var _active = true;

  @override
  GlobalTripCreateState build() {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    _operation++;
    _active = true;
    ref.onDispose(() {
      _active = false;
      _operation++;
    });
    return GlobalTripCreateState(
      currency: _profileCurrency(viewer?.userId) ?? 'KRW',
    );
  }

  bool _isCurrent(int operation) => _active && operation == _operation;

  bool get _inputsLocked => state.createdTripId != null || state.saving;

  void setTitle(String value) {
    if (_inputsLocked) return;
    state = state.copyWith(title: value, clearError: true);
  }

  void setDates(DateTimeRangeValue range) {
    if (_inputsLocked) return;
    state = state.copyWith(
      startDate: _date(range.start),
      endDate: _date(range.end),
      clearError: true,
    );
  }

  void setDestinations(List<GlobalDestinationSelection> value) {
    if (_inputsLocked) return;
    final destinations = List<GlobalDestinationSelection>.of(value);
    final retainedKeys = destinations.map((selection) => selection.key).toSet();
    state = state.copyWith(
      destinations: destinations,
      destinationDates: {
        for (final entry in state.destinationDates.entries)
          if (retainedKeys.contains(entry.key)) entry.key: entry.value,
      },
      clearError: true,
    );
  }

  void setDestinationDates(String selectionKey, DateTimeRangeValue? range) {
    if (_inputsLocked ||
        !state.destinations.any((selection) => selection.key == selectionKey)) {
      return;
    }
    final dates = Map<String, DestinationDateRange>.of(state.destinationDates);
    if (range == null) {
      dates.remove(selectionKey);
    } else {
      dates[selectionKey] = DestinationDateRange(
        startDate: _date(range.start),
        endDate: _date(range.end),
      );
    }
    state = state.copyWith(destinationDates: dates, clearError: true);
  }

  Future<Result<String, Exception>> submit() async {
    if (state.saving) {
      return Result.failure(Exception('여행을 저장하고 있습니다.'));
    }
    if (!state.canSubmit) {
      final error = Exception(
        state.invalidDestinationDateKeys.isNotEmpty
            ? '전체 여행 기간을 벗어난 도시 체류 날짜를 수정해 주세요.'
            : '여행 제목, 전체 여행 날짜와 목적지를 모두 입력해 주세요.',
      );
      state = state.copyWith(failure: error);
      return Result.failure(error);
    }
    final operation = ++_operation;
    state = state.copyWith(saving: true, clearError: true);
    final gateway = ref.read(globalTripGatewayProvider);

    var tripId = state.createdTripId;
    if (tripId == null) {
      final currency = await _preferredBaseCurrency();
      if (!_isCurrent(operation)) return _accountChanged();
      state = state.copyWith(currency: currency);
      final first = state.destinations.first;
      final creation = await gateway.createTrip(
        title: state.title.trim(),
        startDate: state.startDate!,
        endDate: state.endDate!,
        country: first.countryName,
        city: first.city?.name ?? first.rawLabel ?? '',
        currency: currency,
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
      final dates = state.destinationDates[selection.key];
      final stop = await gateway.upsertStop(
        stopId: null,
        tripId: tripId!,
        destinationId: destinationId!,
        position: index,
        localStartDate: dates?.startDate,
        localEndDate: dates?.endDate,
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
    state = state.copyWith(saving: false, failure: error);
    if (!state.requiresLogin) {
      final action =
          state.createdTripId == null
              ? 'createTrip'
              : state.pendingDestinationId == null
              ? 'confirmDestination'
              : 'upsertStop';
      developer.log(
        '$action failed',
        name: 'GlobalTripCreateController',
        error: error,
      );
    }
    return Result.failure(error);
  }

  Future<String> _preferredBaseCurrency() async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null) return 'KRW';

    var currency = _profileCurrency(viewer.userId);
    if (currency == null) {
      await ref
          .read(profileViewModelProvider.notifier)
          .loadProfile(viewer.userId);
      currency = _profileCurrency(viewer.userId);
    }
    return _validCurrency(currency) ?? 'KRW';
  }

  String? _profileCurrency(String? userId) {
    if (userId == null) return null;
    return ref
        .read(profileViewModelProvider)
        .whenOrNull(
          success:
              (profile) => profile.id == userId ? profile.baseCurrency : null,
        );
  }
}

String? _validCurrency(String? value) {
  final currency = value?.trim().toUpperCase();
  if (currency == null || currency.length != 3) return null;
  return currency.codeUnits.every((unit) => unit >= 65 && unit <= 90)
      ? currency
      : null;
}

@immutable
class DestinationDateRange {
  const DestinationDateRange({required this.startDate, required this.endDate});

  final String startDate;
  final String endDate;

  @override
  bool operator ==(Object other) =>
      other is DestinationDateRange &&
      other.startDate == startDate &&
      other.endDate == endDate;

  @override
  int get hashCode => Object.hash(startDate, endDate);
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
