import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/screens/member_management_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'Given an owner session that refreshes to an unresolved or mate identity, when the member screen rebuilds, then stale owner controls never render',
    (tester) async {
      // Given
      final userProvider = StateProvider<User?>((ref) => _owner);
      final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
        (ref) => _ownerViewer,
      );
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => ref.watch(userProvider)),
          currentWorkspaceViewerProvider.overrideWith(
            (ref) => ref.watch(viewerProvider),
          ),
          tripRepositoryProvider.overrideWithValue(_SuccessTripRepository()),
          workspaceCacheStoreProvider.overrideWithValue(
            _EmptyWorkspaceCacheStore(),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        _DynamicMemberScreenHarness(container: container),
      );
      await tester.pumpAndSettle();

      // Then
      expect(find.text('여행 홈'), findsOneWidget);
      expect(find.text('멤버 권한 관리'), findsOneWidget);
      expect(find.text('역할 안내'), findsOneWidget);
      final manage = find.byKey(const Key('manage-mate-1'));
      expect(manage, findsOneWidget);
      expect(tester.getSize(manage).height, greaterThanOrEqualTo(44));

      await tester.tap(manage);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      // When
      container.read(userProvider.notifier).state = null;
      await tester.pump();

      // Then
      await tester.tap(find.text('여행장 넘기기'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('현재 권한을 확인하고 있습니다.'), findsOneWidget);
      expect(find.byKey(const Key('manage-mate-1')), findsNothing);

      // When
      container.read(userProvider.notifier).state = _mate;
      container.read(viewerProvider.notifier).state = _mateViewer;
      await tester.pumpAndSettle();

      // Then
      expect(find.text('현재 권한을 확인하고 있습니다.'), findsNothing);
      expect(find.text('여행장'), findsNWidgets(2));
      expect(find.text('메이트'), findsOneWidget);
      expect(find.text('게스트'), findsNothing);
      expect(find.byKey(const Key('manage-mate-1')), findsNothing);
    },
  );

  testWidgets(
    'member management derives authorization from the current workspace instead of the route-time owner flag',
    (tester) async {
      await tester.pumpWidget(
        _MemberScreenHarness(user: _owner, viewer: _ownerViewer),
      );
      await tester.pumpAndSettle();

      expect(find.text('여행 홈'), findsOneWidget);
      expect(find.text('멤버 권한 관리'), findsOneWidget);
      expect(find.text('역할 안내'), findsOneWidget);
      expect(find.byKey(const Key('manage-mate-1')), findsOneWidget);
    },
  );

  for (final action in ['여행장 넘기기', '내보내기']) {
    testWidgets('$action 확인 중 계정이 바뀌면 요청하지 않고 알려 준다', (tester) async {
      final user = StateProvider<User?>((ref) => _owner);
      final repository = _SuccessTripRepository();
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => ref.watch(user)),
          currentWorkspaceViewerProvider.overrideWithValue(_ownerViewer),
          tripRepositoryProvider.overrideWithValue(repository),
          workspaceCacheStoreProvider.overrideWithValue(
            _EmptyWorkspaceCacheStore(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        _DynamicMemberScreenHarness(container: container),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('manage-mate-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      container.read(user.notifier).state = _mate;
      await tester.pump();
      await tester.tap(
        find
            .descendant(
              of: find.byType(AlertDialog),
              matching: find.byType(TextButton),
            )
            .last,
      );
      await tester.pumpAndSettle();
      expect(repository.transferCalls, isEmpty);
      expect(find.text('멤버 정보가 바뀌었어요. 다시 확인해 주세요.'), findsOneWidget);
    });
  }

  testWidgets(
    'owner confirms an atomic ownership handover for an accepted member',
    (tester) async {
      final repository = _SuccessTripRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((ref) => _owner),
            currentWorkspaceViewerProvider.overrideWithValue(_ownerViewer),
            tripRepositoryProvider.overrideWithValue(repository),
            workspaceCacheStoreProvider.overrideWithValue(
              _EmptyWorkspaceCacheStore(),
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            home: const MemberManagementScreen(tripId: 'trip-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('manage-mate-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('여행장 넘기기'));
      await tester.pumpAndSettle();
      expect(find.text('여행장 넘기기'), findsOneWidget);
      expect(find.textContaining('넘기면 나는 메이트가 돼요.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirm-transfer-owner')));
      await tester.pumpAndSettle();

      expect(repository.transferCalls, ['trip-1:mate-1']);
      expect(find.text('메이트 님에게 여행장을 넘겼어요.'), findsOneWidget);
    },
  );

  testWidgets(
    'light mode keeps member names visible and owner controls inside a phone width',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });

      await tester.pumpWidget(
        _MemberScreenHarness(user: _owner, viewer: _ownerViewer),
      );
      await tester.pumpAndSettle();

      final memberName = tester.widget<Text>(find.text('메이트').first);
      expect(
        memberName.style?.color,
        lightTheme.extension<AppColorsExtension>()!.textPrimary,
      );
      expect(find.text('메이트'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
}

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
    TripMember(id: 'mate-1', name: '메이트', role: 'editor', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

const _owner = User(
  id: 'owner-1',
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
const _mateViewer = WorkspaceViewerIdentity(userId: 'mate-1', generation: 2);

class _SuccessTripRepository implements TripRepository {
  final transferCalls = <String>[];

  @override
  Future<Result<TripWorkspace, Exception>> getWorkspaceSections(
    String tripId,
    Set<WorkspaceSection> sections, {
    TripWorkspace? base,
    Future<List<Expense>> Function()? completeExpenses,
    bool Function()? current,
  }) {
    expect(tripId, _workspace.trip.id);
    expect(sections, contains(WorkspaceSection.members));
    return getTripWorkspace(
      tripId,
      includePhotos: sections.contains(WorkspaceSection.photos),
    );
  }

  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) async => const Result.success(_workspace);

  @override
  Future<Result<void, Exception>> transferTripOwnership({
    required String tripId,
    required String newOwnerId,
  }) async {
    transferCalls.add('$tripId:$newOwnerId');
    return const Result.success(null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

class _MemberScreenHarness extends StatelessWidget {
  const _MemberScreenHarness({required this.user, required this.viewer});

  final User? user;
  final WorkspaceViewerIdentity? viewer;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      key: ValueKey('${user?.id}-${viewer?.generation}'),
      overrides: [
        currentUserProvider.overrideWith((ref) => user),
        currentWorkspaceViewerProvider.overrideWithValue(viewer),
        tripRepositoryProvider.overrideWithValue(_SuccessTripRepository()),
        workspaceCacheStoreProvider.overrideWithValue(
          _EmptyWorkspaceCacheStore(),
        ),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: const MemberManagementScreen(tripId: 'trip-1'),
      ),
    );
  }
}

class _DynamicMemberScreenHarness extends StatelessWidget {
  const _DynamicMemberScreenHarness({required this.container});

  final ProviderContainer container;

  @override
  Widget build(BuildContext context) {
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: lightTheme,
        home: const MemberManagementScreen(tripId: 'trip-1'),
      ),
    );
  }
}
