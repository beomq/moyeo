import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/app_section_header.dart';

import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/profile/screens/profile_screen.dart';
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
    final notifications = ref.watch(notificationViewModelProvider);
    final unreadCount = notifications.where((n) => !n.isRead).length;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: IndexedStack(
          index: _currentTabIndex,
          children: [
            _buildTripListBody(context, ref, unreadCount),
            ProfileScreen(
              onGoToTrips: () {
                setState(() {
                  _currentTabIndex = 0;
                });
              },
            ),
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
            setState(() {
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
              label: '여정들',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: '마이 페이지',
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

    return Column(
      children: [
        _buildHeader(context, ref, unreadCount),
        Expanded(
          child: RefreshIndicator(
            onRefresh:
                () => ref.read(tripListViewModelProvider.notifier).loadTrips(),
            child: tripListState.when(
              initial: () => _buildSkeletonBody(),
              loading: () => _buildSkeletonBody(),
              error:
                  (message) => AppErrorState(
                    message: message,
                    onRetry:
                        () =>
                            ref
                                .read(tripListViewModelProvider.notifier)
                                .loadTrips(),
                  ),
              success: (trips) {
                if (trips.isEmpty) {
                  return SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    child: SizedBox(
                      height: MediaQuery.of(context).size.height * 0.7,
                      child: AppEmptyState(
                        icon: Icons.flight_takeoff,
                        title: '등록된 여행이 없습니다.',
                        subtitle: '새로운 여행에 참여해 보세요!',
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

                // 메인 여행 탐색: 진행 중이거나 가장 가까운 여정
                Trip? mainTrip;
                final liveTrips =
                    trips.where((t) {
                      final s = DateTime.tryParse(t.startDate) ?? todayMidnight;
                      final e = DateTime.tryParse(t.endDate) ?? todayMidnight;
                      return (todayMidnight.isAfter(s) ||
                              todayMidnight.isAtSameMomentAs(s)) &&
                          (todayMidnight.isBefore(e) ||
                              todayMidnight.isAtSameMomentAs(e));
                    }).toList();

                if (liveTrips.isNotEmpty) {
                  mainTrip = liveTrips.first;
                } else {
                  final upcomingTrips =
                      trips.where((t) {
                        final s =
                            DateTime.tryParse(t.startDate) ?? todayMidnight;
                        return s.isAfter(todayMidnight);
                      }).toList();

                  if (upcomingTrips.isNotEmpty) {
                    upcomingTrips.sort(
                      (a, b) => a.startDate.compareTo(b.startDate),
                    );
                    mainTrip = upcomingTrips.first;
                  }
                }

                mainTrip ??= trips.first;

                // 다가오는 여정
                final upcomingList =
                    trips.where((t) {
                      if (t.id == mainTrip?.id) return false;
                      final s = DateTime.tryParse(t.startDate) ?? todayMidnight;
                      return s.isAfter(todayMidnight);
                    }).toList();
                upcomingList.sort((a, b) => a.startDate.compareTo(b.startDate));

                // 지난 여정
                final pastList =
                    trips.where((t) {
                      if (t.id == mainTrip?.id) return false;
                      final e = DateTime.tryParse(t.endDate) ?? todayMidnight;
                      return e.isBefore(todayMidnight);
                    }).toList();
                pastList.sort((a, b) => b.endDate.compareTo(a.endDate));

                return _buildTripList(
                  context,
                  mainTrip,
                  todayMidnight,
                  upcomingList,
                  pastList,
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTripList(
    BuildContext context,
    Trip mainTrip,
    DateTime todayMidnight,
    List<Trip> upcomingList,
    List<Trip> pastList,
  ) {
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount:
          4 +
          (upcomingList.isNotEmpty ? upcomingList.length + 1 : 0) +
          (pastList.isNotEmpty ? pastList.length + 1 : 0),
      itemBuilder:
          (context, index) => _buildTripListItem(
            context,
            index,
            mainTrip,
            todayMidnight,
            upcomingList,
            pastList,
          ),
    );
  }

  Widget _buildTripListItem(
    BuildContext context,
    int index,
    Trip mainTrip,
    DateTime todayMidnight,
    List<Trip> upcomingList,
    List<Trip> pastList,
  ) {
    var offset = 0;
    if (index == offset) {
      return AppSectionHeader(
        title: '진행 중 / 가장 가까운 여정',
        style: AppSectionHeaderStyle.tab,
        isActive: true,
        padding: const EdgeInsets.only(
          left: AppSpacing.s24,
          right: AppSpacing.s24,
          top: AppSpacing.s20,
          bottom: AppSpacing.s12,
        ),
      );
    }
    offset++;
    if (index == offset) {
      return MainTripCard(trip: mainTrip, todayMidnight: todayMidnight);
    }
    offset++;
    if (index == offset) {
      return NewJournalCard(onTap: _showAddTripDialog);
    }
    offset++;
    if (upcomingList.isNotEmpty) {
      if (index == offset) {
        return AppSectionHeader(
          title: '다가오는 여정 (${upcomingList.length})',
          style: AppSectionHeaderStyle.tab,
          isActive: false,
          padding: const EdgeInsets.only(
            left: AppSpacing.s24,
            right: AppSpacing.s24,
            top: AppSpacing.s20,
            bottom: AppSpacing.s12,
          ),
        );
      }
      offset++;
      if (index < offset + upcomingList.length) {
        final trip = upcomingList[index - offset];
        return Padding(
          padding: const EdgeInsets.only(
            left: AppSpacing.s24,
            right: AppSpacing.s24,
            bottom: AppSpacing.s16,
          ),
          child: SubTripCard(
            trip: trip,
            todayMidnight: todayMidnight,
            isPast: false,
          ),
        );
      }
      offset += upcomingList.length;
    }
    if (pastList.isNotEmpty) {
      if (index == offset) {
        return AppSectionHeader(
          title: '지난 여정 (${pastList.length})',
          style: AppSectionHeaderStyle.tab,
          isActive: false,
          padding: const EdgeInsets.only(
            left: AppSpacing.s24,
            right: AppSpacing.s24,
            top: AppSpacing.s20,
            bottom: AppSpacing.s12,
          ),
        );
      }
      offset++;
      if (index < offset + pastList.length) {
        final trip = pastList[index - offset];
        return Padding(
          padding: const EdgeInsets.only(
            left: AppSpacing.s24,
            right: AppSpacing.s24,
            bottom: AppSpacing.s16,
          ),
          child: SubTripCard(
            trip: trip,
            todayMidnight: todayMidnight,
            isPast: true,
          ),
        );
      }
      offset += pastList.length;
    }
    return Gaps.h32;
  }

  Widget _buildSkeletonBody() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        AppSectionHeader(
          title: '진행 중 / 가장 가까운 여정',
          style: AppSectionHeaderStyle.tab,
          isActive: true,
          padding: const EdgeInsets.only(
            left: AppSpacing.s24,
            right: AppSpacing.s24,
            top: AppSpacing.s20,
            bottom: AppSpacing.s12,
          ),
        ),
        const MainTripCardSkeleton(),
        NewJournalCard(onTap: _showAddTripDialog),
        Gaps.h32,
      ],
    );
  }

  Widget _buildHeader(BuildContext context, WidgetRef ref, int unreadCount) {
    final colors = AppColors.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s24,
        vertical: AppSpacing.s16,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'CURATED JOURNEYS',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: colors.textLight,
                  letterSpacing: 0.8,
                ),
              ),
              Gaps.h4,
              Text(
                '나의 여정들',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          Row(
            children: [
              GestureDetector(
                onTap: _showInviteJoinDialog,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: colors.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.border),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.add_link,
                    size: 20,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              Gaps.w12,
              Stack(
                clipBehavior: Clip.none,
                children: [
                  GestureDetector(
                    onTap: () {
                      context.push('/notifications');
                    },
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: colors.surface,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.03),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Icon(
                        Icons.notifications_none,
                        size: 20,
                        color: colors.textPrimary,
                      ),
                    ),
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
                            fontSize: 10,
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
    );
  }
}
