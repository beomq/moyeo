import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_gateway.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('city completion requires valid dates on every server stop', () {
    expect(cityPeriodSetupIsComplete([]), isFalse);
    expect(cityPeriodSetupIsComplete([_stop('one')]), isTrue);
    expect(
      cityPeriodSetupIsComplete([_stop('one'), _stop('two', start: null)]),
      isFalse,
    );
    expect(
      cityPeriodSetupIsComplete([_stop('one', start: '2026-02-30')]),
      isFalse,
    );
    expect(
      cityPeriodSetupIsComplete([
        _stop('one', start: '2026-09-13', end: '2026-09-12'),
      ]),
      isFalse,
    );
  });

  test(
    'same-trip acknowledgement survives relaunch without leaking users',
    () async {
      final first = _container(userId: 'user-a');
      addTearDown(first.dispose);
      var state = await _settled(first);
      expect(state.cityPeriodComplete, isTrue);
      expect(state.personalComplete, isFalse);

      await first
          .read(scheduleSetupControllerProvider('trip').notifier)
          .confirmPersonalMatchesTrip();
      expect(
        first.read(scheduleSetupControllerProvider('trip')).personalComplete,
        isTrue,
      );
      first.dispose();

      final relaunched = _container(userId: 'user-a');
      addTearDown(relaunched.dispose);
      state = await _settled(relaunched);
      expect(state.personalComplete, isTrue);

      final otherUser = _container(userId: 'user-b');
      addTearDown(otherUser.dispose);
      state = await _settled(otherUser);
      expect(state.personalComplete, isFalse);
    },
  );

  test(
    'an existing personal override completes setup without a same action',
    () async {
      final container = _container(userId: 'user-a', hasOverride: true);
      addTearDown(container.dispose);

      final state = await _settled(container);

      expect(state.personalComplete, isTrue);
      expect(state.personalHasOverride, isTrue);
      expect(state.showPersonalPrompt, isFalse);
    },
  );

  test('server errors remain unknown rather than falsely complete', () async {
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(_user('user-a')),
        globalItineraryGatewayProvider.overrideWithValue(
          _gateway(stopsFailure: Exception('offline')),
        ),
      ],
    );
    addTearDown(container.dispose);

    final state = await _settled(container);

    expect(state.error, contains('offline'));
    expect(state.cityPeriodComplete, isNull);
    expect(state.personalComplete, isNull);
    expect(state.showCityPeriodPrompt, isFalse);
    expect(state.showPersonalPrompt, isFalse);
  });
}

ProviderContainer _container({
  required String userId,
  bool hasOverride = false,
}) => ProviderContainer(
  overrides: [
    currentUserProvider.overrideWithValue(_user(userId)),
    globalItineraryGatewayProvider.overrideWithValue(
      _gateway(overrideUserId: hasOverride ? userId : null),
    ),
  ],
);

Future<ScheduleSetupState> _settled(ProviderContainer container) async {
  final completer = Completer<ScheduleSetupState>();
  final subscription = container.listen(
    scheduleSetupControllerProvider('trip'),
    (_, next) {
      if (!next.loading && !completer.isCompleted) completer.complete(next);
    },
    fireImmediately: true,
  );
  try {
    return await completer.future.timeout(const Duration(seconds: 2));
  } finally {
    subscription.close();
  }
}

User _user(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-09-12T00:00:00Z',
);

TripStop _stop(
  String id, {
  String? start = '2026-09-10',
  String? end = '2026-09-12',
}) => TripStop(
  id: id,
  tripId: 'trip',
  destinationId: 'destination-$id',
  position: 0,
  localStartDate: start,
  localEndDate: end,
  timezone: 'Asia/Seoul',
  visitKind: 'planned',
  createdBy: 'user-a',
  createdAt: 'now',
  updatedAt: 'now',
  destination: null,
);

GlobalItineraryGateway _gateway({
  String? overrideUserId,
  Exception? stopsFailure,
}) => GlobalItineraryGateway(
  listStops:
      (_) async =>
          stopsFailure == null
              ? Result.success([_stop('one')])
              : Result.failure(stopsFailure),
  listSchedules: (_) async => const Result.success(<GlobalSchedule>[]),
  getMyPersonalItinerary:
      (_) async => Result.success(
        overrideUserId == null
            ? null
            : PersonalItineraryPreference(
              tripId: 'trip',
              userId: overrideUserId,
              startDate: '2026-09-11',
              endDate: '2026-09-12',
              updatedAt: 'now',
            ),
      ),
  setMyPersonalItinerary:
      ({required tripId, required startDate, required endDate}) async =>
          Result.success(
            PersonalItineraryPreference(
              tripId: tripId,
              userId: overrideUserId ?? 'user-a',
              startDate: startDate,
              endDate: endDate,
              updatedAt: 'now',
            ),
          ),
  listStopAttendance:
      (stopId) async => Result.success([
        if (overrideUserId != null)
          StopAttendance(
            stopId: stopId,
            userId: overrideUserId,
            status: 'attending',
            joinLocalDate: '2026-09-11',
            joinLocalTime: null,
            leaveLocalDate: null,
            leaveLocalTime: null,
            timezone: 'Asia/Seoul',
            updatedAt: 'now',
          ),
      ]),
  listScheduleAttendance: (_) async => const Result.success([]),
  createSchedule:
      ({
        required scheduleId,
        required tripId,
        required title,
        required description,
        required sortOrder,
        required status,
        required placeId,
        stopId,
        departureStopId,
        arrivalStopId,
        required localStartDate,
        required localStartTime,
        required timezone,
        required localEndDate,
        required localEndTime,
        required endTimezone,
      }) => throw UnimplementedError(),
  createPlace:
      ({
        required placeId,
        required tripId,
        required name,
        required address,
        required latitude,
        required longitude,
        required category,
        required memo,
        required destinationId,
        required provider,
        required providerPlaceId,
      }) => throw UnimplementedError(),
  saveScheduleContext:
      ({
        required scheduleId,
        required tripId,
        stopId,
        departureStopId,
        arrivalStopId,
        required localStartDate,
        required localStartTime,
        required timezone,
        required localEndDate,
        required localEndTime,
        required endTimezone,
        required status,
      }) => throw UnimplementedError(),
  searchGooglePlaces:
      ({
        required query,
        maxResultCount = 5,
        searchKind = 'place',
        required context,
      }) => throw UnimplementedError(),
  setMyStopAttendance:
      ({
        required stopId,
        required status,
        required joinLocalDate,
        required joinLocalTime,
        required leaveLocalDate,
        required leaveLocalTime,
        required timezone,
      }) => throw UnimplementedError(),
  setMyScheduleAttendance:
      ({required scheduleId, required status}) => throw UnimplementedError(),
);
