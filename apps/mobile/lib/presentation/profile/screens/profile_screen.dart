import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';

import '../widgets/profile_info_card.dart';
import '../widgets/profile_budget_card.dart';
import '../widgets/profile_category_stats_card.dart';
import '../widgets/profile_companions_card.dart';
import '../widgets/profile_settings_card.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  final VoidCallback? onGoToTrips;
  const ProfileScreen({super.key, this.onGoToTrips});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      _loadInitialProfile();
      ref.read(myPageStatsProvider.notifier).loadStats();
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
        final upcoming = trips.where((t) {
          final s = DateTime.tryParse((t as dynamic).startDate as String) ?? todayMidnight;
          return s.isAfter(todayMidnight) || s.isAtSameMomentAs(todayMidnight);
        }).toList();
        if (upcoming.isNotEmpty) {
          upcoming.sort(
            (a, b) => ((a as dynamic).startDate as String).compareTo(
              (b as dynamic).startDate as String,
            ),
          );
          final nearestStart = DateTime.tryParse(
                (upcoming.first as dynamic).startDate as String,
              ) ?? todayMidnight;
          final diff = nearestStart.difference(todayMidnight).inDays;
          if (diff == 0) {
            activeTripBadge = 'D-Day 활성 여행 보유';
          } else {
            activeTripBadge = 'D-$diff 활성 여행 보유';
          }
        }
      } catch (_) {}
    }

    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: SafeArea(
        child: profileState.when(
          initial: () => const Center(child: LoadingIndicator()),
          loading: () => const Center(
            child: LoadingIndicator(message: '프로필을 불러오는 중...'),
          ),
          error: (message) => Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  message,
                  style: const TextStyle(color: Colors.red, fontSize: 16),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: _loadInitialProfile,
                  child: const Text('다시 시도'),
                ),
              ],
            ),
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
                  horizontal: 24.0,
                  vertical: 16.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'GLOBAL PROFILES',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textLight,
                            letterSpacing: 0.8,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          '마이페이지',
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    ProfileInfoCard(
                      profile: profile,
                      activeTripBadge: activeTripBadge,
                    ),
                    const SizedBox(height: 16),
                    ProfileBudgetCard(
                      stats: stats,
                    ),
                    const SizedBox(height: 16),
                    ProfileCategoryStatsCard(
                      stats: stats,
                    ),
                    const SizedBox(height: 16),
                    ProfileCompanionsCard(
                      stats: stats,
                    ),
                    const SizedBox(height: 16),
                    ProfileSettingsCard(
                      profile: profile,
                      onGoToTrips: widget.onGoToTrips,
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
