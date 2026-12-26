import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'workspace_stats_fixture.dart';

void main() {
  test('same-names: counts distinct companions and trips by ID', () async {
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => Result.success([_trip(id: 'a'), _trip(id: 'b')]),
      getProfileHandler: (_) async => Result.success(_profile()),
      getWorkspaceHandler: (id, {required includePhotos}) async {
        final workspace = _workspace(personalBurden: 100);
        return Result.success(workspace.copyWith(
          trip: workspace.trip.copyWith(id: id, title: '동명 여행'),
          members: [
            ...workspace.members,
            if (id == 'a') workspace.members.last.copyWith(id: 'other'),
          ],
        ));
      },
    );
    final container = _container(repository: repository);
    addTearDown(container.dispose);
    await _waitForSettled(container);
    final companions = container.read(myPageStatsProvider).companions;
    expect(companions.map((c) => c.count), [2, 1]);
    expect(companions.first.trips, ['동명 여행', '동명 여행']);
  });

  test('initial load and explicit refresh both use personal burden', () async {
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => Result.success([_trip(id: 'trip')]),
      getProfileHandler: (_) async => Result.success(_profile()),
      getWorkspaceHandler:
          (_, {required includePhotos}) async =>
              Result.success(_workspace(personalBurden: 45000)),
    );
    final container = _container(repository: repository);
    addTearDown(container.dispose);

    await _waitForSettled(container);
    final initialState = container.read(myPageStatsProvider);
    expect(initialState.totalSpending, 45000);
    expect(initialState.companions.map((item) => item.name), ['동행자']);
    expect(repository.listTripsCalls, 1);
    expect(repository.getWorkspaceCalls, 1);

    await container.read(myPageStatsProvider.notifier).loadStats();
    expect(container.read(myPageStatsProvider).totalSpending, 45000);
    expect(repository.listTripsCalls, 2);
  });

  test(
    'missing and zero supported rates use a disclosed reference rate',
    () async {
      for (final (currency, amount, rates, expected) in [
        ('JPY', 1000.0, <String, num>{}, 9100),
        ('JPY', 1000.0, {'JPY': 0}, 9100),
        ('EUR', 0.02, <String, num>{}, 29),
      ]) {
        var requests = 0;
        final repository = _FakeStatsRepository(
          listTripsHandler:
              () async => Result.success([_trip(id: 'trip', base: currency)]),
          getProfileHandler: (_) async => Result.success(_profile()),
          getWorkspaceHandler:
              (_, {required includePhotos}) async =>
                  Result.success(_workspace(base: currency, personalBurden: amount)),
        );
        final client = MockClient((_) async {
          requests++;
          return http.Response(jsonEncode({'rates': rates}), 200);
        });
        final container = _container(repository: repository, client: client);

        await _waitForSettled(container);
        final state = container.read(myPageStatsProvider);
        expect(state.errorMessage, isNull);
        expect(state.totalSpending, expected);
        expect(state.categorySpending['식비'], expected);
        expect(state.fallbackCurrencies, {currency});
        expect(requests, 1);
        container.dispose();
      }
    },
  );

  test(
    'valid live rates win and partial payloads fill only missing rates',
    () async {
      final repository = _FakeStatsRepository(
        listTripsHandler:
            () async => Result.success([
              _trip(id: 'japan', base: 'JPY'),
              _trip(id: 'usa', base: 'USD'),
            ]),
        getProfileHandler: (_) async => Result.success(_profile()),
        getWorkspaceHandler:
            (id, {required includePhotos}) async => Result.success(
              _workspace(
                base: id == 'japan' ? 'JPY' : 'USD',
                personalBurden: id == 'japan' ? 1000 : 10,
              ),
            ),
      );
      final container = _container(
        repository: repository,
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'rates': {'JPY': 0.1},
            }),
            200,
          ),
        ),
      );
      addTearDown(container.dispose);

      await _waitForSettled(container);
      final state = container.read(myPageStatsProvider);
      expect(state.errorMessage, isNull);
      expect(state.totalSpending, 23500);
      expect(state.fallbackCurrencies, {'USD'});
    },
  );

  test(
    'an unrelated malformed rate does not discard a valid live rate',
    () async {
      final repository = _FakeStatsRepository(
        listTripsHandler:
            () async => Result.success([_trip(id: 'japan', base: 'JPY')]),
        getProfileHandler: (_) async => Result.success(_profile()),
        getWorkspaceHandler:
            (_, {required includePhotos}) async =>
                Result.success(_workspace(base: 'JPY', personalBurden: 1000)),
      );
      final container = _container(
        repository: repository,
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'rates': {'JPY': 0.1, 'BROKEN': 'not-a-number'},
            }),
            200,
          ),
        ),
      );
      addTearDown(container.dispose);

      await _waitForSettled(container);
      final state = container.read(myPageStatsProvider);
      expect(state.errorMessage, isNull);
      expect(state.totalSpending, 10000);
      expect(state.fallbackCurrencies, isEmpty);
    },
  );

  test('unsupported missing currency remains a strict visible error', () async {
    final repository = _FakeStatsRepository(
      listTripsHandler:
          () async => Result.success([_trip(id: 'trip', base: 'CHF')]),
      getProfileHandler: (_) async => Result.success(_profile()),
      getWorkspaceHandler:
          (_, {required includePhotos}) async => Result.success(
            _workspace(
              base: 'CHF',
              personalBurden: 100,
              description: '{"country":"일본","city":"도쿄"}',
            ),
          ),
    );
    final container = _container(
      repository: repository,
      client: MockClient(
        (_) async => http.Response(jsonEncode({'rates': <String, num>{}}), 200),
      ),
    );
    addTearDown(container.dispose);

    await _waitForSettled(container);
    final state = container.read(myPageStatsProvider);
    expect(state.errorMessage, contains('CHF 환율'));
    expect(state.totalSpending, 0);
    expect(state.fallbackCurrencies, isEmpty);
    expect(state.tripMapRegions, hasLength(1));
    expect(state.tripMapRegions.single.cityName, '도쿄');

    await container.read(myPageStatsProvider.notifier).loadStats();
    expect(container.read(myPageStatsProvider).tripMapRegions, hasLength(1));
  });

  test('profile failure and workspace failure reject partial stats', () async {
    final profileFailure = _FakeStatsRepository(
      listTripsHandler: () async => Result.success([_trip(id: 'trip')]),
      getProfileHandler: (_) async => Result.failure(Exception('프로필 실패')),
      getWorkspaceHandler:
          (_, {required includePhotos}) async =>
              Result.success(_workspace(personalBurden: 50000)),
    );
    final profileContainer = _container(repository: profileFailure);
    await _waitForSettled(profileContainer);
    expect(
      profileContainer.read(myPageStatsProvider).errorMessage,
      contains('프로필 실패'),
    );
    expect(profileContainer.read(myPageStatsProvider).totalSpending, 0);
    expect(profileFailure.getWorkspaceCalls, 0);
    profileContainer.dispose();

    final workspaceFailure = _FakeStatsRepository(
      listTripsHandler:
          () async => Result.success([_trip(id: 'ok'), _trip(id: 'failed')]),
      getProfileHandler: (_) async => Result.success(_profile()),
      getWorkspaceHandler:
          (id, {required includePhotos}) async =>
              id == 'ok'
                  ? Result.success(_workspace(personalBurden: 50000))
                  : Result.failure(Exception('워크스페이스 실패')),
    );
    final workspaceContainer = _container(repository: workspaceFailure);
    await _waitForSettled(workspaceContainer);
    final workspaceState = workspaceContainer.read(myPageStatsProvider);
    expect(workspaceState.errorMessage, contains('워크스페이스 실패'));
    expect(workspaceState.totalSpending, 0);
    expect(workspaceState.categorySpending, isEmpty);
    workspaceContainer.dispose();
  });

  test('missing profile base currency is a visible strict error', () async {
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => Result.success([_trip(id: 'trip')]),
      getProfileHandler:
          (_) async => Result.success(
            const UserProfile(
              id: 'me',
              email: 'redacted@example.invalid',
              createdAt: '2026-01-01',
              baseCurrency: ' ',
            ),
          ),
      getWorkspaceHandler:
          (_, {required includePhotos}) async =>
              Result.success(_workspace(personalBurden: 50000)),
    );
    final container = _container(repository: repository);
    addTearDown(container.dispose);

    await _waitForSettled(container);
    final state = container.read(myPageStatsProvider);
    expect(state.errorMessage, contains('기준 통화'));
    expect(state.totalSpending, 0);
    expect(state.categorySpending, isEmpty);
    expect(repository.getWorkspaceCalls, 0);
  });

  test('different-currency excluded burden does not fetch rates', () async {
    var requests = 0;
    final repository = _FakeStatsRepository(
      listTripsHandler:
          () async => Result.success([_trip(id: 'trip', base: 'JPY')]),
      getProfileHandler: (_) async => Result.success(_profile()),
      getWorkspaceHandler:
          (_, {required includePhotos}) async =>
              Result.success(_workspace(base: 'JPY', personalBurden: 0)),
    );
    final container = _container(
      repository: repository,
      client: MockClient((_) async {
        requests++;
        return http.Response(
          jsonEncode({
            'rates': {'JPY': 0.1},
          }),
          200,
        );
      }),
    );
    addTearDown(container.dispose);

    await _waitForSettled(container);
    expect(requests, 0);
    expect(container.read(myPageStatsProvider).totalSpending, 0);
  });

  test(
    'newer overlapping load wins when the older request finishes last',
    () async {
      final firstTrips = Completer<Result<List<Trip>, Exception>>();
      var listCall = 0;
      final repository = _FakeStatsRepository(
        listTripsHandler: () {
          listCall++;
          if (listCall == 1) return firstTrips.future;
          return Future.value(Result.success([_trip(id: 'new')]));
        },
        getProfileHandler: (_) async => Result.success(_profile()),
        getWorkspaceHandler:
            (id, {required includePhotos}) async => Result.success(
              _workspace(personalBurden: id == 'new' ? 25000 : 99000),
            ),
      );
      final container = _container(repository: repository);
      addTearDown(container.dispose);

      await _waitUntil(() => repository.listTripsCalls == 1);
      await container.read(myPageStatsProvider.notifier).loadStats();
      expect(container.read(myPageStatsProvider).totalSpending, 25000);

      firstTrips.complete(Result.success([_trip(id: 'old')]));
      await pumpEventQueue(times: 10);
      expect(container.read(myPageStatsProvider).totalSpending, 25000);
    },
  );

  test('changed user prevents an in-flight result from committing', () async {
    var currentUserId = 'user-a';
    final workspace = Completer<Result<TripWorkspace, Exception>>();
    final repository = _FakeStatsRepository(
      listTripsHandler: () async => Result.success([_trip(id: 'trip')]),
      getProfileHandler: (id) async => Result.success(_profile(id: id)),
      getWorkspaceHandler: (_, {required includePhotos}) => workspace.future,
    );
    final container = _container(
      repository: repository,
      currentUserId: () => currentUserId,
    );
    addTearDown(container.dispose);

    await _waitUntil(() => repository.getWorkspaceCalls == 1);
    currentUserId = 'user-b';
    workspace.complete(
      Result.success(_workspace(personalBurden: 70000, userId: 'user-a')),
    );
    await pumpEventQueue(times: 10);

    final state = container.read(myPageStatsProvider);
    expect(state.isLoading, isTrue);
    expect(state.totalSpending, 0);
    expect(state.errorMessage, isNull);
    expect(repository.profileUserIds, ['user-a']);
  });

  test(
    'settled stats clear immediately and reload after user switch',
    () async {
      final userIdProvider = StateProvider<String?>((_) => 'user-a');
      late final _FakeStatsRepository repository;
      repository = _FakeStatsRepository(
        listTripsHandler: () async => Result.success([_trip(id: 'trip')]),
        getProfileHandler: (id) async => Result.success(_profile(id: id)),
        getWorkspaceHandler: (_, {required includePhotos}) async {
          final requestedUser = repository.profileUserIds.last;
          return Result.success(
            _workspace(
              personalBurden: requestedUser == 'user-b' ? 20000 : 10000,
              userId: requestedUser,
            ),
          );
        },
      );
      final container = _container(
        repository: repository,
        userIdListenable: userIdProvider,
      );
      addTearDown(container.dispose);

      await _waitForSettled(container);
      expect(container.read(myPageStatsProvider).totalSpending, 10000);

      container.read(userIdProvider.notifier).state = 'user-b';
      final switchingState = container.read(myPageStatsProvider);
      expect(switchingState.isLoading, isTrue);
      expect(switchingState.totalSpending, 0);
      expect(switchingState.categorySpending, isEmpty);

      await _waitForSettled(container);
      expect(container.read(myPageStatsProvider).totalSpending, 20000);
      expect(repository.profileUserIds, ['user-a', 'user-b']);
    },
  );

  test(
    'same-user auth lifecycle events do not duplicate stats loads',
    () async {
      final authLifecycleProvider = StateProvider<String>((_) => 'loading');
      final repository = _FakeStatsRepository(
        listTripsHandler: () async => Result.success([_trip(id: 'trip')]),
        getProfileHandler: (id) async => Result.success(_profile(id: id)),
        getWorkspaceHandler:
            (_, {required includePhotos}) async => Result.success(
              _workspace(personalBurden: 10000, userId: 'user-a'),
            ),
      );
      final container = _container(
        repository: repository,
        currentUserId: () => 'user-a',
        authLifecycleListenable: authLifecycleProvider,
      );
      addTearDown(container.dispose);

      await _waitForSettled(container);
      expect(repository.listTripsCalls, 1);
      expect(container.read(myPageStatsProvider).totalSpending, 10000);

      container.read(authLifecycleProvider.notifier).state = 'session-data';
      await pumpEventQueue(times: 5);
      expect(repository.listTripsCalls, 1);
      expect(container.read(myPageStatsProvider).totalSpending, 10000);

      container.read(authLifecycleProvider.notifier).state = 'token-refresh';
      await pumpEventQueue(times: 5);
      expect(repository.listTripsCalls, 1);
      expect(container.read(myPageStatsProvider).totalSpending, 10000);
    },
  );

  test('bounded FX timeout falls back without waiting', () async {
    final neverCompletes = Completer<http.Response>();
    final repository = _FakeStatsRepository(
      listTripsHandler:
          () async => Result.success([_trip(id: 'trip', base: 'JPY')]),
      getProfileHandler: (_) async => Result.success(_profile()),
      getWorkspaceHandler:
          (_, {required includePhotos}) async =>
              Result.success(_workspace(base: 'JPY', personalBurden: 1000)),
    );
    final container = _container(
      repository: repository,
      client: MockClient((_) => neverCompletes.future),
      fxTimeout: Duration.zero,
    );
    addTearDown(container.dispose);

    await _waitForSettled(container);
    final state = container.read(myPageStatsProvider);
    expect(state.errorMessage, isNull);
    expect(state.totalSpending, 9100);
    expect(state.fallbackCurrencies, {'JPY'});
  });
}

ProviderContainer _container({
  required WorkspaceStatsFixture repository,
  http.Client? client,
  String? Function()? currentUserId,
  ProviderListenable<String?>? userIdListenable,
  ProviderListenable<Object?>? authLifecycleListenable,
  Duration? fxTimeout,
}) {
  final container = ProviderContainer(
    overrides: [
      myPageStatsProvider.overrideWith(
        () => MyPageStatsNotifier(
          repository: repository,
          httpClient: client,
          currentUserId:
              userIdListenable == null ? currentUserId ?? () => 'me' : null,
          userIdListenable: userIdListenable,
          authLifecycleListenable: authLifecycleListenable,
          fxTimeout: fxTimeout,
        ),
      ),
    ],
  );
  container.listen(myPageStatsProvider, (_, __) {}, fireImmediately: true);
  return container;
}

Future<void> _waitForSettled(ProviderContainer container) async {
  await _waitUntil(() => !container.read(myPageStatsProvider).isLoading);
}

Future<void> _waitUntil(bool Function() condition) async {
  for (var i = 0; i < 100; i++) {
    if (condition()) return;
    await pumpEventQueue();
  }
  fail('state did not settle');
}

typedef _WorkspaceHandler =
    Future<Result<TripWorkspace, Exception>> Function(
      String tripId, {
      required bool includePhotos,
    });

class _FakeStatsRepository extends WorkspaceStatsFixture {
  final Future<Result<List<Trip>, Exception>> Function() listTripsHandler;
  final Future<Result<UserProfile, Exception>> Function(String userId)
  getProfileHandler;
  final _WorkspaceHandler getWorkspaceHandler;

  int listTripsCalls = 0;
  int getWorkspaceCalls = 0;
  final List<String> profileUserIds = [];

  _FakeStatsRepository({
    required this.listTripsHandler,
    required this.getProfileHandler,
    required this.getWorkspaceHandler,
  });

  @override
  Future<Result<List<Trip>, Exception>> listTrips() {
    listTripsCalls++;
    return listTripsHandler();
  }

  @override
  Future<Result<UserProfile, Exception>> getProfile(String userId) {
    profileUserIds.add(userId);
    return getProfileHandler(userId);
  }

  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) {
    getWorkspaceCalls++;
    return getWorkspaceHandler(tripId, includePhotos: includePhotos);
  }
}

Trip _trip({required String id, String base = 'KRW'}) => Trip(
  id: id,
  title: '여행 $id',
  startDate: '2026-01-01',
  endDate: '2026-01-02',
  description: '',
  baseCurrency: base,
);

UserProfile _profile({String id = 'me'}) => UserProfile(
  id: id,
  email: 'redacted@example.invalid',
  name: '테스트',
  createdAt: '2026-01-01',
  baseCurrency: 'KRW',
);

TripWorkspace _workspace({
  String base = 'KRW',
  double personalBurden = 0,
  String userId = 'me',
  String description = '',
}) => TripWorkspace(
  trip: Trip(
    id: 'workspace-$base-$personalBurden',
    title: '여행 workspace-$base-$personalBurden',
    startDate: '2026-01-01',
    endDate: '2026-01-02',
    description: description,
    baseCurrency: base,
  ),
  members: [
    TripMember(id: userId, name: '나', role: 'member', status: 'accepted'),
    const TripMember(
      id: 'companion',
      name: '동행자',
      role: 'member',
      status: 'accepted',
    ),
  ],
  places: const [],
  schedules: const [],
  expenses: [
    Expense(
      id: 'expense-$personalBurden',
      tripId: 'trip',
      title: '저녁 식사',
      totalAmount: personalBurden * 3,
      currency: base,
      fxRate: 1,
      amountBase: personalBurden * 3,
      paidBy: userId,
      createdBy: userId,
      visibility: ExpenseVisibility.trip,
      splitType: 'custom',
      expenseDate: '2026-01-01',
      note: '',
      payerType: 'member',
      payMethod: 'cash',
      isDeposit: false,
      splitMembers: personalBurden == 0 ? const [] : [userId],
      splits: personalBurden == 0 ? const {} : {userId: personalBurden},
    ),
  ],
  photos: const [],
  scheduleVotes: const [],
  shoppingItems: const [],
);
