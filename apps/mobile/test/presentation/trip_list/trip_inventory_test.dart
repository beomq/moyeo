import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_state.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';

final _today = DateTime(2026, 12, 21, 15, 30);

const _viewerA = WorkspaceViewerIdentity(userId: 'user-a', generation: 1);
const _viewerB = WorkspaceViewerIdentity(userId: 'user-b', generation: 2);

Trip _trip(String id, String title, String start, String end) => Trip(
  id: id,
  title: title,
  startDate: start,
  endDate: end,
  description: '',
  baseCurrency: 'KRW',
);

final _inventory = [
  _trip('live-b', '도쿄 여행', '2026-12-18', '2026-12-24'),
  _trip('past-1', '도쿄 여행', '2026-11-01', '2026-11-05'),
  _trip('next-2', '부산', '2027-01-10', '2027-01-12'),
  _trip('live-c', '오사카', '2026-12-21', '2026-12-21'),
  _trip('live-a', '도쿄 여행', '2026-12-18', '2026-12-22'),
  _trip('next-1', '부산', '2027-01-10', '2027-01-11'),
  _trip('past-2', '제주', '2026-10-01', '2026-11-05'),
  _trip('past-3', '제주', '2026-09-01', '2026-09-03'),
];

typedef _Sections =
    ({
      List<Trip> trips,
      String main,
      List<String> ongoing,
      List<String> upcoming,
      List<String> past,
    });

_Sections _sections(TripListState state) => state.maybeWhen(
  success:
      (trips, main, upcoming, past, _, ongoing) => (
        trips: trips,
        main: main.id,
        ongoing: ongoing.map((t) => t.id).toList(),
        upcoming: upcoming.map((t) => t.id).toList(),
        past: past.map((t) => t.id).toList(),
      ),
  orElse: () => throw TestFailure('trip list is not in success: $state'),
);

/// Subscribes before waiting, then resolves on the first success state that
/// satisfies [accept].
Future<_Sections> _successWhere(
  ProviderContainer container,
  bool Function(_Sections sections) accept,
) {
  final reached = Completer<_Sections>();
  final subscription = container.listen<TripListState>(
    tripListViewModelProvider,
    (_, next) {
      final isSuccess = next.maybeWhen(
        success: (_, _, _, _, _, _) => true,
        orElse: () => false,
      );
      if (!isSuccess || reached.isCompleted) return;
      final sections = _sections(next);
      if (accept(sections)) reached.complete(sections);
    },
    fireImmediately: true,
  );
  return reached.future
      .timeout(const Duration(seconds: 5))
      .whenComplete(subscription.close);
}

ProviderContainer _container(
  TripRepository repository, {
  required WorkspaceViewerIdentity? Function() viewer,
}) {
  final container = ProviderContainer(
    overrides: [
      tripRepositoryProvider.overrideWithValue(repository),
      tripListClockProvider.overrideWithValue(() => _today),
      currentWorkspaceViewerProvider.overrideWith((ref) => viewer()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test(
    'overlap-preserved: every trip lands in exactly one section with stable order',
    () async {
      final container = _container(
        _ScriptedTripRepository()..respond(_inventory),
        viewer: () => _viewerA,
      );

      final sections = await _successWhere(container, (_) => true);
      expect(sections.main, 'live-a');
      expect(sections.ongoing, ['live-b', 'live-c']);
      expect(sections.upcoming, ['next-1', 'next-2']);
      expect(sections.past, ['past-1', 'past-2', 'past-3']);

      final shown = [
        sections.main,
        ...sections.ongoing,
        ...sections.upcoming,
        ...sections.past,
      ];
      expect(shown, hasLength(_inventory.length));
      expect(shown.toSet(), _inventory.map((t) => t.id).toSet());
      expect(sections.trips.map((t) => t.id), _inventory.map((t) => t.id));
    },
  );

  test(
    'overlap-preserved: upcoming trip is featured only when nothing is live',
    () async {
      final container = _container(
        _ScriptedTripRepository()
          ..respond([
            for (final trip in _inventory)
              if (!trip.id.startsWith('live')) trip,
          ]),
        viewer: () => _viewerA,
      );

      final sections = await _successWhere(container, (_) => true);
      expect(sections.main, 'next-1');
      expect(sections.ongoing, isEmpty);
      expect(sections.upcoming, ['next-2']);
      expect(sections.past, ['past-1', 'past-2', 'past-3']);
    },
  );

  test('stale-viewer: a late response for viewer A never overwrites B', () async {
    var viewer = _viewerA;
    final repository = _ScriptedTripRepository();
    final container = _container(repository, viewer: () => viewer);
    await _successWhere(container, (_) => true);

    final responseForA = repository.hold();
    final loadForA = container
        .read(tripListViewModelProvider.notifier)
        .loadTrips();

    repository.respond([_trip('trip-b', 'B 여행', '2026-12-20', '2026-12-23')]);
    viewer = _viewerB;
    container.invalidate(currentWorkspaceViewerProvider);
    await _successWhere(container, (sections) => sections.main == 'trip-b');

    responseForA.complete(
      Result.success([_trip('trip-a', 'A 여행', '2026-12-20', '2026-12-23')]),
    );
    await loadForA;

    final sections = _sections(container.read(tripListViewModelProvider));
    expect(sections.trips.map((t) => t.id), ['trip-b']);
    expect(sections.main, 'trip-b');
  });

  test(
    'stale-viewer: an earlier request of the same viewer cannot replace a newer one',
    () async {
      final repository = _ScriptedTripRepository();
      final container = _container(repository, viewer: () => _viewerA);
      await _successWhere(container, (_) => true);
      final notifier = container.read(tripListViewModelProvider.notifier);

      final olderResponse = repository.hold();
      final olderLoad = notifier.loadTrips();
      repository.respond([
        _trip('after-edit', '수정 후', '2026-12-20', '2026-12-23'),
      ]);
      await notifier.loadTrips();

      olderResponse.complete(
        Result.success([
          _trip('before-edit', '수정 전', '2026-12-20', '2026-12-23'),
        ]),
      );
      await olderLoad;

      expect(
        _sections(container.read(tripListViewModelProvider)).main,
        'after-edit',
      );
    },
  );

  testWidgets('overlap-preserved: the screen renders the extra live trip', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 2400);
    addTearDown(() {
      tester.view.resetDevicePixelRatio();
      tester.view.resetPhysicalSize();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => null),
          currentWorkspaceViewerProvider.overrideWith((ref) => _viewerA),
          tripListClockProvider.overrideWithValue(() => _today),
          tripRepositoryProvider.overrideWithValue(
            _ScriptedTripRepository()..respond([
              _trip('live-a', '도쿄 여행', '2026-12-18', '2026-12-22'),
              _trip('live-b', '도쿄 여행', '2026-12-19', '2026-12-24'),
            ]),
          ),
          notificationUnreadCountProvider.overrideWithValue(0),
          profileViewModelProvider.overrideWith(_FixedProfileViewModel.new),
          myPageStatsProvider.overrideWith(_FixedStatsNotifier.new),
        ],
        child: MaterialApp(theme: lightTheme, home: const TripListScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('진행 중 / 가장 가까운 여행'), findsOneWidget);
    expect(find.text('진행 중 (1)'), findsOneWidget);
    expect(find.text('도쿄 여행'), findsNWidgets(2));
    expect(find.text('2026.12.19 — 2026.12.24'), findsOneWidget);
  });
}

/// Answers `listTrips` from held completers first, then the latest response.
class _ScriptedTripRepository implements TripRepository {
  final List<Completer<Result<List<Trip>, Exception>>> _held = [];
  List<Trip> _response = const [];

  Completer<Result<List<Trip>, Exception>> hold() {
    final completer = Completer<Result<List<Trip>, Exception>>();
    _held.add(completer);
    return completer;
  }

  void respond(List<Trip> trips) => _response = trips;

  @override
  Future<Result<List<TripMember>, Exception>> listAcceptedTripMembers(
    String tripId,
  ) => Future.value(const Result.success(<TripMember>[]));

  @override
  Future<Result<List<Trip>, Exception>> listTrips() {
    if (_held.isNotEmpty) return _held.removeAt(0).future;
    return Future.value(Result.success(_response));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedProfileViewModel extends ProfileViewModel {
  @override
  ProfileState build() => const ProfileState.initial();
}

class _FixedStatsNotifier extends MyPageStatsNotifier {
  @override
  MyPageStats build() => const MyPageStats();
}
