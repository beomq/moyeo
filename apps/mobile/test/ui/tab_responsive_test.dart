import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/photos/screens/trip_photos_tab.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';
import 'package:moyeo/presentation/schedule/widgets/photo_upload_section.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_filter_chips.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_item_card.dart';
import 'package:moyeo/presentation/shopping/screens/trip_shopping_tab.dart';
import 'package:moyeo/presentation/shopping/viewmodels/shopping_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:moyeo/core/constants.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Widget _summary(double width, TripDashboardState state) {
  final metrics = AdaptiveLayout.fromWidth(width);
  return Center(
    child: SizedBox(
      width: metrics.paddedContentWidth,
      child: DashboardSummaryCards(
        state: state,
        trip: _trip,
        stacked: metrics.paddedContentWidth < 340,
      ),
    ),
  );
}

void main() {
  test('navigation copy migration retains category and role terminology', () {
    expect(PlaceCategory.shopping.label, '쇼핑');
    expect(placeCategoryLabel('shopping'), '쇼핑');
    expect(TripRole.owner.label, '여행장');
    expect(TripRole.editor.label, '메이트');
    expect(TripRole.viewer.label, '게스트');
  });

  testWidgets(
    '[RED:approved_navigation_copy_missing] workspace wishlist label opens index-4 shopping behavior',
    (tester) async {
      await tester.pumpResponsive(
        width: 390,
        child: ProviderScope(
          overrides: [
            shoppingListViewModelProvider.overrideWith(
              _TestShoppingListViewModel.new,
            ),
          ],
          child: const _WorkspaceNavigationHarness(),
        ),
      );

      await tester.tap(find.text('위시리스트'));
      await tester.pump();

      expect(find.text('쇼핑 목록이 비어있습니다.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('photo grid chooses more columns as content width grows', () {
    expect(photoGridCrossAxisCountForWidth(288), 2);
    expect(photoGridCrossAxisCountForWidth(625), 5);
    expect(photoGridCrossAxisCountForWidth(896), 6);
  });

  test(
    'associated photo grid preserves phone columns and expands on tablet',
    () {
      expect(associatedPhotoGridCrossAxisCountForWidth(288), 3);
      expect(associatedPhotoGridCrossAxisCountForWidth(625), 5);
      expect(associatedPhotoGridCrossAxisCountForWidth(896), 6);
    },
  );

  testWidgets('dashboard summary cards tolerate mini width text scaling', (
    tester,
  ) async {
    await tester.pumpResponsive(
      width: 320,
      child: _summary(
        320,
        const TripDashboardState(
          weatherLoading: false,
          cityName: '가고시마',
          currentTemp: 31,
          currentWeatherCode: 0,
          tomorrowWeatherCode: 61,
          ratesLoading: false,
          destinationCurrenciesLoading: false,
          destinationCurrencies: ['JPY'],
          sourceCurrency: 'JPY',
          userBaseCurrency: 'KRW',
          targetCurrency: 'JPY',
          rates: {'KRW': 1, 'JPY': 0.11},
        ),
      ),
    );

    expect(
      tester.getBottomLeft(find.byType(DashboardWeatherCard)).dy,
      lessThan(tester.getTopLeft(find.byType(DashboardFxCalculatorCard)).dy),
    );
    expect(find.text('100엔 = 910원'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard summary cards tolerate standard row constraints', (
    tester,
  ) async {
    for (final state in const [
      TripDashboardState(
        weatherLoading: false,
        cityName: '가고시마',
        currentTemp: 31,
        currentWeatherCode: 0,
        tomorrowWeatherCode: 61,
        ratesLoading: false,
        destinationCurrenciesLoading: false,
        destinationCurrencies: ['JPY'],
        sourceCurrency: 'JPY',
        userBaseCurrency: 'KRW',
        targetCurrency: 'JPY',
        rates: {'KRW': 1, 'JPY': 0.11},
      ),
      TripDashboardState(weatherLoading: true, ratesLoading: true),
    ]) {
      await tester.pumpResponsive(width: 673, child: _summary(673, state));
      final weather = tester.getRect(find.byType(DashboardWeatherCard));
      final rate = tester.getRect(find.byType(DashboardFxCalculatorCard));
      expect(weather.right, lessThan(rate.left));
      expect(weather.height, rate.height);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('dashboard weather and FX cards keep the same height', (
    tester,
  ) async {
    await tester.pumpResponsive(
      width: 390,
      child: _summary(
        390,
        const TripDashboardState(
          weatherLoading: true,
          ratesLoading: false,
          destinationCurrenciesLoading: false,
          destinationCurrencies: ['JPY'],
          sourceCurrency: 'JPY',
          userBaseCurrency: 'KRW',
          targetCurrency: 'JPY',
          rates: {'KRW': 1, 'JPY': 0.11},
        ),
      ),
    );

    await tester.pump();
    expect(
      tester.getSize(find.byType(DashboardWeatherCard)).height,
      tester.getSize(find.byType(DashboardFxCalculatorCard)).height,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard member summary keeps names visible without overflow', (
    tester,
  ) async {
    await tester.pumpResponsive(
      width: 320,
      child: ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _dashboardOwner),
        ],
        child: DashboardDdayHeader(
          workspace: _workspace(scheduleVotes: const []),
        ),
      ),
    );

    final memberName = tester.widget<Text>(find.text(_owner.name));
    expect(
      memberName.style?.color,
      lightTheme.extension<AppColorsExtension>()!.textPrimary,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('schedule timeline card keeps content bounded on mini width', (
    tester,
  ) async {
    final memo = WorkspaceMemo(_workspace(scheduleVotes: const []));
    await tester.pumpResponsive(
      width: 320,
      child: ScheduleTimelineItemCard(
        memo: memo,
        item: _schedule,
        index: 0,
        total: 1,
        day: '2026-07-02',
        compact: false,
        isViewer: false,
        allDaySchedules: const [_schedule],
        currentUserId: 'owner',
        onDelete: () {},
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('wishlist card moves controls below content on mini width', (
    tester,
  ) async {
    final memo = WorkspaceMemo(
      _workspace(
        scheduleVotes: const [
          ScheduleVote(
            id: 'vote-1',
            tripId: 'trip',
            scheduleId: 'schedule',
            userId: 'owner',
            vote: true,
            createdAt: '2026-07-02T00:00:00Z',
          ),
        ],
      ),
    );

    await tester.pumpResponsive(
      width: 320,
      child: WishlistItemCard(
        schedule: _schedule,
        memo: memo,
        currentUserId: 'owner',
        isViewer: false,
        onVote: (_, _) async {},
        onDelete: (_) async {},
        onTap: () {},
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('wishlist filter chips keep a safe touch target at text scale', (
    tester,
  ) async {
    await tester.pumpResponsive(
      width: 320,
      child: WishlistFilterChips(
        selectedCategory: PlaceCategory.restaurant,
        onSelected: (_) {},
      ),
    );

    expect(tester.getSize(find.byType(WishlistFilterChips)).height, 54);
    expect(tester.takeException(), isNull);
  });
}

const _trip = Trip(
  id: 'trip',
  title: '긴 이름의 여행',
  startDate: '2026-07-02',
  endDate: '2026-07-05',
  description: '',
  baseCurrency: 'KRW',
);

const _owner = TripMember(
  id: 'owner',
  name: '아주긴이름의멤버',
  role: 'owner',
  status: 'accepted',
);

const _dashboardOwner = User(
  id: 'owner',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-01T00:00:00Z',
);

const _schedule = ScheduleItem(
  id: 'schedule',
  tripId: 'trip',
  title: '아주 긴 일정 제목이 작은 화면에서도 버튼과 겹치지 않아야 합니다',
  description: '작은 화면에서 두 줄까지 표시되는 긴 메모입니다',
  startAt: '2026-07-02T09:30:00+09:00',
  endAt: '2026-07-02T10:30:00+09:00',
  sortOrder: 0,
  createdBy: 'owner',
  status: 'confirmed',
);

TripWorkspace _workspace({required List<ScheduleVote> scheduleVotes}) {
  return TripWorkspace(
    trip: _trip,
    members: const [_owner],
    places: const [],
    schedules: const [_schedule],
    expenses: const [],
    photos: const [],
    scheduleVotes: scheduleVotes,
    shoppingItems: const [],
  );
}

class _TestShoppingListViewModel extends ShoppingListViewModel {
  @override
  List<ShoppingItem> build(String arg) => const [];

  @override
  void initialize(List<ShoppingItem> items) {
    state = items;
  }
}

class _WorkspaceNavigationHarness extends StatefulWidget {
  const _WorkspaceNavigationHarness();

  @override
  State<_WorkspaceNavigationHarness> createState() =>
      _WorkspaceNavigationHarnessState();
}

class _WorkspaceNavigationHarnessState
    extends State<_WorkspaceNavigationHarness> {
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
        Expanded(
          child:
              _selectedIndex == 4
                  ? TripShoppingTab(
                    workspace: _workspace(scheduleVotes: const []),
                  )
                  : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

extension on WidgetTester {
  Future<void> pumpResponsive({required double width, required Widget child}) {
    return pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: MediaQuery(
          data: MediaQueryData(
            size: Size(width, 640),
            textScaler: const TextScaler.linear(1.3),
          ),
          child: Scaffold(
            body: Center(child: SizedBox(width: width, child: child)),
          ),
        ),
      ),
    );
  }
}
