import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/screens/member_management_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  for (final queued in [false, true]) {
    testWidgets('다른 재조회가 성공하면 실패 안내만 닫는다 (대기: $queued)', (tester) async {
      await tester.pumpWidget(
        const _HeaderHarness(user: _owner, viewer: _ownerViewer),
      );
      final context = tester.element(find.byType(WorkspaceSliverHeader));
      final container = ProviderScope.containerOf(context, listen: false);
      final status = container.read(
        workspaceReadStatusProvider('trip-1').notifier,
      );
      final messenger = ScaffoldMessenger.of(context);
      if (queued) {
        messenger.showSnackBar(const SnackBar(content: Text('다른 작업 안내')));
        await tester.pumpAndSettle();
      }
      status.state = const WorkspaceReadStatus(
        saved: true,
        failed: {WorkspaceSection.photos},
      );
      await tester.pumpAndSettle();
      if (!queued) expect(find.text('다시 불러오기'), findsOneWidget);

      status.state = const WorkspaceReadStatus(
        loaded: {WorkspaceSection.photos},
      );
      await tester.pumpAndSettle();
      if (queued) {
        expect(find.text('다른 작업 안내'), findsOneWidget);
        messenger.hideCurrentSnackBar();
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('저장은 완료되었지만'), findsNothing);
      expect(find.text('다시 불러오기'), findsNothing);
    });
  }

  testWidgets('같은 조회 실패가 유지될 때 안내가 중복으로 쌓이지 않는다', (tester) async {
    await tester.pumpWidget(
      const _HeaderHarness(user: _owner, viewer: _ownerViewer),
    );
    final context = tester.element(find.byType(WorkspaceSliverHeader));
    final container = ProviderScope.containerOf(context, listen: false);
    final status = container.read(
      workspaceReadStatusProvider('trip-1').notifier,
    );
    for (final loaded in [
      WorkspaceSection.members,
      WorkspaceSection.metadata,
    ]) {
      status.state = WorkspaceReadStatus(
        loaded: {loaded},
        saved: true,
        failed: const {WorkspaceSection.photos},
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('다시 불러오기'), findsOneWidget);
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await tester.pumpAndSettle();
    expect(find.text('다시 불러오기'), findsNothing);
  });

  testWidgets('late-reload saved metadata offers read-only retry', (
    tester,
  ) async {
    final metadata = _Metadata();
    final trips = _OfflineOnce();
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(_owner),
        currentWorkspaceViewerProvider.overrideWithValue(_ownerViewer),
        tripRepositoryProvider.overrideWithValue(trips),
        tripMetadataRepositoryProvider.overrideWithValue(metadata),
        workspaceCacheStoreProvider.overrideWithValue(
          _EmptyWorkspaceCacheStore(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final provider = currentUserTripWorkspaceProvider('trip-1');
    await container.read(provider.notifier).ensureWorkspace();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                WorkspaceSliverHeader(
                  workspace: _workspace,
                  dDayText: 'D-8',
                  selectedIndex: 0,
                  onTabSelected: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await container
        .read(provider.notifier)
        .patchTripMetadata(const TripTreasurerPatch('editor-1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('저장은 완료되었지만'), findsOneWidget);
    expect((metadata.writes, trips.reads), (1, 1));
    await tester.tap(find.text('다시 불러오기'));
    await tester.pumpAndSettle();
    expect((metadata.writes, trips.reads), (1, 2));
    expect(find.textContaining('저장은 완료되었지만'), findsNothing);
    expect(
      container.read(workspaceReadStatusProvider('trip-1')).failed,
      isEmpty,
    );
  });

  testWidgets('첫 재시도도 실패하면 다시 읽을 수 있고 저장은 반복하지 않는다', (tester) async {
    final metadata = _Metadata();
    final trips = _OfflineOnce()..failures = 2;
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWithValue(_owner),
        currentWorkspaceViewerProvider.overrideWithValue(_ownerViewer),
        tripRepositoryProvider.overrideWithValue(trips),
        tripMetadataRepositoryProvider.overrideWithValue(metadata),
        workspaceCacheStoreProvider.overrideWithValue(
          _EmptyWorkspaceCacheStore(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final provider = currentUserTripWorkspaceProvider('trip-1');
    await container.read(provider.notifier).ensureWorkspace();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                WorkspaceSliverHeader(
                  workspace: _workspace,
                  dDayText: 'D-8',
                  selectedIndex: 0,
                  onTabSelected: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await container
        .read(provider.notifier)
        .patchTripMetadata(const TripTreasurerPatch('editor-1'));
    await tester.pumpAndSettle();
    for (final reads in [1, 2]) {
      expect((metadata.writes, trips.reads), (1, reads));
      await tester.tap(find.text('다시 불러오기'));
      await tester.pumpAndSettle();
    }
    expect((metadata.writes, trips.reads), (1, 3));
    expect(find.text('다시 불러오기'), findsNothing);
  });

  testWidgets(
    'baseline: tapping the visible member action invokes its navigation callback once',
    (tester) async {
      // Given
      final navigatorObserver = _CountingNavigatorObserver();
      await tester.pumpWidget(
        _HeaderHarness(
          user: _owner,
          viewer: _ownerViewer,
          navigatorObserver: navigatorObserver,
        ),
      );
      final pushesBeforeTap = navigatorObserver.pushCount;

      // When
      final memberAction = _action('멤버 권한 관리');
      await tester.tap(memberAction);
      await tester.pumpAndSettle();

      // Then
      expect(navigatorObserver.pushCount - pushesBeforeTap, 1);
      expect(find.byType(MemberManagementScreen), findsOneWidget);
    },
  );

  testWidgets(
    'baseline: resolved owner and non-owner identities render distinct action matrices',
    (tester) async {
      await tester.pumpWidget(
        const _HeaderHarness(
          key: ValueKey('owner'),
          user: _owner,
          viewer: _ownerViewer,
        ),
      );

      expect(_action('뒤로가기'), findsOneWidget);
      expect(_action('멤버 권한 관리'), findsOneWidget);
      expect(_action('여행 관리'), findsOneWidget);
      expect(_action('여행 나가기'), findsNothing);

      await tester.pumpWidget(
        const _HeaderHarness(
          key: ValueKey('mate'),
          user: _mate,
          viewer: _mateViewer,
        ),
      );

      expect(_action('뒤로가기'), findsOneWidget);
      expect(_action('멤버 권한 관리'), findsOneWidget);
      expect(_action('여행 관리'), findsNothing);
      expect(_action('여행 나가기'), findsOneWidget);
      // 막 초대받은 사람에게 나가기가 가장 센 단추여서는 안 된다.
      expect(_fill(tester, '여행 나가기'), _fill(tester, '멤버 권한 관리'));

      await tester.pumpWidget(
        const _HeaderHarness(
          key: ValueKey('editor'),
          user: _editor,
          viewer: _editorViewer,
        ),
      );

      expect(_action('여행 관리'), findsOneWidget);
      expect(_action('여행 나가기'), findsNothing);
    },
  );

  testWidgets('back action and D-day badge do not overlap', (tester) async {
    // Given
    await tester.pumpWidget(
      const _HeaderHarness(user: _owner, viewer: _ownerViewer),
    );

    // When
    final backRect = tester.getRect(_action('뒤로가기'));
    final dDayRect = tester.getRect(find.text('D-8'));

    // Then
    expect(backRect.overlaps(dDayRect), isFalse);
    // 배지는 버튼 옆이 아니라 버튼 아래에서 제목과 나란히 시작한다.
    final badge = tester.getRect(
      find
          .ancestor(of: find.text('D-8'), matching: find.byType(Container))
          .first,
    );
    final title = find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.data == _workspace.trip.title &&
          w.style?.fontSize == 24,
    );
    expect(backRect.overlaps(badge), isFalse);
    expect(badge.top, greaterThanOrEqualTo(backRect.bottom + 8));
    expect(badge.left, tester.getTopLeft(title).dx);
  });

  testWidgets('workspace actions keep visible labels and enabled buttons', (
    tester,
  ) async {
    // Given
    const scenarios = <
      ({
        Key key,
        User? user,
        WorkspaceViewerIdentity? viewer,
        List<String> actionLabels,
        List<String> visibleLabels,
      })
    >[
      (
        key: ValueKey('semantic-owner'),
        user: _owner,
        viewer: _ownerViewer,
        actionLabels: ['뒤로가기', '멤버 권한 관리', '여행 관리'],
        visibleLabels: ['멤버 권한 관리', '여행 관리'],
      ),
      (
        key: ValueKey('semantic-mate'),
        user: _mate,
        viewer: _mateViewer,
        actionLabels: ['뒤로가기', '멤버 권한 관리', '여행 나가기'],
        visibleLabels: ['멤버 권한 관리', '여행 나가기'],
      ),
      (
        key: ValueKey('semantic-unresolved'),
        user: null,
        viewer: null,
        actionLabels: ['뒤로가기'],
        visibleLabels: [],
      ),
    ];

    for (final scenario in scenarios) {
      // When
      await tester.pumpWidget(
        _HeaderHarness(
          key: scenario.key,
          user: scenario.user,
          viewer: scenario.viewer,
        ),
      );
      final state = tester.state<_HeaderHarnessState>(
        find.byType(_HeaderHarness),
      );

      for (final offset in [0.0, 120.0, 0.0]) {
        state.scrollController.jumpTo(offset);
        await tester.pump();

        // Then
        for (final label in scenario.actionLabels) {
          final action = _action(label);
          expect(action, findsOneWidget);
          expect(action.hitTestable(), findsOneWidget);
          final size = tester.getSize(action);
          expect(size.width, greaterThanOrEqualTo(44));
          expect(size.height, greaterThanOrEqualTo(44));
          expect(
            find.descendant(
              of: action,
              matching: find.byWidgetPredicate(
                (widget) =>
                    (widget is IconButton && widget.onPressed != null) ||
                    (widget is TextButton && widget.onPressed != null),
              ),
            ),
            findsOneWidget,
            reason: '$label must remain an enabled framework button',
          );
        }

        for (final label in scenario.visibleLabels) {
          expect(
            find.descendant(of: _action(label), matching: find.text(label)),
            findsOneWidget,
            reason: '$label must be rendered visibly, not only in semantics',
          );
        }
      }
    }
  });

  testWidgets('unresolved identity exposes only the back action', (
    tester,
  ) async {
    await tester.pumpWidget(
      const _HeaderHarness(
        key: ValueKey('unresolved'),
        user: null,
        viewer: null,
      ),
    );

    expect(_action('뒤로가기'), findsOneWidget);
    expect(_action('멤버 권한 관리'), findsNothing);
    expect(_action('여행 관리'), findsNothing);
    expect(_action('여행 나가기'), findsNothing);
  });

  testWidgets(
    '[RED:old_header_actions_inert_or_stale_owner] compact collapsed header keeps owner actions visible, tappable, and fresh after identity changes',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const _HeaderHarness(
          key: ValueKey('red-owner'),
          user: _owner,
          viewer: _ownerViewer,
        ),
      );
      await tester.pump();

      final state = tester.state<_HeaderHarnessState>(
        find.byType(_HeaderHarness),
      );

      final expandedMemberManagement = _action('멤버 권한 관리');
      expect(expandedMemberManagement, findsOneWidget);
      expect(
        tester.getSize(expandedMemberManagement).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(expandedMemberManagement);
      await tester.pumpAndSettle();
      expect(find.byType(MemberManagementScreen), findsOneWidget);

      await tester.tap(find.text('여행 홈'));
      await tester.pumpAndSettle();

      state.scrollController.jumpTo(120);
      await tester.pump();

      final memberManagement = _action('멤버 권한 관리');
      final tripEdit = _action('여행 관리');
      expect(memberManagement, findsOneWidget);
      expect(tripEdit, findsOneWidget);
      expect(tester.getSize(memberManagement).height, greaterThanOrEqualTo(44));
      expect(tester.getSize(tripEdit).height, greaterThanOrEqualTo(44));
      final collapsedTitle = tester.getRect(find.text('오사카 여행').last);
      expect(
        collapsedTitle.overlaps(tester.getRect(memberManagement)),
        isFalse,
        reason:
            'collapsed title $collapsedTitle must not overlap member management '
            '${tester.getRect(memberManagement)}',
      );
      expect(
        collapsedTitle.overlaps(tester.getRect(tripEdit)),
        isFalse,
        reason: 'the collapsed title must not overlap trip edit',
      );

      await tester.tap(memberManagement);
      await tester.pumpAndSettle();
      expect(find.byType(MemberManagementScreen), findsOneWidget);

      await tester.tap(find.text('여행 홈'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        const _HeaderHarness(
          key: ValueKey('fresh-mate'),
          user: _mate,
          viewer: _mateViewer,
        ),
      );
      await tester.pump();

      final freshState = tester.state<_HeaderHarnessState>(
        find.byType(_HeaderHarness),
      );
      freshState.scrollController.jumpTo(120);
      await tester.pump();

      expect(_action('여행 관리'), findsNothing);
      final leaveTrip = _action('여행 나가기');
      expect(leaveTrip, findsOneWidget);
      expect(tester.getSize(leaveTrip).height, greaterThanOrEqualTo(44));

      freshState.scrollController.jumpTo(0);
      await tester.pump();
      expect(_action('멤버 권한 관리'), findsOneWidget);
    },
  );
}

/// [label] 단추의 바탕색.
Color? _fill(WidgetTester tester, String label) => tester
    .widget<ButtonStyleButton>(
      find.ancestor(
        of: find.text(label),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    )
    .style
    ?.backgroundColor
    ?.resolve({});

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-1',
    title: '오사카 여행',
    startDate: '2026-07-10',
    endDate: '2026-07-12',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'owner-1', name: '여행장', role: 'owner', status: 'accepted'),
    TripMember(id: 'editor-1', name: '편집자', role: 'editor', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

class _SuccessTripRepository implements TripRepository {
  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) async => const Result.success(_workspace);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OfflineOnce extends _SuccessTripRepository {
  int reads = 0;
  int failures = 1;

  @override
  Future<Result<TripWorkspace, Exception>> getWorkspaceSections(
    String tripId,
    Set<WorkspaceSection> sections, {
    TripWorkspace? base,
    Future<List<Expense>> Function()? completeExpenses,
    bool Function()? current,
  }) async {
    expect(sections, {WorkspaceSection.metadata});
    if (++reads <= failures) return Result.failure(Exception('offline'));
    return const Result.success(_workspace);
  }
}

class _Metadata implements TripMetadataRepository {
  int writes = 0;

  @override
  Future<Result<void, Exception>> patchTripMetadata({
    required String tripId,
    required TripMetadataPatch patch,
  }) async {
    writes++;
    return const Result.success(null);
  }
}

class _EmptyWorkspaceCacheStore implements WorkspaceCacheStore {
  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {}

  @override
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key) async =>
      null;

  @override
  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  }) async {}
}

class _HeaderHarness extends StatefulWidget {
  const _HeaderHarness({
    super.key,
    required this.user,
    required this.viewer,
    this.navigatorObserver,
  });

  final User? user;
  final WorkspaceViewerIdentity? viewer;
  final NavigatorObserver? navigatorObserver;

  @override
  State<_HeaderHarness> createState() => _HeaderHarnessState();
}

class _HeaderHarnessState extends State<_HeaderHarness> {
  final _scrollController = ScrollController();

  ScrollController get scrollController => _scrollController;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      key: ValueKey('${widget.user?.id}-${widget.viewer?.generation}'),
      overrides: [
        currentUserProvider.overrideWith((ref) => widget.user),
        currentWorkspaceViewerProvider.overrideWithValue(widget.viewer),
        tripRepositoryProvider.overrideWithValue(_SuccessTripRepository()),
        workspaceCacheStoreProvider.overrideWithValue(
          _EmptyWorkspaceCacheStore(),
        ),
      ],
      child: MaterialApp(
        theme: lightTheme,
        navigatorObservers: [
          if (widget.navigatorObserver case final observer?) observer,
        ],
        home: Scaffold(
          body: CustomScrollView(
            controller: _scrollController,
            slivers: [
              WorkspaceSliverHeader(
                workspace: _workspace,
                dDayText: 'D-8',
                selectedIndex: 0,
                onTabSelected: (_) {},
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountingNavigatorObserver extends NavigatorObserver {
  int pushCount = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushCount += 1;
    super.didPush(route, previousRoute);
  }
}

Finder _action(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

const _owner = User(
  id: 'owner-1',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-01T00:00:00Z',
);

const _editor = User(
  id: 'editor-1',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-01T00:00:00Z',
);

const _mate = User(
  id: 'mate-1',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-01T00:00:00Z',
);

const _ownerViewer = WorkspaceViewerIdentity(userId: 'owner-1', generation: 1);
const _editorViewer = WorkspaceViewerIdentity(
  userId: 'editor-1',
  generation: 2,
);
const _mateViewer = WorkspaceViewerIdentity(userId: 'mate-1', generation: 3);
