import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/itinerary_repository.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/add_schedule_dialog.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

import '../../../tool/profile_support/fixture.dart';
import '../dashboard/home_phase_fixture.dart';

const _key = ViewerWorkspaceKey(userId: profileViewer, tripId: profileTrip);
const _next = '시부야 스카이 전망대';
const _moved = '롯폰기 힐스 전망대';
const _refused = '존재하지 않는 여행이거나 접근 권한이 없어요.';
const _loading = '여행 정보를 불러오는 중...';

/// 답을 붙잡거나, 끊기거나, 참여하지 않는 사람에게처럼 빈 답을 줄 수 있는 서버.
class _Server extends HomeServer {
  Completer<void>? hold;
  bool offline = false;
  bool removed = false;
  bool failSchedules = false;
  String title = '도쿄와 요코하마 겨울 여행';
  List<Map<String, Object?>> votes = [];

  /// 멤버 답만 늦는 서버.
  Completer<void>? holdMembers;

  /// 순서 변경에 돌려줄 줄.
  List<Map<String, Object?>> moved = const [];
  final writes = <(String, Object?)>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.host != 'profile.invalid') return super.send(request);
    final name = request.url.pathSegments.last;
    final rpc = request.url.path.contains('/rpc/');
    if (rpc
        ? const {'move_trip_schedule', 'patch_trip_metadata'}.contains(name)
        : request.method != 'GET') {
      final body = (request as http.Request).body;
      final sent = body.isEmpty ? null : jsonDecode(body);
      writes.add(('${request.method} $name', sent));
      return _reply(request, switch (name) {
        'move_trip_schedule' => moved,
        'patch_trip_metadata' => {'id': profileTrip, 'affected_rows': 1},
        _ => const [],
      });
    }
    // 답은 요청한 때의 내용이다.
    final (rows, headline) = (votes, title);
    await hold?.future;
    if (name == 'trip_members') await holdMembers?.future;
    if (failSchedules && name == 'schedules') {
      return _reply(request, {'message': 'offline'}, 400);
    }
    if (offline) return _reply(request, {'message': 'offline'}, 500);
    if (removed) return _reply(request, const []);
    if (name == 'schedule_votes') return _reply(request, rows);
    final answer = await super.send(request);
    if (name != 'trips') return answer;
    final trip = jsonDecode(await answer.stream.bytesToString()) as List;
    return _reply(request, [
      {...trip.single as Map, 'title': headline},
    ]);
  }

  http.StreamedResponse _reply(
    http.BaseRequest request,
    Object body, [
    int status = 200,
  ]) => http.StreamedResponse(
    Stream.value(utf8.encode(jsonEncode(body))),
    status,
    headers: const {'content-type': 'application/json; charset=utf-8'},
    request: request,
  );

  void move() =>
      schedules = [
        for (final row in fiveVisits)
          if (row['title'] == _next) {...row, 'title': _moved} else row,
      ];
}

Expense _expense(String title, {String owner = profileViewer}) => Expense(
  id: title,
  tripId: profileTrip,
  title: title,
  totalAmount: 987654,
  currency: 'KRW',
  fxRate: 1,
  amountBase: 987654,
  paidBy: owner,
  createdBy: owner,
  visibility: ExpenseVisibility.private,
  splitType: 'equal',
  expenseDate: '2026-12-27',
  note: '',
  payerType: 'individual',
  payMethod: 'card',
  isDeposit: false,
  splitMembers: const [],
);

const _photo = Photo(
  id: 'photo',
  tripId: profileTrip,
  storagePath: 'photos/photo.webp',
  uploadedBy: profileViewer,
  uploadedAt: '2026-12-27',
  lat: null,
  lng: null,
  takenAt: null,
  displayUrl: '',
  thumbnailUrl: '',
);

Future<void> _open(WidgetTester tester, _Server server, {bool settle = true}) =>
    openHome(
      tester,
      server,
      settle: settle,
      overrides: [
        tripMetadataRepositoryProvider.overrideWithValue(
          TripMetadataRepository(client: sl<SupabaseClient>()),
        ),
      ],
    );

/// 화면이 지금 보여 주는 여행.
TripWorkspace _shown(WidgetTester tester) =>
    ProviderScope.containerOf(
          tester.element(find.byType(WorkspaceTabBar)),
          listen: false,
        )
        .read(currentUserTripWorkspaceProvider(profileTrip))
        .whenOrNull(success: (workspace) => workspace)!;

void _screenTest(
  String name,
  Future<void> Function(WidgetTester tester, _Server server) body, {
  String role = 'owner',
  Expense? savedExpense,
}) => testWidgets(name, (tester) async {
  final server = (await tester.runAsync(() async => _Server()))!;
  addTearDown(server.dispose);
  server.role = role;
  await http.runWithClient(() async {
    // 홈만 보고 앱을 끈다.
    await _open(tester, server);
    if (savedExpense != null) {
      await server.cache.saveWorkspaceCache(
        _key,
        _shown(tester).copyWith(expenses: [savedExpense]),
        isCurrent: () => true,
      );
    }
    await tester.pumpWidget(const SizedBox());
    await body(tester, server);
  }, () => server);
  expect(server.rejected, 0);
});

Future<void> _visit(WidgetTester tester, String tab) async {
  await tester.tap(
    find.descendant(of: find.byType(WorkspaceTabBar), matching: find.text(tab)),
  );
  for (var frame = 0; frame < 4; frame++) {
    await tester.pump();
  }
}

void main() {
  for (final (tab, section, retry, content) in [
    ('사진', WorkspaceSection.photos, '다시 시도', '공유된 사진 (0장)'),
    ('위시리스트', WorkspaceSection.shopping, '위시리스트를 불러오지 못했어요. 다시 시도', '기념 엽서'),
  ]) {
    _screenTest('저장 여행: 홈을 기다리던 $tab도 홈 재시도 뒤 읽힌다', (tester, server) async {
      final hold = server.hold = Completer<void>();
      await _open(tester, server, settle: false);
      await _visit(tester, tab);
      final scope = ProviderScope.containerOf(tester.element(find.byType(WorkspaceTabBar)));
      final status = workspaceReadStatusProvider(profileTrip);
      server.offline = true;
      hold.complete();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(scope.read(status).failed, contains(WorkspaceSection.metadata));
      final canRetry = find.text(retry).hitTestable().evaluate().isNotEmpty;
      await _visit(tester, '홈');
      server.offline = false;
      final reload = find.text('여행 정보 다시 불러오기');
      await tester.ensureVisible(reload);
      await tester.tap(reload);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await _visit(tester, tab);
      await tester.pump(const Duration(seconds: 1));
      expect(scope.read(status).loaded, contains(section));
      expect(find.byType(CircularProgressIndicator).hitTestable(), findsNothing);
      expect(find.text(content).hitTestable(), findsOneWidget);
      expect(canRetry, isTrue);
    });
  }

  for (final leaving in [false, true]) {
    final action = leaving ? '나가기' : '삭제';
    _screenTest('저장 여행: 마지막 $action 확인 중 여행이 사라지면 안내만 남는다', (
      tester,
      server,
    ) async {
      await _open(tester, server);
      final scope = ProviderScope.containerOf(tester.element(find.byType(WorkspaceTabBar)));
      final vm = scope.read(currentUserTripWorkspaceProvider(profileTrip).notifier);
      await tester.tap(find.text(leaving ? '여행 나가기' : '여행 관리'));
      await tester.pumpAndSettle();
      if (!leaving) {
        final delete = find.text('여행 삭제하기');
        await tester.ensureVisible(delete);
        await tester.tap(delete);
        await tester.pumpAndSettle();
      }
      expect(find.byType(AlertDialog), findsOneWidget);
      server.removed = true;
      await vm.refreshSections({WorkspaceSection.metadata});
      await tester.pumpAndSettle();
      expect(find.byType(WorkspaceTabBar), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, action));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(server.writes, isEmpty);
      expect(find.text(_refused).hitTestable(), findsOneWidget);
    }, role: leaving ? 'viewer' : 'owner');
  }

  for (final removed in [true, false]) {
    _screenTest('저장 여행: 일정 조회 실패와 여행 응답을 구별한다 (삭제: $removed)', (
      tester,
      server,
    ) async {
      server
        ..removed = removed
        ..failSchedules = true;
      await _open(tester, server);
      final saved = await server.cache.readWorkspaceCache(_key);
      expect(saved == null, removed);
      expect(find.byType(WorkspaceTabBar), removed ? findsNothing : findsOneWidget);
      expect(find.text(_refused), removed ? findsOneWidget : findsNothing);
    });
  }

  _screenTest('홈만 본 여행도 다시 열면 저장본이 먼저, 이어서 새 내용이 보인다', (tester, server) async {
    final hold = server.hold = Completer<void>();
    server.move();
    await _open(tester, server, settle: false);

    expect(find.text(_loading), findsNothing);
    expect(find.textContaining(_next), findsWidgets);

    hold.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining(_moved), findsWidgets);
    expect(find.textContaining(_next), findsNothing);
  });

  _screenTest('저장본을 보는 동안 안 읽은 탭을 비었다고 하지 않는다', (tester, server) async {
    final hold = server.hold = Completer<void>();
    await _open(tester, server, settle: false);
    for (final tab in ['경비', '사진', '위시리스트']) {
      await _visit(tester, tab);
      expect(
        find.byType(CircularProgressIndicator).hitTestable(),
        findsOneWidget,
        reason: tab,
      );
      expect(find.textContaining('없어요'), findsNothing, reason: tab);
      expect(find.textContaining('추가해'), findsNothing, reason: tab);
    }
    hold.complete();
    await tester.pumpAndSettle();
  });

  _screenTest('저장본에 있는 금액은 서버가 답하기 전이나 연결이 끊겨도 보이지 않는다', (
    tester,
    server,
  ) async {
    final hold = server.hold = Completer<void>();
    server.offline = true;
    void noAmount(String at) {
      expect(find.textContaining('987'), findsNothing, reason: at);
      expect(find.textContaining('저장된 저녁'), findsNothing, reason: at);
    }

    await _open(tester, server, settle: false);
    expect(find.textContaining(_next), findsWidgets);
    noAmount('답하기 전 홈');
    await _visit(tester, '경비');
    noAmount('답하기 전 경비');

    hold.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('경비를 불러오지 못했어요'), findsOneWidget);
    noAmount('끊긴 경비');
    await _visit(tester, '홈');
    expect(find.textContaining(_next), findsWidgets);
    expect(find.text('여행 정보 다시 불러오기'), findsOneWidget);
    noAmount('끊긴 홈');
  }, savedExpense: _expense('저장된 저녁'));

  _screenTest('홈을 당겨 새로 고치다 나간 여행임을 알면 저장본까지 지운다', (tester, server) async {
    await _open(tester, server);
    server.removed = true;
    await tester.fling(
      find.textContaining(_next).first,
      const Offset(0, 500),
      1000,
    );
    await tester.pumpAndSettle();
    expect(find.text(_refused), findsOneWidget);
    expect(find.textContaining(_next), findsNothing);
    expect(await server.cache.readWorkspaceCache(_key), isNull);

    // 비행기 모드로 다시 켜도 저장본이 열리지 않는다.
    await tester.pumpWidget(const SizedBox());
    server.offline = true;
    await _open(tester, server);
    expect(find.textContaining(_next), findsNothing);
    expect(find.byType(WorkspaceTabBar), findsNothing);
  });

  _screenTest('저장본을 보며 일정을 더하면 다른 읽기를 기다리지 않고 창이 닫힌다', (tester, server) async {
    // 일정을 쓰려면 로그인한 저장소가 필요하다.
    final client =
        (await tester.runAsync(() async {
          final client = SupabaseClient(
            'https://profile.invalid',
            'offline-fixture',
            httpClient: server,
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          );
          await client.auth.recoverSession(
            jsonEncode({
              'access_token': 'fixture',
              'token_type': 'bearer',
              'user': {
                'id': profileViewer,
                'app_metadata': <String, Object?>{},
                'user_metadata': <String, Object?>{},
                'aud': 'authenticated',
                'created_at': stamp,
              },
            }),
          );
          return client;
        }))!;
    addTearDown(client.dispose);
    sl
      ..unregister<TripRepository>()
      ..registerSingleton(
        TripRepository(
          client: client,
          currentUserIdReader: () => profileViewer,
        ),
      );
    final hold = server.hold = Completer<void>();
    await _open(tester, server, settle: false);
    await _visit(tester, '일정');
    await tester.tap(find.byTooltip('일정 추가'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(AddScheduleDialog), findsOneWidget);

    server.hold = null;
    final members = server.holdMembers = Completer<void>();
    await tester.enterText(find.byType(TextField).first, '온천');
    await tester.tap(find.text('등록 완료'));
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(AddScheduleDialog), findsNothing);
    expect(find.text('일정이 등록됐어요.'), findsOneWidget);
    expect([for (final (name, _) in server.writes) name], ['POST schedules']);
    ProviderContainer box() =>
        ProviderScope.containerOf(tester.element(find.byType(WorkspaceTabBar)));
    final status = workspaceReadStatusProvider(profileTrip);
    expect(
      box().read(status).loaded,
      isNot(contains(WorkspaceSection.members)),
    );

    // 늦던 멤버도 뒤에서 이어 읽혀 있다.
    members.complete();
    hold.complete();
    await tester.pumpAndSettle();
    expect(box().read(status).loaded, contains(WorkspaceSection.members));
  });

  _screenTest('저장본으로 연 관리 창이 새 제목과 날짜를 되돌리지 않는다', (tester, server) async {
    for (final typed in [null, '내가 바꾼 제목']) {
      final hold = server.hold = Completer<void>();
      server
        ..title = '태블릿에서 바꾼 제목'
        ..end = '2026-12-30';
      await _open(tester, server, settle: false);
      await tester.tap(find.text('여행 관리'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('관리 완료'), findsOneWidget);
      hold.complete();
      server.hold = null;
      await tester.pumpAndSettle();
      expect(_shown(tester).trip.title, server.title);

      if (typed != null) {
        await tester.enterText(find.byType(TextField).first, typed);
      }
      await tester.ensureVisible(find.text('관리 완료'));
      await tester.tap(find.text('관리 완료'));
      await tester.pumpAndSettle();
      final (_, sent) = server.writes.last;
      expect((sent! as Map)['p_patch'], {
        'title': typed ?? '태블릿에서 바꾼 제목',
        'start_date': '2026-12-27',
        'end_date': '2026-12-30',
      });
      // 다음 바퀴도 옛 저장본에서 시작한다.
      await tester.pumpWidget(const SizedBox());
      server
        ..title = '도쿄와 요코하마 겨울 여행'
        ..end = '2026-12-29';
      await _open(tester, server);
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final button in ['관리 완료', '여행 삭제하기']) {
    _screenTest('관리 창을 연 채 볼 수 없는 여행이 되면 $button를 눌러도 창만 닫힌다', (
      tester,
      server,
    ) async {
      final hold = server.hold = Completer<void>();
      await _open(tester, server, settle: false);
      await tester.tap(find.text('여행 관리'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('관리 완료'), findsOneWidget);
      server.removed = true;
      hold.complete();
      await tester.pumpAndSettle();
      expect(find.byType(WorkspaceTabBar), findsNothing);
      expect(find.text('관리 완료'), findsOneWidget);

      await tester.ensureVisible(find.text(button));
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('관리 완료'), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text(_refused).hitTestable(), findsOneWidget);
      expect(server.writes, isEmpty);
    });
  }

  _screenTest('서버가 답하기 전에는 나가기 창이 열리지 않는다', (tester, server) async {
    final hold = server.hold = Completer<void>();
    await _open(tester, server, settle: false);
    await tester.tap(find.text('여행 나가기'));
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(_loading), findsOneWidget);

    hold.complete();
    await tester.pumpAndSettle();
    await tester.tap(find.text('여행 나가기'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  }, role: 'viewer');

  _screenTest('저장본에 없던 내 찬성을 다시 눌러도 서버의 표를 지우지 않는다', (tester, server) async {
    server.schedules = [
      ...fiveVisits,
      visit(6, null, '가고 싶은 온천', status: 'wishlist'),
    ];
    await _open(tester, server);
    await tester.pumpWidget(const SizedBox());
    server.votes = [
      {
        'id': 'vote',
        'trip_id': profileTrip,
        'schedule_id': 'visit-6',
        'user_id': profileViewer,
        'vote': true,
        'created_at': stamp,
      },
    ];
    final hold = server.hold = Completer<void>();
    await _open(tester, server, settle: false);
    await _visit(tester, '일정');
    await tester.tap(find.text('가고 싶은 곳').hitTestable());
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    server.hold = null;
    await tester.tap(find.byIcon(Icons.thumb_up_alt_outlined));
    // 붙잡아 둔 답은 도시 정보도 막고 있어, 투표를 보낸 뒤에 푼다.
    for (var frame = 0; frame < 10 && server.writes.isEmpty; frame++) {
      await tester.pump();
    }
    hold.complete();
    await tester.pumpAndSettle();
    expect(
      [for (final (name, _) in server.writes) name],
      ['PATCH schedule_votes'],
    );
  });

  _screenTest('나간 여행은 저장본을 지우고 안내만 남긴다', (tester, server) async {
    final hold = server.hold = Completer<void>();
    server.removed = true;
    await _open(tester, server, settle: false);
    expect(find.textContaining(_next), findsWidgets);

    hold.complete();
    await tester.pumpAndSettle();
    expect(find.text(_refused), findsOneWidget);
    expect(find.textContaining(_next), findsNothing);
    expect(await server.cache.readWorkspaceCache(_key), isNull);

    // 다시 시도하다 연결이 끊겨도 이전 화면이 되살아나지 않는다.
    server.offline = true;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.textContaining(_next), findsNothing);

    // 다시 초대받으면 그대로 열린다.
    server
      ..offline = false
      ..removed = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.textContaining(_next), findsWidgets);
  });

  group('기기 파일', () {
    late Directory folder;
    late _Server server;
    late ProviderContainer box;
    final viewer = StateProvider<WorkspaceViewerIdentity?>(
      (_) =>
          const WorkspaceViewerIdentity(userId: profileViewer, generation: 1),
    );
    final trip = currentUserTripWorkspaceProvider(profileTrip);
    CurrentUserTripWorkspaceViewModel vm() => box.read(trip.notifier);
    File file([ViewerWorkspaceKey key = _key]) =>
        File('${folder.path}/${key.cacheFileName}');
    Map<String, dynamic> saved() =>
        (jsonDecode(file().readAsStringSync()) as Map)['workspace']
            as Map<String, dynamic>;

    setUp(() async {
      folder = await Directory.systemTemp.createTemp('moyeo-saved-home-');
      LocalCacheHelper.debugSetCacheDirectoryProvider(() async => folder);
      server = _Server();
      box = ProviderContainer(
        overrides: [
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => ref.watch(viewer),
          ),
        ],
      );
      addTearDown(() async {
        box.dispose();
        await server.dispose();
        LocalCacheHelper.debugSetCacheDirectoryProvider(null);
        await folder.delete(recursive: true);
      });
    });

    test('안 읽은 목록은 적지 않고, 홈 자료가 바뀌면 읽은 것만 합쳐 적는다', () async {
      await vm().ensureHome();
      expect(saved()['schedules'], hasLength(fiveVisits.length));
      for (final unread in ['expenses', 'photos', 'shoppingItems']) {
        expect(saved(), isNot(contains(unread)));
      }

      await vm().ensureSections({WorkspaceSection.expenses});
      server.move();
      await vm().refreshSections({WorkspaceSection.schedules});
      expect(jsonEncode(saved()['schedules']), contains(_moved));
      expect(saved()['expenses'], isNotEmpty);
      expect(saved(), isNot(contains('photos')));
    });

    test('홈만 다시 읽어도 전에 받은 경비와 사진을 지우지 않고, 남의 개인 경비는 버린다', () async {
      await vm().ensureHome();
      await LocalCacheHelper.saveWorkspaceCache(
        _key,
        box
            .read(trip)
            .whenOrNull(success: (w) => w)!
            .copyWith(expenses: [_expense('내 간식')], photos: [_photo]),
      );
      final raw = jsonDecode(file().readAsStringSync()) as Map<String, dynamic>;
      (raw['workspace']['expenses'] as List).add(
        _expense('남의 선물', owner: 'someone-else').toJson(),
      );
      file().writeAsStringSync(jsonEncode(raw));

      server.move();
      box.invalidate(trip);
      box.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: profileViewer,
        generation: 2,
      );
      await vm().ensureHome();
      expect(jsonEncode(saved()['schedules']), contains(_moved));
      expect(
        [for (final e in saved()['expenses'] as List) e['title']],
        ['내 간식'],
      );
      expect(saved()['photos'], hasLength(1));
    });

    /// 옛 홈을 저장하고 앱을 새로 켠 뒤, 서버 답을 기다리며 저장본을 보는 상태.
    Future<(Completer<void>, Future<void>)> watching() async {
      server.schedules = [
        ...fiveVisits,
        visit(6, null, '가고 싶은 온천', status: 'wishlist'),
      ];
      await vm().ensureHome();
      final hold = server.hold = Completer<void>();
      box.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: profileViewer,
        generation: 2,
      );
      final seeded = Completer<void>();
      final watch = box.listen(trip, (_, next) {
        if (next.whenOrNull(success: (_) => true) == true &&
            !seeded.isCompleted) {
          seeded.complete();
        }
      });
      final home = vm().ensureHome();
      await seeded.future.timeout(const Duration(seconds: 3));
      watch.close();
      server
        ..hold = null
        ..title = '새 제목'
        ..role = 'editor'
        ..schedules = [
          for (final row in server.schedules)
            if (row['title'] == _next) {...row, 'title': _moved} else row,
        ];
      return (hold, home);
    }

    final edits = <String, Future<void> Function()>{
      '투표':
          () => box
              .read(tripScheduleViewModelProvider(profileTrip).notifier)
              .setWishlistVote(
                scheduleId: 'visit-6',
                userId: profileViewer,
                vote: true,
              ),
      // 일정 추가가 저장한 뒤에 부르는 것과 같다.
      '추가':
          () => vm().refreshSections({
            WorkspaceSection.schedules,
            WorkspaceSection.places,
          }, afterWrite: true),
      '삭제':
          () => box
              .read(tripScheduleViewModelProvider(profileTrip).notifier)
              .deleteSchedule('visit-1'),
      '순서 변경': () async {
        final vm = box.read(
          tripScheduleViewModelProvider(profileTrip).notifier,
        );
        final rows = box.read(trip).whenOrNull(success: (w) => w.schedules)!;
        vm.initialize(rows);
        final day = [
          for (final row in rows)
            if (row.status != 'wishlist') row,
        ];
        const at = '2026-12-28';
        final move = ScheduleMove(day.first, {at: day}, (day: at, position: 2));
        server.moved = [
          for (final row in move.preview.values)
            {
              'id': row.id,
              'trip_id': profileTrip,
              'sort_order': row.sortOrder,
              'local_start_date': row.localStartDate,
              'local_end_date': row.localEndDate,
              'start_at': row.startAt,
              'end_at': row.endAt,
            },
        ];
        expect(
          await vm.reorderToDay(
            scheduleId: day.first.id,
            targetDayKey: at,
            targetPosition: 2,
            tripStartDate: server.start,
          ),
          isNull,
        );
      },
    };
    for (final MapEntry(key: name, value: edit) in edits.entries) {
      test('저장본을 보며 $name해도 나머지 홈까지 새로 읽는다', () async {
        final (hold, home) = await watching();
        // 고친 것 말고는 아무것도 부르지 않고 홈이 새것이 되기를 기다린다.
        final read = Completer<void>();
        final status = workspaceReadStatusProvider(profileTrip);
        final watch = box.listen(status, (_, next) {
          if (!read.isCompleted &&
              next.loaded.containsAll({
                WorkspaceSection.metadata,
                WorkspaceSection.members,
                WorkspaceSection.places,
                WorkspaceSection.schedules,
                WorkspaceSection.votes,
              })) {
            read.complete();
          }
        });
        await edit();
        await read.future.timeout(const Duration(seconds: 3));
        watch.close();
        await box.pump();
        final now = box.read(trip).whenOrNull(success: (w) => w)!;
        expect(now.trip.title, '새 제목');
        expect(now.members.first.role, 'editor');
        expect(now.schedules.map((s) => s.title), contains(_moved));
        expect(box.read(status).failed, isEmpty);
        expect(box.read(status).canWrite(WorkspaceSection.members), isTrue);
        // 홈은 이미 다 읽었으니, 적는 중인 파일만 기다린다.
        await vm().ensureHome();
        expect(jsonEncode(saved()['schedules']), contains(_moved));

        // 취소된 옛 답이 늦게 와도 덮지 않는다.
        hold.complete();
        await home;
        expect(box.read(trip).whenOrNull(success: (w) => w), now);
      });
    }

    test('저장본을 보며 연 탭의 읽기는 다른 수정에 묻히지 않는다', () async {
      final (hold, home) = await watching();
      final shopping = vm().ensureSections({WorkspaceSection.shopping});
      await edits['투표']!();
      hold.complete();
      await (home, shopping).wait.timeout(const Duration(seconds: 3));
      expect(
        box.read(workspaceReadStatusProvider(profileTrip)).loaded,
        contains(WorkspaceSection.shopping),
      );
    });

    test('쓰다 만 임시 파일도 로그아웃 때 지운다', () async {
      await vm().ensureHome();
      final left = File('${file().path}.99.1.pending')..writeAsStringSync('{');
      final other = File(
        '${file(const ViewerWorkspaceKey(userId: 'other', tripId: profileTrip)).path}.99.2.pending',
      )..writeAsStringSync('{');
      await const LocalWorkspaceCacheCleaner().clearViewerCaches(profileViewer);
      expect(left.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
    });

    test('홈을 읽는 중에 로그아웃하면 파일이 생기지 않고, 다른 계정에는 보이지 않는다', () async {
      await vm().ensureHome();
      expect(file().existsSync(), isTrue);
      box.read(viewer.notifier).state = null;
      await const LocalWorkspaceCacheCleaner().clearViewerCaches(profileViewer);
      expect(folder.listSync(), isEmpty);

      box.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: profileViewer,
        generation: 2,
      );
      final hold = server.hold = Completer<void>();
      final late = vm().ensureHome();
      box.read(viewer.notifier).state = null;
      await const LocalWorkspaceCacheCleaner().clearViewerCaches(profileViewer);
      hold.complete();
      await late;
      expect(folder.listSync(), isEmpty);

      server.hold = null;
      box.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: profileViewer,
        generation: 3,
      );
      await vm().ensureHome();
      server.offline = true;
      box.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: 'other-viewer',
        generation: 4,
      );
      await vm().ensureHome();
      expect(box.read(trip).whenOrNull(success: (w) => w), isNull);
      expect(file().existsSync(), isTrue);
    });
  });
}
