import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/data/models/trip_models.dart';

class ProfileSettingsCard extends ConsumerWidget {
  final UserProfile profile;
  final VoidCallback? onGoToTrips;

  const ProfileSettingsCard({
    super.key,
    required this.profile,
    this.onGoToTrips,
  });

  void _showCurrencyPicker(
    BuildContext context,
    WidgetRef ref,
    String currentCurrency,
  ) {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return;
    const currencies = ['KRW', 'JPY', 'USD', 'EUR', 'CNY', 'TWD'];
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = AppColors.of(sheetContext);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.s20,
                  AppSpacing.s20,
                  AppSpacing.s20,
                  AppSpacing.s8,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '기준 통화 선택',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              ...currencies.map(
                (c) => ListTile(
                  title: Text(
                    c,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight:
                          c == currentCurrency
                              ? FontWeight.bold
                              : FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                  trailing:
                      c == currentCurrency
                          ? Icon(
                            Icons.check_rounded,
                            color: colors.primary,
                            size: 20,
                          )
                          : null,
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    if (c == currentCurrency) return;
                    await ref
                        .read(profileViewModelProvider.notifier)
                        .updateProfile(userId: userId, baseCurrency: c);
                    await ref.read(myPageStatsProvider.notifier).loadStats();
                  },
                ),
              ),
              Gaps.h8,
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppDecorations.borderXLarge,
        border: Border.all(
          color: colors.border.withValues(alpha: 0.5),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 4,
            ),
            title: Text(
              '다크 모드',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: AppColors.of(context).textPrimary,
              ),
            ),
            trailing: Switch(
              value: ref.watch(themeModeProvider) == ThemeMode.dark,
              onChanged: (isDark) {
                ref
                    .read(themeModeProvider.notifier)
                    .setThemeMode(isDark ? ThemeMode.dark : ThemeMode.light);
              },
              activeTrackColor: AppColors.of(context).primary,
              activeThumbColor: Colors.white,
            ),
          ),
          Divider(
            height: 1,
            indent: 20,
            endIndent: 20,
            color: AppColors.of(context).border,
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 4,
            ),
            title: Text(
              '기준 통화',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: AppColors.of(context).textPrimary,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  profile.baseCurrency,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.of(context).primary,
                  ),
                ),
                Gaps.w6,
                Icon(
                  Icons.arrow_forward_rounded,
                  color: AppColors.of(context).textSecondary,
                  size: 16,
                ),
              ],
            ),
            onTap:
                () => _showCurrencyPicker(context, ref, profile.baseCurrency),
          ),
          Divider(
            height: 1,
            indent: 20,
            endIndent: 20,
            color: AppColors.of(context).border,
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 4,
            ),
            title: Text(
              '메인 여정 리스트로 가기',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: AppColors.of(context).textPrimary,
              ),
            ),
            trailing: Icon(
              Icons.arrow_forward_rounded,
              color: AppColors.of(context).textSecondary,
              size: 16,
            ),
            onTap: onGoToTrips,
          ),
          Divider(
            height: 1,
            indent: 20,
            endIndent: 20,
            color: AppColors.of(context).border,
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 4,
            ),
            title: const Text(
              '로그아웃',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            trailing: const Icon(
              Icons.logout_rounded,
              color: AppColors.textSecondary,
              size: 16,
            ),
            onTap: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder:
                    (dialogContext) => Dialog(
                      backgroundColor: AppColors.surface,
                      elevation: 8,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 28,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 56,
                              height: 56,
                              decoration: BoxDecoration(
                                color: colors.dangerLight,
                                shape: BoxShape.circle,
                              ),
                              child: Center(
                                child: Icon(
                                  Icons.logout_rounded,
                                  color: colors.danger,
                                  size: 28,
                                ),
                              ),
                            ),
                            Gaps.h20,
                            const Text(
                              '로그아웃 하시겠습니까?',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: AppColors.textPrimary,
                                letterSpacing: -0.5,
                              ),
                            ),
                            Gaps.h8,
                            const Text(
                              '로그아웃하시면 현재 계정의 여행 정보 동기화가 중단되며 로그인 화면으로 이동합니다.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                color: AppColors.textSecondary,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: 28),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed:
                                        () =>
                                            Navigator.pop(dialogContext, false),
                                    style: OutlinedButton.styleFrom(
                                      padding: AppSpacing.v14,
                                      side: const BorderSide(
                                        color: Color(0xFFE5E7EB),
                                        width: AppBorders.widthRegular,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            AppDecorations.borderLarge,
                                      ),
                                      foregroundColor: AppColors.textSecondary,
                                    ),
                                    child: const Text(
                                      '취소',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                                Gaps.w12,
                                Expanded(
                                  child: ElevatedButton(
                                    onPressed:
                                        () =>
                                            Navigator.pop(dialogContext, true),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.danger,
                                      foregroundColor: Colors.white,
                                      padding: AppSpacing.v14,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            AppDecorations.borderLarge,
                                      ),
                                    ),
                                    child: const Text(
                                      '로그아웃',
                                      style: TextStyle(
                                        fontSize: 14,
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
              if (confirm == true) {
                final result = await ref.read(authRepositoryProvider).signOut();

                result.when(
                  success: (_) {
                    if (context.mounted) {
                      context.go('/login');
                    }
                  },
                  failure: (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            error.toString().replaceAll('Exception: ', ''),
                          ),
                        ),
                      );
                    }
                  },
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
