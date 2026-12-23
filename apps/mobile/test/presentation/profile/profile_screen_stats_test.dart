import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/account_deletion_repository.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/profile/screens/profile_screen.dart';
import 'package:moyeo/presentation/profile/viewmodels/account_deletion_controller.dart';
import 'package:moyeo/presentation/profile/widgets/account_deletion_section.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_trip_map_locations.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_state.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'workspace_stats_fixture.dart';

void main() {
  testWidgets('inactive profile rejects retained deletion actions', (tester) async {
    final repo = _DeletionProbe();
    final active = ValueNotifier(true);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(_user),
          currentWorkspaceViewerProvider.overrideWithValue(
            const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
          ),
          accountDeletionRepositoryProvider.overrideWithValue(repo),
          profileViewModelProvider.overrideWith(_TestProfileViewModel.new),
          tripListViewModelProvider.overrideWith(_TestTripListViewModel.new),
          myPageStatsProvider.overrideWith(
            () => _FixedStatsNotifier(const MyPageStats(errorMessage: '통계 조회 실패')),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: ValueListenableBuilder<bool>(
            valueListenable: active,
            builder: (_, visible, _) => IndexedStack(
              index: visible ? 1 : 0,
              children: [
                const SizedBox.shrink(),
                TickerMode(enabled: visible, child: ProfileScreen(active: visible)),
              ],
            ),
          ),
        ),
      ),
    );
    final profile = find.byType(ProfileScreen, skipOffstage: false);
    final original = tester.state(profile);
    final section = find.byType(AccountDeletionSection);
    AccountDeletionSection current() => tester.widget(section);
    final request = current().onRequestDeletion;
    expect(find.text('통계 조회 실패'), findsOneWidget);
    await tester.ensureVisible(find.text('개인정보 및 계정'));
    await tester.tap(find.text('개인정보 및 계정'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.ensureVisible(find.text('회원 탈퇴'));
      await tester.tap(find.text('회원 탈퇴'));
      await tester.pumpAndSettle();
      expect(find.text('계정을 삭제할까요?'), findsOneWidget);
      expect(find.textContaining('되돌릴 수 없'), findsOneWidget);
      expect(find.text('계정 삭제'), findsOneWidget);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(repo.calls, isEmpty);
    }

    Future<void> checkHidden(Future<void> Function() action) async {
      final prior = [...repo.calls];
      active.value = false;
      await tester.pump();
      expect(section, findsNothing);
      expect(tester.state(profile), same(original));
      expect(tester.widget<ProfileScreen>(profile).active, isFalse);
      await action();
      expect(repo.calls, prior);
      active.value = true;
      await tester.pumpAndSettle();
      expect(find.text('통계 조회 실패'), findsOneWidget);
    }

    await checkHidden(request);
    await current().onRequestDeletion();
    await tester.pumpAndSettle();
    expect(repo.calls, ['check']);
    expect(current().state.canRetry, isTrue);
    await checkHidden(current().onRetry);
    await current().onRetry();
    await tester.pumpAndSettle();
    expect(repo.calls, ['check', 'check']);
    expect(current().state.canReauthenticate, isTrue);
    await checkHidden(current().onReauthenticate);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('personal history entries remain usable when statistics fail', (
    tester,
  ) async {
    var mapOpened = false;
    var historyOpened = false;
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => const Result.success([]),
    );
    await tester.pumpProfile(
      repository,
      fixedStats: const MyPageStats(errorMessage: '통계 조회 실패'),
      onOpenVisitMap: () => mapOpened = true,
      onOpenVisitHistory: () => historyOpened = true,
    );

    final mapEntry = find.byKey(const ValueKey('profile-visit-map'));
    final historyEntry = find.byKey(const ValueKey('profile-visit-history'));
    expect(mapEntry, findsOneWidget);
    expect(historyEntry, findsOneWidget);
    await tester.ensureVisible(mapEntry);
    await tester.tap(mapEntry);
    await tester.ensureVisible(historyEntry);
    await tester.tap(historyEntry);

    expect(mapOpened, isTrue);
    expect(historyOpened, isTrue);
    expect(find.text('통계 조회 실패'), findsOneWidget);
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
    await tester.ensureVisible(find.text('여행 목록으로 가기'));
    await tester.tap(find.text('여행 목록으로 가기'));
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

    await tester.ensureVisible(find.text('다시 시도'));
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

  testWidgets('1차 배포 마이페이지에는 여행 지도를 노출하지 않는다', (tester) async {
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => const Result.success([]),
    );
    const stats = MyPageStats(
      errorMessage: 'CHF 환율 정보가 없어 내 여행비를 계산할 수 없습니다.',
      tripMapRegions: [
        TripMapRegion(
          cityName: '도쿄',
          center: CityBoundaryPoint(latitude: 35.6762, longitude: 139.6503),
          boundaryPoints: [
            CityBoundaryPoint(latitude: 35.55, longitude: 139.50),
            CityBoundaryPoint(latitude: 35.82, longitude: 139.50),
            CityBoundaryPoint(latitude: 35.82, longitude: 139.85),
            CityBoundaryPoint(latitude: 35.55, longitude: 139.85),
          ],
          trips: [TripMapRecord(tripId: 'tokyo', title: '도쿄 봄 여행')],
        ),
      ],
    );

    await tester.pumpProfile(repository, fixedStats: stats);

    expect(find.textContaining('CHF 환율 정보'), findsOneWidget);
    expect(find.text('나의 여행 지도'), findsNothing);
    expect(
      find.byKey(const ValueKey('profile-travel-map-preview')),
      findsNothing,
    );
    expect(find.text('도쿄 봄 여행'), findsNothing);
  });

  testWidgets('마이페이지 전체 글자는 시스템 설정과 무관하게 최대 1.35배다', (tester) async {
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => const Result.success([]),
    );

    await tester.pumpProfile(
      repository,
      textScaler: const TextScaler.linear(3.2),
    );

    final title = tester.renderObject<RenderParagraph>(find.text('마이페이지'));
    expect(title.textScaler.scale(1), 1.35);
    expect(tester.takeException(), isNull);
  });
}

class _DeletionProbe implements AccountDeletionRepositoryContract {
  final calls = <String>[];

  @override
  String get currentUserId => _user.id;
  @override
  bool get isRecentlyAuthenticated => false;
  @override
  bool get canReauthenticate => true;

  @override
  Future<Result<bool, Exception>> ownsTrips() async {
    calls.add('check');
    return calls.length == 1
        ? Result.failure(Exception('synthetic'))
        : const Result.success(false);
  }

  @override
  Future<Result<void, Exception>> reauthenticate() async {
    calls.add('reauth');
    return Result.failure(Exception('synthetic'));
  }

  @override
  Future<Result<AccountErasureOutcome, Exception>> eraseAccount() =>
      fail('unexpected erasure');
  @override
  Future<void> unregisterPushToken() => fail('unexpected push');
  @override
  Future<void> clearViewerCaches(String userId) => fail('unexpected cache');
  @override
  Future<void> signOutLocally() => fail('unexpected sign-out');
}

class _FakeStatsRepository extends WorkspaceStatsFixture {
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

class _FixedStatsNotifier extends MyPageStatsNotifier {
  final MyPageStats fixedStats;

  _FixedStatsNotifier(this.fixedStats);

  @override
  MyPageStats build() => fixedStats;

  @override
  Future<void> loadStats() async {}
}

extension on WidgetTester {
  Future<void> pumpProfile(
    _FakeStatsRepository repository, {
    VoidCallback? onGoToTrips,
    VoidCallback? onOpenVisitMap,
    VoidCallback? onOpenVisitHistory,
    MyPageStats? fixedStats,
    TextScaler textScaler = TextScaler.noScaling,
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
            () =>
                fixedStats == null
                    ? MyPageStatsNotifier(repository: repository)
                    : _FixedStatsNotifier(fixedStats),
          ),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: MediaQuery(
            data: MediaQueryData(textScaler: textScaler),
            child: ProfileScreen(
              onGoToTrips: onGoToTrips,
              onOpenVisitMap: onOpenVisitMap,
              onOpenVisitHistory: onOpenVisitHistory,
            ),
          ),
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
