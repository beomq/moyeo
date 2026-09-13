import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/util/country_name.dart';
import 'package:moyeo/data/models/personal_visit.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/personal_history/personal_history_gateway.dart';
import 'package:moyeo/presentation/personal_history/personal_history_state.dart';
import 'package:uuid/uuid.dart';

final personalHistoryViewerIdProvider = Provider<String?>((ref) {
  return ref.watch(currentWorkspaceViewerProvider)?.userId;
});

final personalHistoryAccountKeyProvider = Provider<Object?>((ref) {
  final viewer = ref.watch(currentWorkspaceViewerProvider);
  return (viewer?.userId, viewer?.generation);
});

final personalHistoryControllerProvider = AutoDisposeNotifierProvider<
  PersonalHistoryController,
  PersonalHistoryState
>(PersonalHistoryController.new);

class PersonalHistoryController
    extends AutoDisposeNotifier<PersonalHistoryState> {
  var _request = 0;
  var _active = true;
  final _quickDeleteKeys = <String, String>{};

  @override
  PersonalHistoryState build() {
    ref.watch(personalHistoryAccountKeyProvider);
    _active = true;
    ref.onDispose(() {
      _active = false;
      _request++;
    });
    Future.microtask(load);
    return const PersonalHistoryState();
  }

  Future<void> load() async {
    if (!_active) return;
    final request = ++_request;
    state = state.copyWith(
      status: PersonalHistoryLoadStatus.loading,
      clearError: true,
    );
    final gateway = ref.read(personalHistoryGatewayProvider);
    final quickResult = await gateway.listQuickCityVisits();
    if (request != _request) return;
    List<PersonalQuickCityVisit> quickVisits = const [];
    Exception? quickError;
    quickResult.when(
      success: (value) => quickVisits = value,
      failure: (error) => quickError = error,
    );
    if (quickError != null) {
      state = PersonalHistoryState(
        status: PersonalHistoryLoadStatus.error,
        errorMessage: _message(quickError!),
      );
      return;
    }
    final journeysResult = await gateway.listJourneys();
    await journeysResult.when(
      success: (journeys) async {
        final items = <PersonalHistoryItem>[];
        for (final journey in journeys) {
          final result = await gateway.listDestinations(journey.id);
          var failed = false;
          result.when(
            success:
                (destinations) => items.add(
                  PersonalHistoryItem(
                    journey: journey,
                    destinations: destinations,
                  ),
                ),
            failure: (_) => failed = true,
          );
          if (failed) {
            if (request == _request) {
              state = const PersonalHistoryState(
                status: PersonalHistoryLoadStatus.error,
                errorMessage: '방문 목적지를 불러오지 못했어요.',
              );
            }
            return;
          }
        }
        if (request == _request) {
          state = PersonalHistoryState(
            status: PersonalHistoryLoadStatus.data,
            items: items,
            quickVisits: quickVisits,
          );
        }
      },
      failure: (error) async {
        if (request == _request) {
          state = PersonalHistoryState(
            status: PersonalHistoryLoadStatus.error,
            errorMessage: _message(error),
          );
        }
      },
    );
  }

  Future<bool> deleteQuick(String cityId) async {
    if (!_active || state.deletingJourneyId != null) return false;
    final request = ++_request;
    state = state.copyWith(deletingJourneyId: cityId, clearError: true);
    var deleted = false;
    final result = await ref
        .read(personalHistoryGatewayProvider)
        .setQuickCityVisitCount(
          cityId: cityId,
          count: 0,
          idempotencyKey: _quickDeleteKeys.putIfAbsent(
            cityId,
            () => const Uuid().v4(),
          ),
        );
    if (!_active || request != _request) return false;
    result.when(
      success: (value) => deleted = value,
      failure:
          (error) =>
              state = state.copyWith(
                errorMessage: _message(error),
                clearDeleting: true,
              ),
    );
    if (deleted) {
      _quickDeleteKeys.remove(cityId);
      await load();
    }
    return deleted;
  }

  Future<bool> delete(String journeyId) async {
    if (!_active || state.deletingJourneyId != null) return false;
    final request = ++_request;
    state = state.copyWith(deletingJourneyId: journeyId, clearError: true);
    var deleted = false;
    final result = await ref
        .read(personalHistoryGatewayProvider)
        .deleteVisit(journeyId);
    if (!_active || request != _request) return false;
    result.when(
      success: (value) => deleted = value,
      failure: (error) {
        state = state.copyWith(
          errorMessage: _message(error),
          clearDeleting: true,
        );
      },
    );
    if (deleted) await load();
    if (!deleted && state.deletingJourneyId != null) {
      state = state.copyWith(clearDeleting: true);
    }
    return deleted;
  }
}

final manualVisitControllerProvider =
    AutoDisposeNotifierProvider<ManualVisitController, ManualVisitState>(
      ManualVisitController.new,
    );

class ManualVisitController extends AutoDisposeNotifier<ManualVisitState> {
  static const _uuid = Uuid();
  String _idempotencyKey = _uuid.v4();
  PersonalVisitJourney? _journey;
  PersonalQuickCityVisit? _quickVisit;
  var _initializedId = '';
  var _duplicateCheckFailed = false;
  var _operation = 0;
  var _active = true;

  PersonalVisitJourney? get journey => _journey;

  void initializeQuick(PersonalQuickCityVisit visit) {
    if (_initializedId == 'quick:${visit.cityId}') return;
    _initializedId = 'quick:${visit.cityId}';
    _quickVisit = visit;
    state = ManualVisitState(
      status: ManualVisitSaveStatus.ready,
      destinations: [
        PersonalHistoryDestinationSelection(
          countryIso2: visit.countryIso2,
          countryName: koreanCountryName(visit.countryIso2),
          cityId: visit.cityId,
          cityName: visit.cityName,
          timezone: visit.timezone,
        ),
      ],
    );
  }

  @override
  ManualVisitState build() {
    ref.watch(personalHistoryAccountKeyProvider);
    _active = true;
    ref.onDispose(() {
      _active = false;
      _operation++;
    });
    return const ManualVisitState();
  }

  bool _isCurrent(int operation) => _active && operation == _operation;

  void setPrecision(PersonalVisitDatePrecision value) {
    if (state.isSubmitting || _journey?.isImported == true) return;
    state = state.copyWith(
      status: ManualVisitSaveStatus.ready,
      precision: value,
      clearValidation: true,
      clearError: true,
      clearDuplicate: true,
    );
  }

  void setStartInput(String value) {
    if (state.isSubmitting || _journey?.isImported == true) return;
    state = state.copyWith(
      startInput: value,
      clearValidation: true,
      clearError: true,
    );
  }

  void setEndInput(String value) {
    if (state.isSubmitting || _journey?.isImported == true) return;
    state = state.copyWith(
      endInput: value,
      clearValidation: true,
      clearError: true,
    );
  }

  Future<void> initialize(
    PersonalVisitJourney? journey, {
    String? journeyId,
  }) async {
    if (!_active) return;
    final identity = journey?.id ?? journeyId ?? 'new';
    if (_initializedId == identity &&
        state.status != ManualVisitSaveStatus.error) {
      return;
    }
    final operation = ++_operation;
    _initializedId = identity;
    _journey = journey;
    if (_journey == null && journeyId != null) {
      final journeysResult =
          await ref.read(personalHistoryGatewayProvider).listJourneys();
      if (!_isCurrent(operation)) return;
      Exception? lookupError;
      journeysResult.when(
        success: (journeys) {
          for (final candidate in journeys) {
            if (candidate.id == journeyId) _journey = candidate;
          }
        },
        failure: (error) => lookupError = error,
      );
      if (lookupError != null) {
        state = ManualVisitState(
          status: ManualVisitSaveStatus.error,
          errorMessage: _message(lookupError!),
        );
        return;
      }
      if (_journey == null) {
        state = const ManualVisitState(
          status: ManualVisitSaveStatus.error,
          errorMessage: '방문 기록을 찾을 수 없어요.',
        );
        return;
      }
    }
    if (_journey == null) {
      state = const ManualVisitState(status: ManualVisitSaveStatus.ready);
      return;
    }
    final period = _journey!.period;
    state = ManualVisitState(
      status: ManualVisitSaveStatus.loading,
      journey: _journey,
      precision: period.precision,
      startInput: _periodInput(period, start: true),
      endInput: _periodInput(period, start: false),
    );
    final result = await ref
        .read(personalHistoryGatewayProvider)
        .listDestinations(_journey!.id);
    if (!_isCurrent(operation)) return;
    result.when(
      success: (destinations) {
        state = state.copyWith(
          status: ManualVisitSaveStatus.ready,
          loadedDestinations: destinations,
          destinations: destinations
              .map(
                (item) => PersonalHistoryDestinationSelection(
                  countryIso2: item.countryIso2,
                  countryName: koreanCountryName(item.countryIso2),
                  cityId: item.cityId,
                  cityName: item.cityName,
                  timezone: item.timezone,
                ),
              )
              .toList(growable: false),
          clearError: true,
        );
      },
      failure: (error) {
        state = state.copyWith(
          status: ManualVisitSaveStatus.error,
          errorMessage: _message(error),
        );
      },
    );
  }

  void setDestinations(List<PersonalHistoryDestinationSelection> value) {
    if (_journey?.isImported == true || state.isSubmitting) return;
    state = state.copyWith(
      status: ManualVisitSaveStatus.ready,
      destinations: List.unmodifiable(value),
      clearValidation: true,
      clearError: true,
      clearDuplicate: true,
    );
  }

  void dismissDuplicate() {
    state = state.copyWith(
      status: ManualVisitSaveStatus.ready,
      clearDuplicate: true,
    );
  }

  Future<bool> save({bool addAnyway = false}) async {
    if (state.isSubmitting || _journey?.isImported == true) return false;
    late PersonalVisitPeriod period;
    try {
      period = _parsePeriod(state.precision, state.startInput, state.endInput);
    } on FormatException catch (error) {
      state = state.copyWith(
        status: ManualVisitSaveStatus.error,
        validationMessage: error.message.toString(),
        clearError: true,
      );
      return false;
    }
    if (state.destinations.isEmpty) {
      state = state.copyWith(
        status: ManualVisitSaveStatus.error,
        validationMessage: '방문 목적지를 하나 이상 선택해 주세요.',
        clearError: true,
      );
      return false;
    }
    final operation = ++_operation;

    if (!addAnyway && _journey == null && _quickVisit == null) {
      _duplicateCheckFailed = false;
      final duplicate = await _findDuplicate(period, operation);
      if (!_isCurrent(operation) || _duplicateCheckFailed) return false;
      if (duplicate != null) {
        state = state.copyWith(
          status: ManualVisitSaveStatus.duplicate,
          duplicate: duplicate,
          clearValidation: true,
          clearError: true,
        );
        return false;
      }
    }

    state = state.copyWith(
      status: ManualVisitSaveStatus.saving,
      clearValidation: true,
      clearError: true,
      clearDuplicate: true,
    );
    final gateway = ref.read(personalHistoryGatewayProvider);
    final inputs = state.destinations.map((item) => item.toInput()).toList();
    final result =
        _quickVisit != null
            ? await gateway.convertQuickCityVisit(
              cityId: _quickVisit!.cityId,
              title: null,
              period: period,
              idempotencyKey: _idempotencyKey,
            )
            : _journey == null
            ? await gateway.createManualVisit(
              title: null,
              period: period,
              destinations: inputs,
              idempotencyKey: _idempotencyKey,
            )
            : await gateway.updateManualVisit(
              journeyId: _journey!.id,
              title: null,
              period: period,
              destinations: inputs,
              idempotencyKey: _idempotencyKey,
            );
    if (!_isCurrent(operation)) return false;
    var saved = false;
    result.when(
      success: (_) {
        saved = true;
        _idempotencyKey = _uuid.v4();
        state = state.copyWith(
          status: ManualVisitSaveStatus.success,
          clearValidation: true,
          clearError: true,
          clearDuplicate: true,
        );
        ref.invalidate(personalHistoryControllerProvider);
      },
      failure: (error) {
        state = state.copyWith(
          status: ManualVisitSaveStatus.error,
          errorMessage: _message(error),
        );
      },
    );
    return saved;
  }

  Future<bool> deleteCurrent() async {
    final journey = _journey;
    if (journey == null || state.isSubmitting) return false;
    final operation = ++_operation;
    state = state.copyWith(
      status: ManualVisitSaveStatus.saving,
      clearValidation: true,
      clearError: true,
      clearDuplicate: true,
    );
    var deleted = false;
    final result = await ref
        .read(personalHistoryGatewayProvider)
        .deleteVisit(journey.id);
    if (!_isCurrent(operation)) return false;
    result.when(
      success: (value) => deleted = value,
      failure: (error) {
        state = state.copyWith(
          status: ManualVisitSaveStatus.error,
          errorMessage: _message(error),
        );
      },
    );
    if (deleted) {
      state = state.copyWith(
        status: ManualVisitSaveStatus.ready,
        clearError: true,
      );
      ref.invalidate(personalHistoryControllerProvider);
    } else if (state.status == ManualVisitSaveStatus.saving) {
      state = state.copyWith(
        status: ManualVisitSaveStatus.error,
        errorMessage: '방문 기록을 삭제하지 못했어요.',
      );
    }
    return deleted;
  }

  Future<PersonalVisitJourney?> _findDuplicate(
    PersonalVisitPeriod period,
    int operation,
  ) async {
    final gateway = ref.read(personalHistoryGatewayProvider);
    final journeysResult = await gateway.listJourneys();
    if (!_isCurrent(operation)) return null;
    List<PersonalVisitJourney> journeys = const [];
    journeysResult.when(
      success: (value) => journeys = value,
      failure: (error) {
        _duplicateCheckFailed = true;
        state = state.copyWith(
          status: ManualVisitSaveStatus.error,
          errorMessage: _message(error),
        );
      },
    );
    if (_duplicateCheckFailed) return null;
    final desired = state.destinations.map((item) => item.identity).toSet();
    for (final journey in journeys) {
      if (!_samePeriod(journey.period, period)) continue;
      final destinationsResult = await gateway.listDestinations(journey.id);
      if (!_isCurrent(operation)) return null;
      List<PersonalVisitDestination> destinations = const [];
      destinationsResult.when(
        success: (value) => destinations = value,
        failure: (error) {
          _duplicateCheckFailed = true;
          state = state.copyWith(
            status: ManualVisitSaveStatus.error,
            errorMessage: _message(error),
          );
        },
      );
      if (_duplicateCheckFailed) return null;
      final candidate =
          destinations
              .map((item) => '${item.countryIso2}:${item.cityId ?? ''}')
              .toSet();
      if (candidate.length == desired.length &&
          candidate.containsAll(desired)) {
        return journey;
      }
    }
    return null;
  }
}

final confirmTripVisitControllerProvider = AutoDisposeNotifierProviderFamily<
  ConfirmTripVisitController,
  ConfirmTripVisitState,
  String
>(ConfirmTripVisitController.new);

class ConfirmTripVisitController
    extends AutoDisposeFamilyNotifier<ConfirmTripVisitState, String> {
  static const _uuid = Uuid();
  String _idempotencyKey = _uuid.v4();
  late String _tripId;
  var _request = 0;
  var _active = true;

  @override
  ConfirmTripVisitState build(String arg) {
    _tripId = arg;
    ref.watch(personalHistoryAccountKeyProvider);
    _active = true;
    ref.onDispose(() {
      _active = false;
      _request++;
    });
    Future.microtask(load);
    return const ConfirmTripVisitState();
  }

  Future<void> load() async {
    if (!_active) return;
    final request = ++_request;
    state = const ConfirmTripVisitState();
    final gateway = ref.read(personalHistoryGatewayProvider);
    final viewerId = ref.read(personalHistoryViewerIdProvider);
    final stopsResult = await gateway.listStops(_tripId);
    if (!_active || request != _request) return;
    await stopsResult.when(
      success: (stops) async {
        final items = <ConfirmTripStopItem>[];
        for (final stop in stops) {
          final attendanceResult = await gateway.listStopAttendance(stop.id);
          if (!_active || request != _request) return;
          var attending = false;
          var failed = false;
          attendanceResult.when(
            success:
                (records) =>
                    attending =
                        viewerId != null &&
                        records.any(
                          (record) =>
                              record.userId == viewerId &&
                              record.status == 'attending',
                        ),
            failure: (_) => failed = true,
          );
          if (failed) {
            state = const ConfirmTripVisitState(
              status: ConfirmTripVisitStatus.error,
              errorMessage: '참석 여부를 확인하지 못했어요.',
            );
            return;
          }
          items.add(
            ConfirmTripStopItem(
              stop: stop,
              isAttending: attending,
              selected: false,
            ),
          );
        }
        state = ConfirmTripVisitState(
          status: ConfirmTripVisitStatus.ready,
          stops: items,
        );
      },
      failure: (error) async {
        state = ConfirmTripVisitState(
          status: ConfirmTripVisitStatus.error,
          errorMessage: _message(error),
        );
      },
    );
  }

  void toggle(String stopId, bool selected) {
    if (state.isSubmitting) return;
    state = ConfirmTripVisitState(
      status: ConfirmTripVisitStatus.ready,
      stops: state.stops
          .map(
            (item) =>
                item.stop.id == stopId && item.isEligible
                    ? item.withSelected(selected)
                    : item,
          )
          .toList(growable: false),
    );
  }

  Future<bool> importSelected() async {
    if (!_active || state.isSubmitting || state.selectedStopIds.isEmpty) {
      return false;
    }
    final request = ++_request;
    final retainedStops = state.stops;
    state = ConfirmTripVisitState(
      status: ConfirmTripVisitStatus.saving,
      stops: retainedStops,
    );
    var imported = false;
    final result = await ref
        .read(personalHistoryGatewayProvider)
        .importConfirmedTripVisit(
          tripId: _tripId,
          stopIds: state.selectedStopIds,
          idempotencyKey: _idempotencyKey,
        );
    if (!_active || request != _request) return false;
    result.when(
      success: (_) {
        imported = true;
        _idempotencyKey = _uuid.v4();
        state = ConfirmTripVisitState(
          status: ConfirmTripVisitStatus.success,
          stops: retainedStops,
        );
        ref.invalidate(personalHistoryControllerProvider);
      },
      failure: (error) {
        state = ConfirmTripVisitState(
          status: ConfirmTripVisitStatus.error,
          stops: retainedStops,
          errorMessage: _message(error),
        );
      },
    );
    return imported;
  }
}

PersonalVisitPeriod _parsePeriod(
  PersonalVisitDatePrecision precision,
  String rawStart,
  String rawEnd,
) {
  if (precision == PersonalVisitDatePrecision.unknown) {
    return const PersonalVisitPeriod.unknown();
  }
  final start = rawStart.trim();
  final end = rawEnd.trim();
  if (start.isEmpty || end.isEmpty) {
    throw const FormatException('시작과 종료 기간을 모두 입력해 주세요.');
  }
  final period = switch (precision) {
    PersonalVisitDatePrecision.day => PersonalVisitPeriod.day(
      startDate: _strictDate(start),
      endDate: _strictDate(end),
    ),
    PersonalVisitDatePrecision.month => PersonalVisitPeriod.month(
      startMonth: _strictMonth(start),
      endMonth: _strictMonth(end),
    ),
    PersonalVisitDatePrecision.year => PersonalVisitPeriod.year(
      startYear: _strictYear(start),
      endYear: _strictYear(end),
    ),
    PersonalVisitDatePrecision.unknown => const PersonalVisitPeriod.unknown(),
  };
  if (period.endDate!.isBefore(period.startDate!)) {
    throw const FormatException('종료 기간은 시작 기간보다 빠를 수 없어요.');
  }
  final today = DateTime.now();
  final isFuture = switch (precision) {
    PersonalVisitDatePrecision.day => period.endDate!.isAfter(
      DateTime(today.year, today.month, today.day),
    ),
    PersonalVisitDatePrecision.month => DateTime(
      period.endDate!.year,
      period.endDate!.month,
    ).isAfter(DateTime(today.year, today.month)),
    PersonalVisitDatePrecision.year => period.endDate!.year > today.year,
    PersonalVisitDatePrecision.unknown => false,
  };
  if (isFuture) {
    throw const FormatException('미래 기간은 과거 여행에 기록할 수 없어요.');
  }
  return period;
}

DateTime _strictDate(String value) {
  if (value.length != 10 || value[4] != '-' || value[7] != '-') {
    throw const FormatException('날짜를 YYYY-MM-DD 형식으로 입력해 주세요.');
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || _formatDay(parsed) != value) {
    throw const FormatException('올바른 날짜를 입력해 주세요.');
  }
  return parsed;
}

DateTime _strictMonth(String value) {
  if (value.length != 7 || value[4] != '-') {
    throw const FormatException('월을 YYYY-MM 형식으로 입력해 주세요.');
  }
  final year = int.tryParse(value.substring(0, 4));
  final month = int.tryParse(value.substring(5));
  if (year == null || month == null || month < 1 || month > 12) {
    throw const FormatException('월을 YYYY-MM 형식으로 입력해 주세요.');
  }
  return DateTime(year, month);
}

int _strictYear(String value) {
  final year = int.tryParse(value);
  if (value.length != 4 || year == null) {
    throw const FormatException('연도를 YYYY 형식으로 입력해 주세요.');
  }
  return year;
}

String _periodInput(PersonalVisitPeriod period, {required bool start}) {
  if (period.precision == PersonalVisitDatePrecision.unknown) return '';
  final value = start ? period.startDate! : period.endDate!;
  return switch (period.precision) {
    PersonalVisitDatePrecision.day => _formatDay(value),
    PersonalVisitDatePrecision.month =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}',
    PersonalVisitDatePrecision.year => value.year.toString(),
    PersonalVisitDatePrecision.unknown => '',
  };
}

String _formatDay(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

bool _samePeriod(PersonalVisitPeriod left, PersonalVisitPeriod right) =>
    left.precision == right.precision &&
    left.startDate == right.startDate &&
    left.endDate == right.endDate;

String _message(Exception error) =>
    error.toString().replaceFirst('Exception: ', '');
