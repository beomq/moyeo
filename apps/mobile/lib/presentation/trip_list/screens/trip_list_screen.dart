import 'package:moyeo/presentation/common_widgets/app_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

import 'package:moyeo/presentation/common_widgets/app_icon_button.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/app_section_header.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/profile/screens/profile_screen.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';

import '../widgets/trip_invite_dialog.dart';
import '../widgets/add_trip_dialog.dart';
import '../widgets/main_trip_card.dart';
import '../widgets/sub_trip_card.dart';
import '../widgets/trip_list_actions.dart';

class TripListScreen extends ConsumerStatefulWidget {
  const TripListScreen({super.key});

  @override
  ConsumerState<TripListScreen> createState() => _TripListScreenState();
}

class _TripListScreenState extends ConsumerState<TripListScreen> {
  int _currentTabIndex = 0;
  bool _visitedProfile = false;
  Set<String> _lastPrecachedUrls = const {};

  void _openDialog(Widget dialog, {bool useSafeArea = true}) {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    showDialog<void>(
      context: context,
      useSafeArea: useSafeArea,
      builder: (_) => dialog,
    );
  }

  Widget _actions(AdaptiveLayoutMetrics metrics) => _constrainListItem(
    metrics,
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s24),
      child: TripListActions(
        onCreate: () => _openDialog(const AddTripDialog(), useSafeArea: false),
        onJoin: () => _openDialog(const TripInviteDialog()),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final unreadCount = ref.watch(notificationUnreadCountProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: IndexedStack(
          index: _currentTabIndex,
          children: [
            _buildTripListBody(context, ref, unreadCount),
            if (_visitedProfile)
              TickerMode(
                enabled: _currentTabIndex == 1,
                child: ProfileScreen(
                  active: _currentTabIndex == 1,
                  onGoToTrips: () => setState(() => _currentTabIndex = 0),
                ),
              )
            else
              const SizedBox.shrink(),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(
            top: BorderSide(
              color:
                  isDark ? colors.border : colors.border.withValues(alpha: 0.5),
              width: 0.5,
            ),
          ),
        ),
        child: BottomNavigationBar(
          currentIndex: _currentTabIndex,
          onTap: (index) {
            if (index == _currentTabIndex) return;
            if (index == 1) ref.invalidate(myPageStatsProvider);
            setState(() {
              if (index == 1) _visitedProfile = true;
              _currentTabIndex = index;
            });
          },
          backgroundColor: colors.surface,
          selectedItemColor: colors.primary,
          unselectedItemColor: colors.textLight,
          selectedLabelStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
          unselectedLabelStyle: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.normal,
          ),
          type: BottomNavigationBarType.fixed,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.explore_outlined),
              activeIcon: Icon(Icons.explore),
              label: '여행',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: '마이페이지',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTripListBody(
    BuildContext context,
    WidgetRef ref,
    int unreadCount,
  ) {
    final tripListState = ref.watch(tripListViewModelProvider);
    final refreshing = ref.watch(tripListRefreshingProvider);

    return AdaptiveLayoutBuilder(
      builder: (context, metrics) {
        return Column(
          children: [
            _buildHeader(context, unreadCount, metrics),
            if (!refreshing &&
                tripListState.whenOrNull(
                      success: (_, _, _, _, _, _, cached) => cached,
                    ) ==
                    true)
              _constrainListItem(
                metrics,
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s16,
                  ),
                  child: Row(
                    children: [
                      const Expanded(child: Text('새로 불러오지 못해 이전 목록을 보여 드려요.')),
                      TextButton(
                        onPressed:
                            () =>
                                ref
                                    .read(tripListViewModelProvider.notifier)
                                    .loadTrips(),
                        child: const Text('다시 시도'),
                      ),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh:
                    () =>
                        ref
                            .read(tripListViewModelProvider.notifier)
                            .loadTrips(),
                child: tripListState.when(
                  initial: () => _buildSkeletonBody(metrics),
                  loading: () => _buildSkeletonBody(metrics),
                  error:
                      (_) => ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          _actions(metrics),
                          AppErrorState(
                            message: '여행 목록을 불러오지 못했어요.',
                            onRetry: () => ref.read(tripListViewModelProvider.notifier).loadTrips(),
                          ),
                        ],
                      ),
                  success: (
                    trips,
                    mainTrip,
                    upcomingList,
                    pastList,
                    precacheImageUrls,
                    ongoingList,
                    _,
                  ) {
                    if (trips.isEmpty) {
                      return SingleChildScrollView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: MediaQuery.sizeOf(context).height * 0.7),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _constrainListItem(metrics, AppEmptyState(
                                icon: Icons.flight_takeoff,
                                title: '아직 여행이 없어요',
                                subtitle: '새 여행을 만들거나 초대 코드로 참여할 수 있어요',
                              )),
                              _actions(metrics),
                            ],
                          ),
                        ),
                      );
                    }

                    final today = ref.read(tripListClockProvider)();
                    final todayMidnight = DateTime(
                      today.year,
                      today.month,
                      today.day,
                    );

                    final currentUrls = precacheImageUrls;
                    final currentSet = currentUrls.toSet();
                    if (currentSet.difference(_lastPrecachedUrls).isNotEmpty ||
                        _lastPrecachedUrls.difference(currentSet).isNotEmpty) {
                      _lastPrecachedUrls = currentSet;
                      WidgetsBinding.instance.addPostFrameCallback((_) async {
                        if (!mounted) return;
                        for (final url in currentUrls) {
                          await precacheImage(
                            AppNetworkImage.providerFor(url),
                            context,
                          ).catchError((e) {
                            debugPrint(
                              'Failed to precache trip cover: $url, error: $e',
                            );
                          });
                        }
                      });
                    }

                    return _buildTripList(
                      context,
                      metrics,
                      mainTrip,
                      todayMidnight,
                      ongoingList,
                      upcomingList,
                      pastList,
                    );
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTripList(
    BuildContext context,
    AdaptiveLayoutMetrics metrics,
    Trip mainTrip,
    DateTime todayMidnight,
    List<Trip> ongoingList,
    List<Trip> upcomingList,
    List<Trip> pastList,
  ) {
    final hasMainTrip = mainTrip.id.isNotEmpty;
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount:
          2 + // 만들기·참여와 마지막 여백
          (hasMainTrip ? 2 : 0) +
          (ongoingList.isNotEmpty ? ongoingList.length + 1 : 0) +
          (upcomingList.isNotEmpty ? upcomingList.length + 1 : 0) +
          (pastList.isNotEmpty ? pastList.length + 1 : 0),
      itemBuilder:
          (context, index) => _buildTripListItem(
            context,
            metrics,
            index,
            mainTrip,
            todayMidnight,
            ongoingList,
            upcomingList,
            pastList,
          ),
    );
  }

  Widget _buildTripListItem(
    BuildContext context,
    AdaptiveLayoutMetrics metrics,
    int index,
    Trip mainTrip,
    DateTime todayMidnight,
    List<Trip> ongoingList,
    List<Trip> upcomingList,
    List<Trip> pastList,
  ) {
    if (index == 0) return _actions(metrics);
    var offset = 1;
    if (mainTrip.id.isNotEmpty) {
      if (index == offset) {
        return _constrainListItem(
          metrics,
          AppSectionHeader(
            title:
                DateTime.tryParse(mainTrip.startDate)?.isAfter(todayMidnight) ??
                        false
                    ? '가장 가까운 여행'
                    : '진행 중인 여행',
            style: AppSectionHeaderStyle.tab,
            isActive: true,
            padding: _sectionPadding(metrics),
          ),
        );
      }
      offset++;
      if (index == offset) {
        return _constrainListItem(
          metrics,
          MainTripCard(trip: mainTrip, todayMidnight: todayMidnight),
        );
      }
      offset++;
    }
    if (ongoingList.isNotEmpty) {
      if (index == offset) {
        return _constrainListItem(
          metrics,
          AppSectionHeader(
            title: '진행 중 (${ongoingList.length})',
            style: AppSectionHeaderStyle.tab,
            isActive: false,
            padding: _sectionPadding(metrics),
          ),
        );
      }
      offset++;
      if (index < offset + ongoingList.length) {
        final trip = ongoingList[index - offset];
        return _constrainListItem(
          metrics,
          SubTripCard(trip: trip, todayMidnight: todayMidnight, isPast: false),
        );
      }
      offset += ongoingList.length;
    }
    if (upcomingList.isNotEmpty) {
      if (index == offset) {
        return _constrainListItem(
          metrics,
          AppSectionHeader(
            title: '다가오는 여행 (${upcomingList.length})',
            style: AppSectionHeaderStyle.tab,
            isActive: false,
            padding: _sectionPadding(metrics),
          ),
        );
      }
      offset++;
      if (index < offset + upcomingList.length) {
        final trip = upcomingList[index - offset];
        return _constrainListItem(
          metrics,
          SubTripCard(trip: trip, todayMidnight: todayMidnight, isPast: false),
        );
      }
      offset += upcomingList.length;
    }
    if (pastList.isNotEmpty) {
      if (index == offset) {
        return _constrainListItem(
          metrics,
          AppSectionHeader(
            title: '지난 여행 (${pastList.length})',
            style: AppSectionHeaderStyle.tab,
            isActive: false,
            padding: _sectionPadding(metrics),
          ),
        );
      }
      offset++;
      if (index < offset + pastList.length) {
        final trip = pastList[index - offset];
        return _constrainListItem(
          metrics,
          SubTripCard(trip: trip, todayMidnight: todayMidnight, isPast: true),
        );
      }
      offset += pastList.length;
    }
    return Gaps.h32;
  }

  Widget _buildSkeletonBody(AdaptiveLayoutMetrics metrics) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        _actions(metrics),
        _constrainListItem(
          metrics,
          AppSectionHeader(
            title: '여행을 불러오는 중',
            style: AppSectionHeaderStyle.tab,
            isActive: true,
            padding: _sectionPadding(metrics),
          ),
        ),
        _constrainListItem(metrics, const MainTripCardSkeleton()),
        Gaps.h32,
      ],
    );
  }

  Widget _constrainListItem(AdaptiveLayoutMetrics metrics, Widget child) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: metrics.contentMaxWidth),
        child: child,
      ),
    );
  }

  EdgeInsets _sectionPadding(AdaptiveLayoutMetrics metrics) {
    return EdgeInsets.only(
      left: metrics.horizontalPadding,
      right: metrics.horizontalPadding,
      top: AppSpacing.s20,
      bottom: AppSpacing.s12,
    );
  }

  Widget _buildHeader(
    BuildContext context,
    int unreadCount,
    AdaptiveLayoutMetrics metrics,
  ) {
    final colors = AppColors.of(context);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: metrics.contentMaxWidth),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: metrics.horizontalPadding,
            vertical: AppSpacing.s16,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                      '나의 여행',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
              ),
              Gaps.w12,
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AppIconButton(
                        icon: Icons.notifications_none,
                        tooltip: '알림',
                        onPressed: () {
                          context.push('/notifications');
                        },
                      ),
                      if (unreadCount > 0)
                        Positioned(
                          right: -4,
                          top: -4,
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: AppColors.danger,
                              shape: BoxShape.circle,
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 18,
                              minHeight: 18,
                            ),
                            child: Text(
                              unreadCount > 99 ? '99+' : '$unreadCount',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
