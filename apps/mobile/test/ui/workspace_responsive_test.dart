import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/widgets/main_trip_card.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';

void main() {
  testWidgets('MainTripCard stays inside mini-width constraints', (
    tester,
  ) async {
    await tester.pumpResponsive(
      SizedBox(
        width: 320,
        child: MainTripCard(
          trip: _longTitleTrip,
          todayMidnight: DateTime(2026, 7, 2),
        ),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(MainTripCard)).width, 320);
  });

  testWidgets('WorkspaceTabBar keeps equal touch targets on fold width', (
    tester,
  ) async {
    var selectedIndex = 0;

    await tester.pumpResponsive(
      StatefulBuilder(
        builder: (context, setState) {
          return WorkspaceTabBar(
            selectedIndex: selectedIndex,
            onTabSelected: (index) {
              setState(() {
                selectedIndex = index;
              });
            },
          );
        },
      ),
      width: 673,
    );

    await tester.tap(find.text('사진'));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(selectedIndex, 3);
    expect(tester.getSize(find.byType(WorkspaceTabBar)).width, 673);
  });

  testWidgets('workspace tab index 4 keeps shopping-list behavior', (
    tester,
  ) async {
    await tester.pumpResponsive(
      const _WorkspaceTabSelectionHarness(),
      width: 390,
    );

    final tabBarRect = tester.getRect(find.byType(WorkspaceTabBar));
    await tester.tapAt(
      Offset(tabBarRect.left + tabBarRect.width * 0.9, tabBarRect.center.dy),
    );
    await tester.pump();

    expect(find.text('shopping-list-behavior'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('WorkspaceSliverHeader uses constrained tablet width', (
    tester,
  ) async {
    final metrics = AdaptiveLayout.fromWidth(1366);

    await tester.pumpResponsive(
      Center(
        child: SizedBox(
          width: metrics.contentMaxWidth,
          child: _WorkspaceHeaderHarness(workspace: _workspace),
        ),
      ),
      width: 1366,
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(WorkspaceTabBar)).width,
      metrics.contentMaxWidth,
    );
  });
}

const _longTitleTrip = Trip(
  id: 'trip-1',
  title: '가고시마 가족 여행 아주 긴 제목으로 미니 화면 줄바꿈 확인',
  startDate: '2026-07-10',
  endDate: '2026-07-14',
  description: '',
  baseCurrency: 'KRW',
);

const _workspace = TripWorkspace(
  trip: _longTitleTrip,
  members: [],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

class _WorkspaceTabSelectionHarness extends StatefulWidget {
  const _WorkspaceTabSelectionHarness();

  @override
  State<_WorkspaceTabSelectionHarness> createState() =>
      _WorkspaceTabSelectionHarnessState();
}

class _WorkspaceTabSelectionHarnessState
    extends State<_WorkspaceTabSelectionHarness> {
  var _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        WorkspaceTabBar(
          selectedIndex: _selectedIndex,
          onTabSelected: (index) {
            setState(() {
              _selectedIndex = index;
            });
          },
        ),
        Text(
          _selectedIndex == 4
              ? 'shopping-list-behavior'
              : 'tab-$_selectedIndex-behavior',
        ),
      ],
    );
  }
}

class _WorkspaceHeaderHarness extends StatefulWidget {
  const _WorkspaceHeaderHarness({required this.workspace});

  final TripWorkspace workspace;

  @override
  State<_WorkspaceHeaderHarness> createState() =>
      _WorkspaceHeaderHarnessState();
}

class _WorkspaceHeaderHarnessState extends State<_WorkspaceHeaderHarness> {
  final _scrollController = ScrollController();
  var _selectedIndex = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        WorkspaceSliverHeader(
          workspace: widget.workspace,
          dDayText: 'D-8',
          scrollController: _scrollController,
          selectedIndex: _selectedIndex,
          onTabSelected: (index) {
            setState(() {
              _selectedIndex = index;
            });
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 400)),
      ],
    );
  }
}

class _TestTripListViewModel extends TripListViewModel {
  @override
  TripListState build() {
    return const TripListState.initial();
  }

  @override
  Future<Result<List<TripMember>, Exception>> loadTripMembers(String tripId) {
    return Future.value(const Result.success([]));
  }
}

extension on WidgetTester {
  Future<void> pumpResponsive(
    Widget child, {
    double width = 320,
    double height = 720,
  }) {
    view.devicePixelRatio = 1;
    view.physicalSize = Size(width, height);
    addTearDown(() {
      view.resetDevicePixelRatio();
      view.resetPhysicalSize();
    });

    return pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => null),
          currentWorkspaceViewerProvider.overrideWith((ref) => null),
          tripListViewModelProvider.overrideWith(_TestTripListViewModel.new),
        ],
        child: MaterialApp(
          theme: lightTheme,
          home: MediaQuery(
            data: MediaQueryData(size: Size(width, height)),
            child: Scaffold(body: Center(child: child)),
          ),
        ),
      ),
    );
  }
}
