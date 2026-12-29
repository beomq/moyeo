import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:get_it/get_it.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/shopping/screens/trip_shopping_tab.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_tab.dart';
import 'package:moyeo/presentation/shopping/viewmodels/shopping_list_viewmodel.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class _FakeTripRepository implements TripRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyGlobalItineraryController extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) => const GlobalItineraryState();
}

class _CompleteScheduleSetup extends ScheduleSetupController {
  @override
  ScheduleSetupState build(String tripId) => const ScheduleSetupState(
    cityPeriodComplete: true,
    personalComplete: true,
  );
}

class _TestScheduleViewModel extends TripScheduleViewModel {
  @override
  List<ScheduleItem> build(String arg) => const [];

  @override
  void initialize(List<ScheduleItem> schedules) {
    state = schedules;
  }
}

class _TestShoppingListViewModel extends ShoppingListViewModel {
  @override
  List<ShoppingItem> build(String arg) => const [];

  @override
  void initialize(List<ShoppingItem> items) {
    state = items;
  }
}

class _ShoppingWorkspaceHarness extends StatefulWidget {
  final TripWorkspace initialWorkspace;
  final ValueChanged<ValueChanged<TripWorkspace>> onReady;

  const _ShoppingWorkspaceHarness({
    required this.initialWorkspace,
    required this.onReady,
  });

  @override
  State<_ShoppingWorkspaceHarness> createState() =>
      _ShoppingWorkspaceHarnessState();
}

class _ShoppingWorkspaceHarnessState extends State<_ShoppingWorkspaceHarness> {
  late TripWorkspace _workspace;

  @override
  void initState() {
    super.initState();
    _workspace = widget.initialWorkspace;
    widget.onReady((workspace) {
      setState(() {
        _workspace = workspace;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return TripShoppingTab(workspace: _workspace);
  }
}

void main() {
  setUpAll(() {
    final sl = GetIt.instance;
    sl.registerLazySingleton<TripRepository>(() => _FakeTripRepository());
  });

  ScheduleItem scheduleWithStartAt(String startAt) {
    return ScheduleItem(
      id: 'schedule-1',
      tripId: 'trip-1',
      title: '오사카성',
      description: '',
      startAt: startAt,
      endAt: startAt,
      sortOrder: 1,
      createdBy: 'user-1',
      status: 'confirmed',
    );
  }

  const currentUser = User(
    id: 'user-1',
    appMetadata: <String, dynamic>{},
    userMetadata: <String, dynamic>{},
    aud: 'authenticated',
    createdAt: '2026-06-21T00:00:00Z',
  );

  TripWorkspace scheduleWorkspace() {
    final schedule = scheduleWithStartAt('2026-07-10T09:30:00+09:00');
    return TripWorkspace(
      trip: const Trip(
        id: 'trip-1',
        title: '오사카 여행',
        startDate: '2026-07-10',
        endDate: '2026-07-12',
        description: '',
        baseCurrency: 'KRW',
      ),
      members: const [
        TripMember(
          id: 'user-1',
          name: '여행자',
          role: 'owner',
          status: 'accepted',
        ),
      ],
      places: const [],
      schedules: [schedule],
      expenses: const [],
      photos: const [
        Photo(
          id: 'photo-1',
          tripId: 'trip-1',
          storagePath: 'trip-assets/photo.webp',
          uploadedBy: 'user-1',
          uploadedAt: '2026-07-10T09:00:00+09:00',
          lat: null,
          lng: null,
          takenAt: null,
          displayUrl: 'https://example.com/photo.webp',
          thumbnailUrl: 'https://example.com/photo-thumb.webp',
        ),
      ],
      scheduleVotes: const [],
      shoppingItems: const [],
    );
  }

  Widget scheduleTabUnderTest() {
    final router = GoRouter(
      initialLocation: '/trips/trip-1',
      routes: [
        GoRoute(
          path: '/trips/:tripId',
          builder:
              (context, state) => Scaffold(
                body: TripScheduleTab(workspace: scheduleWorkspace()),
              ),
          routes: [
            GoRoute(
              path: 'schedule/reorder',
              builder:
                  (context, state) => const Scaffold(body: Text('일정 순서 변경')),
            ),
          ],
        ),
      ],
    );

    return ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) => currentUser),
        tripScheduleViewModelProvider.overrideWith(_TestScheduleViewModel.new),
        globalItineraryControllerProvider.overrideWith(
          _EmptyGlobalItineraryController.new,
        ),
        scheduleSetupControllerProvider.overrideWith(
          _CompleteScheduleSetup.new,
        ),
      ],
      child: MaterialApp.router(theme: lightTheme, routerConfig: router),
    );
  }

  TripWorkspace shoppingWorkspace({int giftCount = 16}) {
    ShoppingItem item(int index, String category, String label) {
      return ShoppingItem(
        id: '$category-$index',
        tripId: 'trip-1',
        name: '$label ${index.toString().padLeft(2, '0')}',
        category: category,
        currency: 'KRW',
        isPurchased: false,
        createdBy: 'user-1',
        createdAt: '2026-07-10T00:00:00+09:00',
        updatedAt: '2026-07-10T00:00:00+09:00',
      );
    }

    return TripWorkspace(
      trip: const Trip(
        id: 'trip-1',
        title: '오사카 여행',
        startDate: '2026-07-10',
        endDate: '2026-07-12',
        description: '',
        baseCurrency: 'KRW',
      ),
      members: const [
        TripMember(
          id: 'user-1',
          name: '여행자',
          role: 'owner',
          status: 'accepted',
        ),
      ],
      places: const [],
      schedules: const [],
      expenses: const [],
      photos: const [],
      scheduleVotes: const [],
      shoppingItems: [
        for (var i = 1; i <= 16; i++) item(i, 'food', '음식'),
        for (var i = 1; i <= giftCount; i++) item(i, 'gift', '선물'),
      ],
    );
  }

  Widget shoppingTabUnderTest({TripWorkspace? workspace}) {
    return ProviderScope(
      overrides: [
        shoppingListViewModelProvider.overrideWith(
          _TestShoppingListViewModel.new,
        ),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: TripShoppingTab(workspace: workspace ?? shoppingWorkspace()),
      ),
    );
  }

  Widget shoppingTabHarnessUnderTest({
    required TripWorkspace initialWorkspace,
    required ValueChanged<ValueChanged<TripWorkspace>> onReady,
  }) {
    return ProviderScope(
      overrides: [
        shoppingListViewModelProvider.overrideWith(
          _TestShoppingListViewModel.new,
        ),
      ],
      child: MaterialApp(
        theme: lightTheme,
        home: _ShoppingWorkspaceHarness(
          initialWorkspace: initialWorkspace,
          onReady: onReady,
        ),
      ),
    );
  }

  test(
    'buildScheduleDateTime keeps selected local time with explicit offset',
    () {
      final result = buildScheduleDateTime('2026-07-10', '09:30');

      expect(result, startsWith('2026-07-10T09:30:00'));
      expect(RegExp(r'[+-]\d{2}:\d{2}$').hasMatch(result), isTrue);
    },
  );

  test('scheduleTimeLabel preserves midnight as a real local time', () {
    expect(
      scheduleTimeLabel(scheduleWithStartAt('2026-07-10T00:00:00+09:00')),
      '00:00',
    );
    expect(
      scheduleTimeLabel(scheduleWithStartAt('2026-07-10T14:05:00+09:00')),
      '14:05',
    );
  });

  test('parseScheduleMeta supports memo and related links payload', () {
    final meta = parseScheduleMeta(
      '{"memo":"점심 후보","links":[{"type":"blog","url":"https://example.com","comment":"리뷰"}]}',
    );

    expect(meta.memo, '점심 후보');
    expect(meta.links, hasLength(1));
    expect(meta.links.first['type'], 'blog');
  });

  test(
    'parseScheduleMeta strips cover image and legacy wishlist memo markup',
    () {
      expect(
        parseScheduleMeta('[coverImage: trip-assets/example.webp]\n라멘 후보').memo,
        '라멘 후보',
      );
      expect(parseScheduleMeta('wishlist_memo:돈키호테 쇼핑').memo, '돈키호테 쇼핑');
      expect(
        parseScheduleMeta(
          '{"memo":"[coverImage: trip-assets/example.webp]\\n카페 후보"}',
        ).memo,
        '카페 후보',
      );
    },
  );

  test('getTripDays returns an inclusive date range', () {
    final days = getTripDays('2026-07-10', '2026-07-12');

    expect(days.map(dateKey), ['2026-07-10', '2026-07-11', '2026-07-12']);
  });

  testWidgets('schedule header exposes reorder as navigation only', (
    tester,
  ) async {
    // Given: the schedule tab is rendered before opening the reorder screen.
    await tester.pumpWidget(scheduleTabUnderTest());
    await tester.pump();

    // Then: the tab header stays in timeline mode and has no inline edit affordance.
    expect(find.text('시간별 타임라인'), findsNothing);
    expect(
      tester
          .widget<SegmentedButton<bool>>(
            find.byKey(const Key('schedule-view-toggle')),
          )
          .selected,
      {false},
    );
    expect(find.text('순서 변경'), findsOneWidget);
    expect(find.text('일정 순서 변경'), findsNothing);
    expect(find.text('완료'), findsNothing);
  });

  testWidgets('schedule reorder button opens the dedicated reorder screen', (
    tester,
  ) async {
    await tester.pumpWidget(scheduleTabUnderTest());
    await tester.pump();

    await tester.tap(find.text('순서 변경'));
    await tester.pumpAndSettle();

    expect(find.text('일정 순서 변경'), findsOneWidget);
  });

  testWidgets('schedule reorder button opens before scroll can cancel tap', (
    tester,
  ) async {
    await tester.pumpWidget(scheduleTabUnderTest());
    await tester.pump();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('순서 변경')),
    );
    await tester.pump();

    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('일정 순서 변경'), findsOneWidget);
  });

  testWidgets('schedule reorder button keeps a stable touch target', (
    tester,
  ) async {
    await tester.pumpWidget(scheduleTabUnderTest());
    await tester.pump();

    final size = tester.getSize(
      find.ancestor(
        of: find.text('순서 변경'),
        matching: find.byType(GestureDetector),
      ),
    );
    expect(size.height, greaterThanOrEqualTo(44));
    expect(size.width, greaterThanOrEqualTo(44));
  });

  testWidgets('shopping category filter resets vertical scroll to top', (
    tester,
  ) async {
    // Given: the shopping tab is scrolled away from the first item.
    await tester.pumpWidget(shoppingTabUnderTest());
    await tester.pump();

    await tester.drag(find.text('음식 01'), const Offset(0, -500));
    await tester.pumpAndSettle();

    final BuildContext context = tester.element(
      find.byWidgetPredicate(
        (widget) =>
            widget is ListView && widget.scrollDirection == Axis.vertical,
      ),
    );
    final controller = PrimaryScrollController.of(context);
    expect(controller.offset, greaterThan(0));

    // When: the user taps a category filter.
    await tester.tap(find.text('선물'));
    await tester.pumpAndSettle();

    // Then: the filtered list starts from the top instead of preserving the
    // previous vertical offset.
    expect(controller.offset, 0);
    expect(tester.getTopLeft(find.text('선물 01')).dy, greaterThan(50));
  });

  testWidgets('shopping tab resyncs updated workspace shopping items', (
    tester,
  ) async {
    late ValueChanged<TripWorkspace> updateWorkspace;

    // Given: the shopping tab has already initialized non-empty provider state.
    await tester.pumpWidget(
      shoppingTabHarnessUnderTest(
        initialWorkspace: shoppingWorkspace(giftCount: 16),
        onReady: (update) => updateWorkspace = update,
      ),
    );
    await tester.pump();
    expect(find.text('선물 17'), findsNothing);

    // When: the parent workspace receives a new shopping item.
    updateWorkspace(shoppingWorkspace(giftCount: 17));
    await tester.pump();
    await tester.pump();

    // Then: the tab reflects the updated workspace even though provider state
    // was already non-empty.
    final BuildContext context = tester.element(
      find.byWidgetPredicate(
        (widget) =>
            widget is ListView && widget.scrollDirection == Axis.vertical,
      ),
    );
    final controller = PrimaryScrollController.of(context);
    controller.jumpTo(999999);
    await tester.pumpAndSettle();
    expect(find.text('선물 17'), findsOneWidget);
  });
}
