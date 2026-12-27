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
import '../widgets/new_journal_card.dart';

class TripListScreen extends ConsumerStatefulWidget {
  const TripListScreen({super.key});

  @override
  ConsumerState<TripListScreen> createState() => _TripListScreenState();
}

class _TripListScreenState extends ConsumerState<TripListScreen> {
  int _currentTabIndex = 0;
  bool _visitedProfile = false;
  Set<String> _lastPrecachedUrls = const {};

  void _showInviteJoinDialog() {
    showDialog(
      context: context,
      builder: (context) => const TripInviteDialog(),
    );
  }

  void _showAddTripDialog() {
    showDialog(
      context: context,
      useRootNavigator: true,
      builder: (context) => const AddTripDialog(),
    );
  }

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

    return AdaptiveLayoutBuilder(
      builder: (context, metrics) {
        return Column(
          children: [
            _buildHeader(context, unreadCount, metrics),
            if (tripListState.whenOrNull(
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
                      (message) => AppErrorState(
                        message: message,
                        onRetry:
                            () =>
                                ref
                                    .read(tripListViewModelProvider.notifier)
                                    .loadTrips(),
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
                        child: SizedBox(
                          height: MediaQuery.of(context).size.height * 0.7,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: metrics.contentMaxWidth,
                              ),
                              child: AppEmptyState(
                                icon: Icons.flight_takeoff,
                                title: '등록된 여행이 없습니다.',
                                subtitle: '첫 여행을 만들거나 초대 링크로 참여해 보세요!',
                                actionLabel: '여행 만들기',
                                onAction: _showAddTripDialog,
                              ),
                            ),
                          ),
                        ),
                      );
                    }

                    final today = DateTime.now();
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
          2 +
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
    var offset = 0;
    if (mainTrip.id.isNotEmpty) {
      if (index == offset) {
        return _constrainListItem(
          metrics,
          AppSectionHeader(
            title: '진행 중 / 가장 가까운 여행',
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
    if (index == offset) {
      return _constrainListItem(
        metrics,
        NewJournalCard(onTap: _showAddTripDialog),
      );
    }
    offset++;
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
        _constrainListItem(
          metrics,
          AppSectionHeader(
            title: '진행 중 / 가장 가까운 여행',
            style: AppSectionHeaderStyle.tab,
            isActive: true,
            padding: _sectionPadding(metrics),
          ),
        ),
        _constrainListItem(metrics, const MainTripCardSkeleton()),
        _constrainListItem(metrics, NewJournalCard(onTap: _showAddTripDialog)),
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'CURATED JOURNEYS',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: colors.textLight,
                        letterSpacing: 0.8,
                      ),
                    ),
                    Gaps.h4,
                    Text(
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
                  ],
                ),
              ),
              Gaps.w12,
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppIconButton(
                    icon: Icons.add_link,
                    tooltip: '초대 코드로 참여',
                    onPressed: _showInviteJoinDialog,
                  ),
                  Gaps.w8,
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
            ],
          ),
        ),
      ),
    );
  }
}
