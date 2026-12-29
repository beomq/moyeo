import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_tab.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_list_view.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const editor = TripMember(
    id: 'me',
    name: '여행자',
    role: 'editor',
    status: 'pending',
  );
  final viewer = editor.copyWith(role: 'viewer', status: 'accepted');

  for (final (label, members, userId, manage, participate) in [
    ('여행장', _trip.members, 'me', true, false),
    ('대기 중인 편집자', [editor], 'me', true, false),
    ('미가입', <TripMember>[], 'me', false, false),
    ('다른 사람', _trip.members, 'other', false, false),
    ('로그아웃', [editor.copyWith(id: '')], null, false, false),
    ('빈 아이디', [viewer.copyWith(id: '')], '', false, true),
    ('초대 대기', [viewer.copyWith(status: 'pending')], 'me', false, false),
    ('활성 참여자', [viewer.copyWith(status: 'active')], 'me', false, true),
    ('마지막 기록이 열람자', [editor, viewer], 'me', false, true),
    ('마지막 기록이 편집자', [viewer, editor], 'me', true, false),
  ]) {
    testWidgets('$label: 화면에 전달된 여행의 권한으로 일정 동작을 표시한다', (tester) async {
      await _mount(tester, _trip.copyWith(members: members), userId: userId);
      _expectActions(tester, manage: manage, participate: participate);
    });
  }

  testWidgets('갱신 중 목록에 남은 여행장 권한으로 이전 관리 버튼을 실행할 수 없다', (tester) async {
    final container = await _mount(tester, _trip);
    final open =
        tester
            .widget<TextButton>(
              find.descendant(
                of: find.byTooltip('여행 관리'),
                matching: find.bySubtype<TextButton>(),
              ),
            )
            .onPressed;
    expect(open, isNotNull);

    container.read(_loading.notifier).state = true;
    container.read(_shown.notifier).state = _trip.copyWith(members: [viewer]);
    await tester.pump();
    final list = tester.widget<ScheduleListView>(find.byType(ScheduleListView));
    expect(list.memo.workspace.members.single.role, 'owner');
    _expectActions(tester, manage: false, participate: true);

    open!();
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('로그인 사용자가 바뀌면 이전 관리 권한이 사라지고 여행 갱신 뒤 새 역할을 따른다', (tester) async {
    final container = await _mount(tester, _trip);
    _expectActions(tester, manage: true, participate: false);
    container.read(_userId.notifier).state = 'other';
    await tester.pump();
    await tester.tap(find.text('5'));
    await tester.pump();
    _expectActions(tester, manage: false, participate: false);
    expect(
      tester
          .widget<ScheduleListView>(find.byType(ScheduleListView))
          .currentUserId,
      'other',
    );

    container.read(_shown.notifier).state = _trip.copyWith(
      trip: _trip.trip.copyWith(id: 'second'),
      members: [..._trip.members, viewer.copyWith(id: 'other')],
    );
    await tester.pump();
    _expectActions(tester, manage: false, participate: true);
  });

  testWidgets('도시 보기 중 편집 권한을 잃으면 일정 추가가 사라지고 날짜 선택은 남는다', (tester) async {
    final container = await _mount(tester, _trip);
    await tester.tap(find.text('5'));
    await tester.pump();
    await tester.tap(find.text('도시별'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('일정 추가'), findsOneWidget);

    container.read(_shown.notifier).state = _trip.copyWith(members: [viewer]);
    await tester.pumpAndSettle();
    expect(find.byTooltip('일정 추가'), findsNothing);
    await tester.tap(find.text('날짜별'));
    await tester.pumpAndSettle();
    _expectActions(tester, manage: false, participate: true);
    final list = tester.widget<ScheduleListView>(find.byType(ScheduleListView));
    expect(list.selectedDate, '2026-06-05');
  });
}

void _expectActions(
  WidgetTester tester, {
  required bool manage,
  required bool participate,
}) {
  final management = manage ? findsOneWidget : findsNothing;
  expect(find.byTooltip('여행 관리'), management);
  expect(find.byKey(const Key('schedule-reorder')), management);
  expect(find.byTooltip('일정 추가'), management);
  expect(
    find.byKey(const Key('schedule-personal-dates')),
    participate ? findsOneWidget : findsNothing,
  );
  final list = tester.widget<ScheduleListView>(find.byType(ScheduleListView));
  expect(list.isViewer, !manage);
}

final _shown = StateProvider<TripWorkspace>((ref) => _trip);
final _userId = StateProvider<String?>((ref) => 'me');
final _loading = StateProvider<bool>((ref) => false);

Future<ProviderContainer> _mount(
  WidgetTester tester,
  TripWorkspace workspace, {
  String? userId = 'me',
}) async {
  final container = ProviderContainer(
    overrides: [
      currentUserProvider.overrideWith((ref) {
        final id = ref.watch(_userId);
        if (id == null) return null;
        return User(
          id: id,
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-06-01T00:00:00Z',
        );
      }),
      currentWorkspaceViewerProvider.overrideWith((ref) {
        final id = ref.watch(_userId);
        if (id == null) return null;
        return WorkspaceViewerIdentity(userId: id, generation: 1);
      }),
      currentUserTripWorkspaceProvider.overrideWith(_Workspace.new),
      tripScheduleViewModelProvider.overrideWith(_Schedule.new),
      globalItineraryControllerProvider.overrideWith(_Itinerary.new),
    ],
  );
  addTearDown(container.dispose);
  container.read(_shown.notifier).state = workspace;
  container.read(_userId.notifier).state = userId;
  final schedule = GlobalKey<TripScheduleTabState>();
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: lightTheme,
        home: Consumer(
          builder: (context, ref, child) {
            final shown = ref.watch(_shown);
            final id = ref.watch(currentUserProvider)?.id;
            return Scaffold(
              bottomNavigationBar: ScheduleAddRow.forWorkspace(
                shown,
                id,
                schedule,
              ),
              body: NestedScrollView(
                controller: scroll,
                headerSliverBuilder:
                    (context, _) => [
                      WorkspaceSliverHeader(
                        workspace: shown,
                        scrollController: scroll,
                        dDayText: '',
                        selectedIndex: 1,
                        onTabSelected: (_) {},
                      ),
                    ],
                body: TripScheduleTab(key: schedule, workspace: shown),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

class _Workspace extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      ref.watch(_loading)
          ? const TripWorkspaceState.loading()
          : TripWorkspaceState.success(
            _trip.copyWith(trip: _trip.trip.copyWith(id: tripId)),
          );

  @override
  Future<Result<TripWorkspace, Exception>> refreshSections(
    Set<WorkspaceSection> sections, {
    bool afterWrite = false,
  }) async => const Result.success(_trip);
}

class _Schedule extends TripScheduleViewModel {
  @override
  List<ScheduleItem> build(String arg) => const [];
}

class _Itinerary extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) => const GlobalItineraryState();
}

const _trip = TripWorkspace(
  trip: Trip(
    id: 'first',
    title: '여행',
    startDate: '2026-06-04',
    endDate: '2026-06-05',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [TripMember(id: 'me', name: '여행장', role: 'owner', status: 'active')],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);
