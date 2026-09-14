import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/constants.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_card.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_item_card.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_filter_chips.dart';
import 'package:moyeo/presentation/schedule/widgets/wishlist_item_card.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../support/flutter_sdk.dart';

void main() {
  setUpAll(_loadSuitFonts);

  group('responsive golden surfaces', () {
    for (final surface in _GoldenSurface.values) {
      for (final viewport in _goldenViewports) {
        for (final brightness in Brightness.values) {
          testWidgets(
            '${surface.name} surface renders on ${viewport.name} ${brightness.name}',
            (tester) async {
              final child =
                  surface == _GoldenSurface.workspace
                      ? _WorkspaceGoldenSurface(width: viewport.width)
                      : _TabGoldenSurface(width: viewport.width);

              await tester.pumpGolden(
                width: viewport.width,
                height: viewport.height,
                brightness: brightness,
                child: child,
              );

              await expectLater(
                find.byKey(ValueKey('${surface.name}-surface')),
                matchesGoldenFile(
                  'responsive_surfaces/${surface.name}_${viewport.name}_${brightness.name}.png',
                ),
              );
            },
          );
        }
      }
    }
  });
}

Future<void> _loadSuitFonts() async {
  final suitLoader =
      FontLoader('SUIT')
        ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Medium.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-SemiBold.ttf'))
        ..addFont(rootBundle.load('assets/fonts/SUIT-Bold.ttf'));
  await suitLoader.load();

  final materialLoader = FontLoader('MaterialIcons')
    ..addFont(_loadFontFile(materialIconsFontPath));
  await materialLoader.load();
}

Future<ByteData> _loadFontFile(String path) async {
  final bytes = await File(path).readAsBytes();
  return ByteData.sublistView(bytes);
}

class _WorkspaceGoldenSurface extends StatefulWidget {
  const _WorkspaceGoldenSurface({required this.width});

  final double width;

  @override
  State<_WorkspaceGoldenSurface> createState() =>
      _WorkspaceGoldenSurfaceState();
}

class _WorkspaceGoldenSurfaceState extends State<_WorkspaceGoldenSurface> {
  final _scrollController = ScrollController();
  var _selectedIndex = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = AdaptiveLayout.fromWidth(widget.width);

    return Center(
      key: const ValueKey('workspace-surface'),
      child: SizedBox(
        width: metrics.contentMaxWidth,
        child: CustomScrollView(
          controller: _scrollController,
          slivers: [
            WorkspaceSliverHeader(
              workspace: _workspace,
              dDayText: 'D-8',
              scrollController: _scrollController,
              selectedIndex: _selectedIndex,
              onTabSelected: (index) {
                setState(() {
                  _selectedIndex = index;
                });
              },
            ),
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: WorkspaceTabBar(
                  selectedIndex: 0,
                  onTabSelected: _noopTabSelected,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TabGoldenSurface extends StatelessWidget {
  const _TabGoldenSurface({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    final contentWidth = width < 600 ? width : 720.0;
    final memo = WorkspaceMemo(_workspace);

    return Center(
      key: const ValueKey('tab-surface'),
      child: SizedBox(
        width: contentWidth,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SizedBox(
              height: 220,
              child: Row(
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
                        destinationCurrenciesLoading: false,
                        destinationCurrencies: ['JPY'],
                        sourceCurrency: 'JPY',
                        targetCurrency: 'JPY',
                        userBaseCurrency: 'KRW',
                        rates: {'KRW': 1, 'JPY': 0.11},
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ScheduleTimelineItemCard(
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
            const SizedBox(height: 16),
            WishlistItemCard(
              schedule: _schedule,
              memo: memo,
              currentUserId: 'owner',
              isViewer: false,
              onVote: (_, _) async {},
              onDelete: (_) async {},
              onTap: () {},
            ),
            const SizedBox(height: 16),
            WishlistFilterChips(
              selectedCategory: PlaceCategory.restaurant,
              onSelected: (_) {},
            ),
          ],
        ),
      ),
    );
  }
}

const _trip = Trip(
  id: 'trip',
  title: '가고시마 가족 여행 아주 긴 제목으로 반응형 확인',
  startDate: '2026-07-10',
  endDate: '2026-07-14',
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

const _vote = ScheduleVote(
  id: 'vote-1',
  tripId: 'trip',
  scheduleId: 'schedule',
  userId: 'owner',
  vote: true,
  createdAt: '2026-07-02T00:00:00Z',
);

const _workspace = TripWorkspace(
  trip: _trip,
  members: [_owner],
  places: [],
  schedules: [_schedule],
  expenses: [],
  photos: [],
  scheduleVotes: [_vote],
  shoppingItems: [],
);

void _noopTabSelected(int _) {}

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
  Future<void> pumpGolden({
    required double width,
    required double height,
    required Brightness brightness,
    required Widget child,
  }) async {
    view.devicePixelRatio = 1;
    view.physicalSize = Size(width, height);
    addTearDown(() {
      view.resetDevicePixelRatio();
      view.resetPhysicalSize();
    });

    await pumpWidget(
      ProviderScope(
        overrides: [
          tripListViewModelProvider.overrideWith(_TestTripListViewModel.new),
          currentUserProvider.overrideWith((ref) => _goldenOwner),
          currentWorkspaceViewerProvider.overrideWithValue(_goldenViewer),
        ],
        child: MaterialApp(
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode:
              brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(width, height),
              textScaler: const TextScaler.linear(1.0),
            ),
            child: Scaffold(
              backgroundColor:
                  brightness == Brightness.dark
                      ? darkTheme.scaffoldBackgroundColor
                      : lightTheme.scaffoldBackgroundColor,
              body: child,
            ),
          ),
        ),
      ),
    );
    await pump();
  }
}

const _goldenOwner = User(
  id: 'user-1',
  appMetadata: <String, dynamic>{},
  userMetadata: <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-01T00:00:00Z',
);

const _goldenViewer = WorkspaceViewerIdentity(userId: 'user-1', generation: 1);

enum _GoldenSurface { workspace, tab }

class _GoldenViewport {
  const _GoldenViewport(this.name, this.width, this.height);

  final String name;
  final double width;
  final double height;
}

const _goldenViewports = [
  _GoldenViewport('mini_320x568', 320, 568),
  _GoldenViewport('phone_390x844', 390, 844),
  _GoldenViewport('flip_360x880', 360, 880),
  _GoldenViewport('fold_673x841', 673, 841),
  _GoldenViewport('tablet_portrait_768x1024', 768, 1024),
  _GoldenViewport('tablet_landscape_1024x768', 1024, 768),
];
