import 'dart:async';
import 'dart:io';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import 'package:flutter/foundation.dart';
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
      (trips, main, upcoming, past, _, ongoing, _) => (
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
        success: (_, _, _, _, _, _, _) => true,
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

Future<TripListState> _settledList(ProviderContainer c) {
  final done = Completer<TripListState>();
  final sub = c.listen(tripListViewModelProvider, (_, value) {
    if (!done.isCompleted &&
        value != const TripListState.initial() &&
        value != const TripListState.loading()) {
      done.complete(value);
    }
  }, fireImmediately: true);
  return done.future
      .timeout(const Duration(seconds: 5))
      .whenComplete(sub.close);
}

/// 첫 목록이 정해진 뒤 목록 화면을 연다.
Future<ProviderContainer> _openList(
  WidgetTester tester,
  TripRepository repo,
) async {
  final c = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWithValue(null),
      currentWorkspaceViewerProvider.overrideWithValue(_viewerA),
      tripListClockProvider.overrideWithValue(() => _today),
      tripRepositoryProvider.overrideWithValue(repo),
      notificationUnreadCountProvider.overrideWithValue(0),
      profileViewModelProvider.overrideWith(_FixedProfileViewModel.new),
      myPageStatsProvider.overrideWith(_FixedStatsNotifier.new),
    ],
  );
  addTearDown(c.dispose);
  await tester.runAsync(() => _settledList(c));
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: lightTheme, home: const TripListScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return c;
}

void main() {
  group('오프라인 여행 목록', () {
    late Directory folder;
    late _ScriptedTripRepository repo;
    setUp(() async {
      folder = await Directory.systemTemp.createTemp('moyeo-trips-');
      LocalCacheHelper.debugSetCacheDirectoryProvider(() async => folder);
      repo = _ScriptedTripRepository();
    });
    tearDown(() async {
      LocalCacheHelper.debugSetCacheDirectoryProvider(null);
      await folder.delete(recursive: true);
      expect(folder.existsSync(), isFalse);
    });

    Future<void> save(
      List<Trip> trips, {
      WorkspaceViewerIdentity viewer = _viewerA,
    }) async {
      repo.respond(trips);
      final c = _container(repo, viewer: () => viewer);
      // 저장본이 먼저 보일 수 있으니 서버가 준 목록까지 기다린다.
      await _successWhere(c, (s) => listEquals(s.trips, trips));
      await c.read(tripListViewModelProvider.notifier).pendingCacheWrite;
    }

    Future<TripListState> restart(WorkspaceViewerIdentity viewer) async {
      repo.offline = true;
      final c = _container(repo, viewer: () => viewer);
      return _settledList(c);
    }

    test('다른 계정에는 안 보이고, 서버가 준 빈 목록도 이전 여행을 대체한다', () async {
      await save(_inventory);
      expect(
        (await restart(_viewerB)).whenOrNull(error: (message) => message),
        'offline',
      );
      expect(_sections(await restart(_viewerA)).trips, _inventory);
      await save([]);
      expect(_sections(await restart(_viewerA)).trips, isEmpty);
    });

    test('계정별 파일의 손상과 소유자 불일치를 무시하고 목록 외 정보를 남기지 않는다', () async {
      await save([
        _inventory.first.copyWith(
          description: '비공개 설명',
          gphotosAlbumUrl: '앨범 주소',
        ),
      ]);
      final file = folder.listSync().whereType<File>().single;
      final raw = await file.readAsString();
      expect(raw, isNot(contains('비공개 설명')));
      expect(raw, isNot(contains('앨범 주소')));
      await file.writeAsString(
        raw.replaceAll(_viewerA.userId, _viewerB.userId),
      );
      expect((await restart(_viewerA)).whenOrNull(error: (m) => m), 'offline');
      await file.writeAsString('{');
      expect((await restart(_viewerA)).whenOrNull(error: (m) => m), 'offline');
    });

    test('로그아웃 중 도착한 응답은 파일이나 다음 계정으로 되살아나지 않는다', () async {
      final uid = StateProvider<String?>((_) => _viewerA.userId);
      repo.respond(_inventory);
      final c = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) {
            final id = ref.watch(uid);
            return id == null
                ? null
                : User(
                  id: id,
                  appMetadata: const {},
                  userMetadata: const {},
                  aud: 'authenticated',
                  createdAt: '2026-01-01',
                );
          }),
          tripRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(c.dispose);
      c.listen(tripListViewModelProvider, (_, _) {});
      await _successWhere(c, (_) => true);
      final vm = c.read(tripListViewModelProvider.notifier);
      await vm.pendingCacheWrite;
      expect(folder.listSync().whereType<File>(), hasLength(1));
      final late = repo.hold();
      final pending = vm.loadTrips();
      repo.offline = true;
      c.read(uid.notifier).state = null;
      await c.pump();
      late.complete(Result.success(_inventory));
      await pending;
      await _settledList(c);
      expect((await restart(_viewerA)).whenOrNull(error: (m) => m), 'offline');
      await folder.list().toList();
      expect(folder.listSync(), isEmpty);
    });

    test('서버가 답하기 전에 저장한 목록이 보이고, 답이 오면 바뀐다', () async {
      await save(_inventory);
      final answer = repo.hold();
      final c = _container(repo, viewer: () => _viewerA);
      final shown = await _successWhere(c, (_) => true);
      expect(shown.trips, _inventory);
      expect(shown.main, 'live-a');

      final fresh = [_trip('new', '새 여행', '2026-12-19', '2026-12-24')];
      answer.complete(Result.success(fresh));
      expect((await _successWhere(c, (s) => s.main == 'new')).trips, fresh);
    });

    test('저장본이 비었으면 답하기 전에 여행이 없다고 하지 않는다', () async {
      await save([]);
      final answer = repo.hold();
      final c = _container(repo, viewer: () => _viewerA);
      final states = <TripListState>[];
      c.listen(tripListViewModelProvider, (_, next) => states.add(next));
      // 화면이 먼저 읽기 시작한 파일을 뒤따라 읽어, 저장본을 받은 뒤를 본다.
      final file = folder.listSync().whereType<File>().single;
      for (var i = 0; i < 3; i++) {
        await c.pump();
        await file.readAsString();
      }
      expect(states, [const TripListState.loading()]);
      answer.complete(const Result.success([]));
      expect((await _successWhere(c, (_) => true)).trips, isEmpty);
    });

    testWidgets('저장 여행: 나간 직후 갱신이 실패해도 다시 켜면 내 목록에서만 빠진다', (tester) async {
      final kept = _trip('B', '남은 여행', '2026-12-20', '2026-12-24');
      final trips = [_trip('A', '나간 여행', '2026-12-18', '2026-12-23'), kept];
      await tester.runAsync(() async {
        await save(trips, viewer: _viewerB);
        repo.respond(trips);
        final c = _container(repo, viewer: () => _viewerA);
        final vm = c.read(tripListViewModelProvider.notifier);
        await _settledList(c);
        await vm.pendingCacheWrite;
        expect(await LocalCacheHelper.readTripList(_viewerA.userId), trips);
        repo.offline = true;
        vm.removeTrip('A');
        await vm.loadTrips();
        await vm.pendingCacheWrite;
        expect(_sections(c.read(tripListViewModelProvider)).trips, [kept]);
        expect(await LocalCacheHelper.readTripList(_viewerB.userId), trips);
      });
      await _openList(tester, repo);
      expect(find.text('남은 여행'), findsOneWidget);
      expect(find.text('나간 여행'), findsNothing);
    });

    test('저장 여행: 목록을 열지 않고 바로 나가도 저장한 파일에서 빠진다', () async {
      await save(_inventory);
      repo.offline = true;
      final c = _container(repo, viewer: () => _viewerA);
      final vm = c.read(tripListViewModelProvider.notifier);
      vm.removeTrip('live-a');
      await vm.loadTrips();
      await vm.pendingCacheWrite;
      expect(
        _sections(await restart(_viewerA)).trips,
        _inventory.where((trip) => trip.id != 'live-a'),
      );
    });

    test('나간 여행은 새 목록을 기다리지 않고 빠지고, 저장본에서도 되살아나지 않는다', () async {
      await save(_inventory);
      final c = _container(repo, viewer: () => _viewerA);
      await _successWhere(c, (_) => true);
      final vm = c.read(tripListViewModelProvider.notifier);
      final answer = repo.hold();
      vm.removeTrip('live-a');
      final pending = vm.loadTrips();
      Matcher without() => isNot(contains('live-a'));
      List<String> ids() => [
        for (final t in _sections(c.read(tripListViewModelProvider)).trips)
          t.id,
      ];
      expect(ids(), without());
      expect(ids(), hasLength(_inventory.length - 1));
      answer.complete(Result.failure(Exception('offline')));
      await pending;
      expect(ids(), without());

      // 목록을 연 적 없이 여행 화면에서 바로 나간 경우
      await save(_inventory);
      final direct = _container(repo, viewer: () => _viewerA);
      final late = repo.hold();
      direct.read(tripListViewModelProvider.notifier).removeTrip('live-a');
      final shown = await _successWhere(direct, (_) => true);
      expect(shown.trips.map((t) => t.id), without());
      late.complete(const Result.success([]));
      await _successWhere(direct, (s) => s.trips.isEmpty);
    });

    testWidgets('당겨서 새로 고치는 동안 보던 목록과 자리를 지킨다', (tester) async {
      repo.respond([
        for (var i = 10; i < 30; i++)
          _trip('past-$i', '지난 여행 $i', '2026-10-$i', '2026-10-$i'),
      ]);
      await _openList(tester, repo);
      final hold = repo.hold();
      await tester.fling(find.text('지난 여행 29'), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      expect(find.text('여행을 불러오는 중'), findsNothing);
      expect(find.text('지난 여행 29'), findsOneWidget);

      hold.complete(
        Result.success([
          _trip('past-29', '이름 바꾼 여행', '2026-10-29', '2026-10-29'),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('이름 바꾼 여행'), findsOneWidget);
      expect(find.text('지난 여행 29'), findsNothing);
    });

    testWidgets('조회 실패: 저장본이 없으면 목록 오류를 안내하고 다시 읽는다', (tester) async {
      await tester.runAsync(() async {
        repo.hold().complete(
          const Result.failure(FormatException('Invalid or repeated row')),
        );
      });
      await _openList(tester, repo);
      expect(find.textContaining('Invalid'), findsNothing);
      expect(find.textContaining('여행 목록을 불러오지 못했어요'), findsOneWidget);
      repo.respond([_trip('new', '다시 읽은 여행', '2026-12-19', '2026-12-24')]);
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('다시 읽은 여행'), findsOneWidget);
    });

    testWidgets('다시 시도하는 동안에는 실패했다는 안내만 거둔다', (tester) async {
      repo.respond([_trip('old', '저장한 여행', '2026-12-19', '2026-12-24')]);
      final c = await _openList(tester, repo);
      repo.offline = true;
      await c.read(tripListViewModelProvider.notifier).loadTrips();
      await tester.pumpAndSettle();
      expect(find.textContaining('이전 목록'), findsOneWidget);

      final hold = repo.hold();
      await tester.tap(find.text('다시 시도'));
      await tester.pump();
      expect(find.textContaining('이전 목록'), findsNothing);
      expect(find.text('저장한 여행'), findsOneWidget);
      hold.complete(Result.failure(Exception('offline')));
      await tester.pumpAndSettle();
      expect(find.textContaining('이전 목록'), findsOneWidget);
      expect(find.text('저장한 여행'), findsOneWidget);
    });

    testWidgets('다시 켜면 저장한 목록과 안내, 연결 복구 뒤에는 최신 목록만 보인다', (tester) async {
      await tester.runAsync(
        () => save([_trip('old', '저장한 여행', '2026-12-19', '2026-12-24')]),
      );
      repo.offline = true;
      await _openList(tester, repo);
      expect(find.text('저장한 여행'), findsOneWidget);
      expect(find.textContaining('이전 목록'), findsOneWidget);
      repo.respond([_trip('new', '새 여행', '2026-12-19', '2026-12-24')]);
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(find.text('새 여행'), findsOneWidget);
      expect(find.text('저장한 여행'), findsNothing);
      expect(find.textContaining('이전 목록'), findsNothing);
    });
  });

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
        _ScriptedTripRepository()..respond([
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

  test(
    'stale-viewer: a late response for viewer A never overwrites B',
    () async {
      var viewer = _viewerA;
      final repository = _ScriptedTripRepository();
      final container = _container(repository, viewer: () => viewer);
      await _successWhere(container, (_) => true);

      final responseForA = repository.hold();
      final loadForA =
          container.read(tripListViewModelProvider.notifier).loadTrips();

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
    },
  );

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

    expect(find.text('진행 중인 여행'), findsOneWidget);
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

  bool offline = false;
  void respond(List<Trip> trips) {
    offline = false;
    _response = trips;
  }

  @override
  Future<Result<List<TripMember>, Exception>> listAcceptedTripMembers(
    String tripId,
  ) => Future.value(const Result.success(<TripMember>[]));

  @override
  Future<Result<List<Trip>, Exception>> listTrips() {
    if (_held.isNotEmpty) return _held.removeAt(0).future;
    if (offline) return Future.value(Result.failure(Exception('offline')));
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
