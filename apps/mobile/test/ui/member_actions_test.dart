import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/screens/member_management_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import '../../tool/profile_support/fixture.dart';
import '../presentation/dashboard/home_phase_fixture.dart';
import '../support/golden_fonts.dart';

class _Members extends Fake implements TripRepository {
  _Members(this.members);
  List<TripMember> members;
  final calls = <String>[];
  Completer<void>? pending;
  bool rejected = false;

  /// 요청은 반영됐지만 답이 오지 않는다.
  bool lost = false;
  bool recheck = false;
  final checked = <String>[];
  Result<TripWorkspace, Exception> get _all => Result.success(
    TripWorkspace(
      trip: const Trip(
        id: profileTrip,
        title: '도쿄와 요코하마 겨울 여행',
        startDate: '2026-12-27',
        endDate: '2026-12-29',
        description: '',
        baseCurrency: 'KRW',
      ),
      members: members,
      places: const [],
      schedules: const [],
      expenses: const [],
      photos: const [],
      scheduleVotes: const [],
      shoppingItems: const [],
    ),
  );
  @override
  Future<Result<TripWorkspace, Exception>> getWorkspaceSections(
    String tripId,
    Set<WorkspaceSection> sections, {
    TripWorkspace? base,
    Future<List<Expense>> Function()? completeExpenses,
    bool Function()? current,
  }) async {
    calls.add('read');
    return _all;
  }

  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) async {
    calls.add('read');
    return _all;
  }

  @override
  Future<Result<void, Exception>> transferTripOwnership({
    required String tripId,
    required String newOwnerId,
  }) async {
    calls.add('transfer $newOwnerId');
    await pending?.future;
    if (lost) {
      members = [
        for (final m in members)
          m.copyWith(
            role:
                m.id == newOwnerId
                    ? 'owner'
                    : m.role == 'owner'
                    ? 'editor'
                    : m.role,
          ),
      ];
      return const Result.failure(TripRemovalFailure.unknown);
    }
    if (rejected) return Result.failure(Exception('권한 없음'));
    return const Result.success(null);
  }

  @override
  Future<Result<void, Exception>> removeMember({
    required String tripId,
    required String userId,
  }) async {
    calls.add('remove $userId');
    await pending?.future;
    if (!rejected) members = members.where((m) => m.id != userId).toList();
    if (lost) {
      return const Result.failure(TripRemovalFailure.unknown);
    }
    if (rejected) return Result.failure(Exception('권한 없음'));
    return const Result.success(null);
  }

  @override
  Future<MemberRoleCasResult> compareAndSetMemberRole({
    required String tripId,
    required String userId,
    required String role,
  }) async {
    calls.add('role $userId $role');
    await pending?.future;
    members = [
      for (final m in members)
        m.id == userId ? m.copyWith(role: role) : m,
    ];
    if (recheck) return const MemberRoleCasResult.needsRecheck();
    return const MemberRoleCasResult.applied();
  }

  @override
  Future<MemberRoleReadResult> readMemberRole({
    required String tripId,
    required String userId,
  }) async {
    checked.add(tripId);
    return MemberRoleReadResult.found(members.singleWhere((m) => m.id == userId).role);
  }
}

TripMember _m(String id, String name, String role) =>
    TripMember(id: id, name: name, role: role, status: 'accepted');
final cases = <String, List<TripMember>>{
  'several': [
    _m(profileViewer, '하늘', 'owner'),
    _m('m1', '바다', 'editor'),
    _m('m2', '유리', 'viewer'),
    _m('m3', '민준', 'editor'),
  ],
  'alone': [_m(profileViewer, '하늘', 'owner')],
  'long': [
    _m(profileViewer, '제갈하늘바다별구름', 'owner'),
    _m('m1', '김수한무거북이와두루미삼천갑자', 'editor'),
    _m('m2', 'Alexandria Montgomery', 'viewer'),
    _m('m3', '남궁민준서연유리바다', 'editor'),
  ],
  'mate': [
    _m('m0', '하늘', 'owner'),
    _m(profileViewer, '바다', 'editor'),
    _m('m2', '유리', 'viewer'),
    _m('m3', '민준', 'editor'),
  ],
};

void main() {
  setUpAll(loadGoldenFonts);
  Future<_Members> open(
    WidgetTester t,
    List<TripMember> members, {
    Size size = duo,
    double scale = 1,
    bool dark = false,
  }) async {
    final server = (await t.runAsync(() async => HomeServer()))!;
    addTearDown(server.dispose);
    final repository = _Members(members);
    await http.runWithClient(
      () => openHome(
        t,
        server,
        size: size,
        scale: scale,
        dark: dark,
        home: const MemberManagementScreen(tripId: profileTrip),
        overrides: [tripRepositoryProvider.overrideWithValue(repository)],
      ),
      () => server,
    );
    return repository;
  }

  for (final (kick, recheck) in [(false, false), (false, true), (true, false), (true, true)]) {
    final action = kick ? '내보내기' : '역할 변경';
    testWidgets('$action 뒤 떠나도 원래 여행에 반영한다: 재확인 $recheck', (t) async {
      final server = (await t.runAsync(() async => HomeServer()))!;
      addTearDown(server.dispose);
      final repo = _Members(cases['several']!)
        ..pending = Completer<void>()
        ..recheck = recheck
        ..lost = kick && recheck;
      await openHome(t, server,
        size: const Size(390, 844),
        overrides: [tripRepositoryProvider.overrideWithValue(repo)],
      );
      final nav = t.state<NavigatorState>(find.byType(Navigator).first);
      void push() => unawaited(nav.push(MaterialPageRoute<void>(
        builder: (_) => const MemberManagementScreen(tripId: profileTrip),
      )));
      push();
      await t.pumpAndSettle();
      await t.tap(find.text('바다'));
      await t.pumpAndSettle();
      if (kick) {
        await t.tap(find.text('내보내기'));
        await t.pumpAndSettle();
        await t.tap(find.text('내보내기').last);
      } else {
        await t.tap(find.widgetWithText(ListTile, '게스트'));
      }
      await t.pumpAndSettle();
      await t.tap(find.text('여행 홈'));
      await t.pumpAndSettle();
      repo.pending!.complete();
      await t.pumpAndSettle();
      push();
      await t.pumpAndSettle();
      if (kick) {
        expect(find.text('바다'), findsNothing);
        expect(find.text('유리'), findsOneWidget);
        expect(repo.calls.where((c) => c.startsWith('remove')), ['remove m1']);
        if (recheck) expect(find.textContaining('내보냈는지 확인하지 못했어요'), findsOneWidget);
      } else {
        expect(repo.checked, [if (recheck) profileTrip]);
        expect(find.text('게스트'), findsNWidgets(2));
      }
      expect(find.text('메이트'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  }

  for (final item in cases.entries) {
    for (final size in const [
      duo,
      Size(320, 568),
      Size(390, 844),
      Size(669, 951),
    ]) {
      testWidgets('${item.key} $size 역할과 사람 이름은 안전한 폭 안에 남는다', (t) async {
        final repo = await open(t, item.value, size: size, scale: 1.2);
        expect(repo.calls, ['read']);
        expect(find.text('역할 안내'), findsOneWidget);
        final alone = item.key == 'alone';
        final owner = item.key != 'mate';
        expect(
          find.textContaining('바로 적용돼요'),
          owner && !alone ? findsOneWidget : findsNothing,
        );
        expect(
          find.textContaining('여행장만 바꿀 수 있어요'),
          owner ? findsNothing : findsOneWidget,
        );
        for (final person in item.value) {
          final name = find.text(
            person.name + (person.id == profileViewer ? ' (나)' : ''),
          );
          await t.ensureVisible(name);
          await t.pumpAndSettle();
          expect(
            t.getTopRight(name).dx,
            lessThanOrEqualTo(size == duo ? 382 : size.width),
          );
          await t.tap(name);
          await t.pumpAndSettle();
          if (owner && person.role != 'owner') {
            expect(find.byType(BottomSheet), findsOneWidget);
            for (final tile in t.elementList(find.byType(ListTile))) {
              expect(
                t.getTopRight(find.byWidget(tile.widget)).dx,
                lessThanOrEqualTo(size == duo ? 382 : size.width),
              );
            }
            await t.binding.handlePopRoute();
            await t.pumpAndSettle();
            expect(find.byType(SnackBar), findsNothing);
          } else {
            expect(find.byType(BottomSheet), findsNothing);
          }
        }
        expect(repo.calls, ['read']);
      });
    }
  }

  testWidgets('Tab으로 관리할 멤버에 초점을 옮기고 Enter로 그 멤버의 메뉴를 연다', (t) async {
    final repo = await open(t, cases['several']!);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(Focus.of(t.element(find.text('바다'))).hasPrimaryFocus, isTrue);

    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(find.widgetWithText(BottomSheet, '바다'), findsOneWidget);
    expect(repo.calls, ['read']);
  });

  Future<void> expectStaleRemoval(
    WidgetTester t,
    TripMember Function(TripMember) change, {
    bool inDialog = false,
  }) async {
    final repo = await open(t, cases['several']!);
    final name = find.text('바다');
    final scope = ProviderScope.containerOf(t.element(name), listen: false);
    await t.tap(name);
    await t.pumpAndSettle();
    if (inDialog) {
      await t.tap(find.text('내보내기'));
      await t.pumpAndSettle();
      expect(find.text('바다 님을 여행에서 내보낼까요?'), findsOneWidget);
    }

    final updated = change(repo.members.singleWhere((m) => m.id == 'm1'));
    repo.members = [
      for (final m in repo.members) m.id == updated.id ? updated : m,
    ];
    await scope
        .read(currentUserTripWorkspaceProvider(profileTrip).notifier)
        .refreshSections({WorkspaceSection.members});
    await t.pumpAndSettle();
    await t.tap(find.text('내보내기'));
    await t.pumpAndSettle();

    expect(repo.calls, ['read', 'read']);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text(updated.name), findsOneWidget);
    expect(find.text('바다 님을 내보냈어요.'), findsNothing);
    expect(find.text('멤버 정보가 바뀌었어요. 다시 확인해 주세요.'), findsOneWidget);
  }

  testWidgets('메뉴를 연 사이 역할이 바뀌면 내보내기 확인 대신 다시 확인하라고 알린다', (t) async {
    await expectStaleRemoval(t, (m) => m.copyWith(role: 'viewer'));
  });

  testWidgets('메뉴를 연 사이 이름이 바뀌면 내보내기 확인 대신 다시 확인하라고 알린다', (t) async {
    await expectStaleRemoval(t, (m) => m.copyWith(name: '하람'));
  });

  testWidgets('내보내기 확인 중 이름이 바뀌면 요청하지 않고 다시 확인하라고 알린다', (t) async {
    await expectStaleRemoval(t, (m) => m.copyWith(name: '하람'), inDialog: true);
  });

  for (final action in ['여행장 넘기기', '내보내기']) {
    testWidgets('$action 실패하면 까닭을 알려 준다', (t) async {
      final repo = await open(t, cases['several']!);
      repo.rejected = true;
      await t.tap(find.text('바다'));
      await t.pumpAndSettle();
      await t.tap(find.text(action));
      await t.pumpAndSettle();
      await t.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextButton),
            )
            .last,
      );
      await t.pumpAndSettle();
      expect(
        find.text(
          action == '내보내기' ? '내보내지 못했어요. 권한 없음' : '여행장을 넘기지 못했어요. 권한 없음',
        ),
        findsOneWidget,
      );
      expect(repo.calls, hasLength(2));
    });
  }
  for (final (action, notice) in [
    ('내보내기', '바다 님을 내보냈는지 확인하지 못했어요. 멤버 목록을 확인해 주세요.'),
    ('여행장 넘기기', '여행장을 넘겼는지 확인하지 못했어요. 멤버 목록을 확인해 주세요.'),
  ]) {
    testWidgets('$action 답만 끊기면 실패라고 하지 않고 바뀐 목록을 보여 준다', (t) async {
      final repo = await open(t, cases['several']!);
      repo.lost = true;
      await t.tap(find.text('바다'));
      await t.pumpAndSettle();
      await t.tap(find.text(action));
      await t.pumpAndSettle();
      await t.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextButton),
            )
            .last,
      );
      await t.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);
      expect(repo.calls.last, 'read');
      if (action == '내보내기') {
        expect(find.text('바다'), findsNothing);
      } else {
        expect(find.text('메이트'), findsNWidgets(2));
      }
    });
  }
  for (final (action, request) in [
    ('메이트', ''),
    ('게스트', 'role m1 viewer'),
    ('내보내기', 'remove m1'),
    ('여행장 넘기기', 'transfer m1'),
  ]) {
    final confirm = action == '내보내기' || action == '여행장 넘기기';
    for (final cancel in [false, if (confirm) true]) {
      testWidgets('$action 취소=$cancel 확인과 요청 순서를 지키고 중복을 막는다', (t) async {
        final repo = await open(t, cases['several']!);
        final point = t.getCenter(find.text('바다'));
        await t.tapAt(point);
        await t.tapAt(point);
        await t.pumpAndSettle();
        expect(find.byType(BottomSheet, skipOffstage: false), findsOneWidget);
        repo.pending = Completer<void>();
        final tile = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(action),
        );
        await t.tap(tile);
        await t.pumpAndSettle();
        expect(find.byType(BottomSheet), findsNothing);
        if (confirm) {
          expect(repo.calls, ['read']);
          expect(find.textContaining('바다 님'), findsOneWidget);
          final buttons = find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextButton),
          );
          await t.tap(buttons.at(cancel ? 0 : 1));
          await t.pumpAndSettle();
        }
        if (cancel || request.isEmpty) {
          expect(repo.calls, ['read']);
          expect(find.byType(SnackBar), findsNothing);
          return;
        }
        expect(repo.calls, ['read', request]);
        await t.tapAt(point);
        await t.pump();
        expect(find.byType(BottomSheet), findsNothing);
        repo.pending!.complete();
        await t.pumpAndSettle();
        expect(repo.calls, ['read', request, 'read']);
        if (action == '내보내기') expect(find.text('바다 님을 내보냈어요.'), findsOneWidget);
      });
    }
  }
}
