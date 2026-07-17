import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/profile/screens/profile_screen.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_state.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('screen starts the stats load exactly once', (tester) async {
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => const Result.success([]),
    );

    await tester.pumpProfile(repository);
    await tester.pump();
    await tester.pump();

    expect(repository.listTripsCalls, 1);
  });

  testWidgets('pull to refresh adds one explicit stats load', (tester) async {
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => const Result.success([]),
    );

    await tester.pumpProfile(repository);
    await tester.pumpUntil(() => repository.listTripsCalls >= 1);
    final initialCalls = repository.listTripsCalls;

    await tester
        .widget<RefreshIndicator>(find.byType(RefreshIndicator))
        .onRefresh();
    await tester.pump();

    expect(repository.listTripsCalls, initialCalls + 1);
  });

  testWidgets('stats error stays visible with settings and retries once', (
    tester,
  ) async {
    var wentToTrips = false;
    final repository = _FakeStatsRepository(
      listTripsHandler:
          () async => Result.failure(Exception('환율 정보를 확인해 주세요.')),
    );

    await tester.pumpProfile(repository, onGoToTrips: () => wentToTrips = true);
    await tester.pumpUntil(
      () => find.text('환율 정보를 확인해 주세요.').evaluate().isNotEmpty,
    );
    final callsBeforeRetry = repository.listTripsCalls;

    expect(find.text('다시 시도'), findsOneWidget);
    expect(find.byType(AppErrorState), findsOneWidget);
    expect(find.text('화면 테마'), findsOneWidget);
    await tester.ensureVisible(find.text('메인 여정 리스트로 가기'));
    await tester.tap(find.text('메인 여정 리스트로 가기'));
    expect(wentToTrips, isTrue);

    await tester.ensureVisible(find.text('다시 시도'));
    await tester.tap(find.text('다시 시도'));
    await tester.pumpUntil(
      () => repository.listTripsCalls == callsBeforeRetry + 1,
    );

    expect(repository.listTripsCalls, callsBeforeRetry + 1);
  });

  testWidgets('latest rapid retry result wins over an older completion', (
    tester,
  ) async {
    final olderRetry = Completer<Result<List<Trip>, Exception>>();
    final latestRetry = Completer<Result<List<Trip>, Exception>>();
    var call = 0;
    final repository = _FakeStatsRepository(
      listTripsHandler: () {
        call++;
        return switch (call) {
          1 => Future.value(Result.failure(Exception('환율 정보를 확인해 주세요.'))),
          2 => olderRetry.future,
          _ => latestRetry.future,
        };
      },
    );

    await tester.pumpProfile(repository);
    await tester.pumpUntil(() => find.text('다시 시도').evaluate().isNotEmpty);

    await tester.tap(find.text('다시 시도'));
    await tester.tap(find.text('다시 시도'));
    expect(repository.listTripsCalls, 3);

    latestRetry.complete(const Result.success([]));
    await tester.pump();
    await tester.pump();

    olderRetry.complete(Result.failure(Exception('늦게 도착한 오류')));
    await tester.pump();
    await tester.pump();

    expect(find.text('늦게 도착한 오류'), findsNothing);
    expect(find.text('화면 테마'), findsOneWidget);
  });
}

class _FakeStatsRepository implements MyPageStatsRepository {
  final Future<Result<List<Trip>, Exception>> Function() listTripsHandler;

  var listTripsCalls = 0;

  _FakeStatsRepository({required this.listTripsHandler});

  @override
  Future<Result<List<Trip>, Exception>> listTrips() {
    listTripsCalls++;
    return listTripsHandler();
  }

  @override
  Future<Result<UserProfile, Exception>> getProfile(String userId) async =>
      Result.success(_profile);

  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) =>
      throw UnimplementedError('No trip workspace is requested in this test.');
}

class _TestProfileViewModel extends ProfileViewModel {
  @override
  ProfileState build() => const ProfileState.success(_profile);

  @override
  Future<void> loadProfile(String userId) async {
    state = const ProfileState.success(_profile);
  }
}

class _TestTripListViewModel extends TripListViewModel {
  @override
  TripListState build() => const TripListState.initial();
}

extension on WidgetTester {
  Future<void> pumpProfile(
    _FakeStatsRepository repository, {
    VoidCallback? onGoToTrips,
  }) async {
    view.devicePixelRatio = 1;
    view.physicalSize = const Size(390, 844);
    addTearDown(() {
      view.resetDevicePixelRatio();
      view.resetPhysicalSize();
    });

    await pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _user),
          profileViewModelProvider.overrideWith(_TestProfileViewModel.new),
          tripListViewModelProvider.overrideWith(_TestTripListViewModel.new),
          myPageStatsProvider.overrideWith(
            () => MyPageStatsNotifier(repository: repository),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: ProfileScreen(onGoToTrips: onGoToTrips),
        ),
      ),
    );
    await pump();
  }

  Future<void> pumpUntil(bool Function() condition) async {
    for (var i = 0; i < 100; i++) {
      if (condition()) return;
      await pump();
    }
    fail('widget state did not settle');
  }
}

const _user = User(
  id: 'user-1',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-14T00:00:00Z',
);

const _profile = UserProfile(
  id: 'user-1',
  email: 'redacted@example.invalid',
  name: '테스트 여행자',
  createdAt: '2026-07-14T00:00:00Z',
  baseCurrency: 'KRW',
);
