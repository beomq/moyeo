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
  final bool active;
  final VoidCallback? onGoToTrips;
  final VoidCallback? onOpenVisitMap;
  final VoidCallback? onOpenVisitHistory;

  const ProfileScreen({
    super.key,
    this.active = true,
    this.onGoToTrips,
    this.onOpenVisitMap,
    this.onOpenVisitHistory,
  });

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  Future<void> _refresh() => ref.read(myPageStatsProvider.notifier).loadStats();

  // Keep the rendered session binding, but check tab visibility at invocation.
  Future<void> Function() _whileActive(Future<void> Function() action) {
    return () async {
      if (mounted && widget.active) await action();
    };
  }

  @override
  Widget build(BuildContext context) {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    if (viewer == null || ref.watch(currentUserProvider)?.id != viewer.userId) {
      return const Scaffold(body: Center(child: Text('로그인이 필요한 화면입니다.')));
    }
    final profileState = ref.watch(profileViewModelProvider);
    final stats =
        widget.active
            ? ref.watch(myPageStatsProvider)
            : const MyPageStats(isLoading: true);
    final mainTrip = ref.watch(
      tripListViewModelProvider.select(
        (state) => state.whenOrNull(
          success:
              (_, main, __, ___, ____, _____, cached) => cached ? null : main,
        ),
      ),
    );
    final accountDeletionState = ref.watch(accountDeletionControllerProvider);
    final deletion = ref.read(accountDeletionControllerProvider.notifier);

    String activeTripBadge = '활성 여행 없음';
    if (mainTrip != null && mainTrip.id.isNotEmpty) {
      final now = ref.watch(tripListClockProvider)();
      final start = DateTime.tryParse(mainTrip.startDate) ?? now;
      final days =
          DateTime.utc(
            start.year,
            start.month,
            start.day,
          ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
      activeTripBadge = switch (days) {
        < 0 => '진행 중인 여행 보유',
        0 => 'D-Day 활성 여행 보유',
        _ => 'D-$days 활성 여행 보유',
      };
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
                (message) => AppErrorState(message: message, onRetry: _refresh),
            success: (profile) {
              if (profile.id != viewer.userId) {
                return const Center(child: LoadingIndicator());
              }
              return RefreshIndicator(
                key: ValueKey(viewer),
                onRefresh: _refresh,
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
                            onRetry: _refresh,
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
                              onTap:
                                  widget.onOpenVisitMap ??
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
                              onTap:
                                  widget.onOpenVisitHistory ??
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
                        onRequestDeletion: _whileActive(
                          deletion.requestDeletion,
                        ),
                        onRetry: _whileActive(deletion.retry),
                        onReauthenticate: _whileActive(
                          deletion.reauthenticateAndRetry,
                        ),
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
