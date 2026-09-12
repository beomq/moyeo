import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/profile/viewmodels/account_deletion_controller.dart';

import '../widgets/profile_info_card.dart';
import '../widgets/profile_budget_card.dart';
import '../widgets/profile_category_stats_card.dart';
import '../widgets/profile_companions_card.dart';
import '../widgets/profile_settings_card.dart';
import '../widgets/account_deletion_section.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  final VoidCallback? onGoToTrips;
  final VoidCallback? onOpenVisitMap;
  final VoidCallback? onOpenVisitHistory;

  const ProfileScreen({
    super.key,
    this.onGoToTrips,
    this.onOpenVisitMap,
    this.onOpenVisitHistory,
  });

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      _loadInitialProfile();
    });
  }

  void _loadInitialProfile() {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId != null) {
      ref.read(profileViewModelProvider.notifier).loadProfile(userId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileState = ref.watch(profileViewModelProvider);
    final stats = ref.watch(myPageStatsProvider);
    final tripListState = ref.watch(tripListViewModelProvider);
    final userId = ref.watch(currentUserProvider)?.id;
    final accountDeletionState = ref.watch(accountDeletionControllerProvider);
    ref.listen(accountDeletionControllerProvider, (previous, next) {
      if (previous?.status != AccountDeletionStatus.completed &&
          next.status == AccountDeletionStatus.completed &&
          context.mounted) {
        context.go('/login');
      }
    });

    if (userId == null) {
      return const Scaffold(body: Center(child: Text('로그인이 필요한 화면입니다.')));
    }

    String activeTripBadge = '활성 여행 없음';
    if (tripListState.runtimeType.toString().contains('Success') ||
        tripListState.toString().startsWith('TripListState.success')) {
      try {
        final trips = (tripListState as dynamic).trips as List<dynamic>;
        final today = DateTime.now();
        final todayMidnight = DateTime(today.year, today.month, today.day);
        final upcoming =
            trips.where((t) {
              final s =
                  DateTime.tryParse((t as dynamic).startDate as String) ??
                  todayMidnight;
              return s.isAfter(todayMidnight) ||
                  s.isAtSameMomentAs(todayMidnight);
            }).toList();
        if (upcoming.isNotEmpty) {
          upcoming.sort(
            (a, b) => ((a as dynamic).startDate as String).compareTo(
              (b as dynamic).startDate as String,
            ),
          );
          final nearestStart =
              DateTime.tryParse(
                (upcoming.first as dynamic).startDate as String,
              ) ??
              todayMidnight;
          final diff = nearestStart.difference(todayMidnight).inDays;
          if (diff == 0) {
            activeTripBadge = 'D-Day 활성 여행 보유';
          } else {
            activeTripBadge = 'D-$diff 활성 여행 보유';
          }
        }
      } catch (_) {}
    }

    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Scaffold(
        backgroundColor: AppColors.of(context).background,
        body: SafeArea(
          child: profileState.when(
            initial: () => const Center(child: LoadingIndicator()),
            loading:
                () => const Center(
                  child: LoadingIndicator(message: '프로필을 불러오는 중...'),
                ),
            error:
                (message) => AppErrorState(
                  message: message,
                  onRetry: _loadInitialProfile,
                ),
            success: (profile) {
              return RefreshIndicator(
                onRefresh: () async {
                  _loadInitialProfile();
                  await ref.read(myPageStatsProvider.notifier).loadStats();
                },
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.s24,
                    vertical: AppSpacing.s16,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'GLOBAL PROFILES',
                            style: AppTextStyles.caption.copyWith(
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.8,
                            ),
                          ),
                          Gaps.h4,
                          Text(
                            '마이페이지',
                            style: AppTextStyles.titleLarge.copyWith(
                              fontSize: 28,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ],
                      ),
                      Gaps.h24,
                      ProfileInfoCard(
                        profile: profile,
                        activeTripBadge: activeTripBadge,
                      ),
                      Gaps.h16,
                      if (stats.errorMessage case final message?) ...[
                        Semantics(
                          container: true,
                          liveRegion: true,
                          child: AppErrorState(
                            message: message,
                            onRetry: () {
                              ref
                                  .read(myPageStatsProvider.notifier)
                                  .loadStats();
                            },
                          ),
                        ),
                        Gaps.h16,
                      ] else ...[
                        ProfileBudgetCard(stats: stats),
                        Gaps.h16,
                        ProfileCategoryStatsCard(stats: stats),
                        Gaps.h16,
                        ProfileCompanionsCard(stats: stats),
                        Gaps.h16,
                      ],
                      Material(
                        color: AppColors.of(context).surface,
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderLarge,
                          side: BorderSide(color: AppColors.of(context).border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            ListTile(
                              key: const ValueKey('profile-visit-map'),
                              leading: Icon(
                                Icons.public,
                                color: AppColors.of(context).primary,
                              ),
                              title: const Text('내 방문 지도'),
                              subtitle: const Text('확인한 개인 방문을 나라별로 살펴봐요'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: widget.onOpenVisitMap ??
                                  () => context.push('/visits/map'),
                            ),
                            Divider(
                              height: AppBorders.widthRegular,
                              color: AppColors.of(context).border,
                            ),
                            ListTile(
                              key: const ValueKey('profile-visit-history'),
                              leading: Icon(
                                Icons.history,
                                color: AppColors.of(context).primary,
                              ),
                              title: const Text('개인 방문 기록'),
                              subtitle: const Text('지난 여행을 추가하거나 기록을 관리해요'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: widget.onOpenVisitHistory ??
                                  () => context.push('/visits'),
                            ),
                          ],
                        ),
                      ),
                      Gaps.h16,
                      ProfileSettingsCard(
                        profile: profile,
                        onGoToTrips: widget.onGoToTrips,
                      ),
                      Gaps.h16,
                      AccountDeletionSection(
                        state: accountDeletionState,
                        onRequestDeletion:
                            ref
                                .read(
                                  accountDeletionControllerProvider.notifier,
                                )
                                .requestDeletion,
                        onRetry:
                            ref
                                .read(
                                  accountDeletionControllerProvider.notifier,
                                )
                                .retry,
                        onReauthenticate:
                            ref
                                .read(
                                  accountDeletionControllerProvider.notifier,
                                )
                                .reauthenticateAndRetry,
                      ),
                      Gaps.h24,
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
