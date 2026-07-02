import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_card.dart';
import 'package:moyeo/presentation/photos/screens/trip_photos_tab.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';
import 'package:moyeo/presentation/schedule/widgets/photo_upload_section.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_filter_chips.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_item_card.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';
import 'package:moyeo/core/constants.dart';

void main() {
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
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: DashboardWeatherCard(
              state: TripDashboardState(
                weatherLoading: false,
                cityName: '가고시마',
                currentTemp: 31,
                currentWeatherCode: 0,
                tomorrowWeatherCode: 61,
              ),
              trip: _trip,
            ),
          ),
          SizedBox(width: 12),
          Expanded(
            child: DashboardFxCalculatorCard(
              state: TripDashboardState(
                ratesLoading: false,
                userBaseCurrency: 'KRW',
                targetCurrency: 'JPY',
                rates: {'KRW': 1, 'JPY': 0.11},
              ),
            ),
          ),
        ],
      ),
    );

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
        userBaseCurrency: 'KRW',
        targetCurrency: 'JPY',
        rates: {'KRW': 1, 'JPY': 0.11},
      ),
      TripDashboardState(weatherLoading: true, ratesLoading: true),
    ]) {
      await tester.pumpResponsive(
        width: 673,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: DashboardWeatherCard(state: state, trip: _trip)),
            Gaps.w12,
            Expanded(child: DashboardFxCalculatorCard(state: state)),
          ],
        ),
      );

      expect(tester.takeException(), isNull);
    }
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
