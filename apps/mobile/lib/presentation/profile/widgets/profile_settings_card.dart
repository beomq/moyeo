import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/notification/widgets/notification_settings_sheet.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/core/theme/press_mark.dart';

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
                padding: AppSpacing.all20,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '기준 통화 선택',
                    style: AppTextStyles.titleMedium.copyWith(
                      fontSize: 16,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              ...currencies.map(
                (c) => ListTile(
                  title: Text(
                    c,
                    style: AppTextStyles.bodyMedium.copyWith(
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
                    if (c == currentCurrency || !context.mounted) return;
                    final result = await ref
                        .read(profileViewModelProvider.notifier)
                        .updateProfile(userId: userId, baseCurrency: c);
                    if (!context.mounted) return;
                    result.whenOrNull(failure: (error) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(error.toString())),
                      );
                    });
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

  String _themeModeLabel(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.system => '시스템 설정',
      ThemeMode.light => '라이트',
      ThemeMode.dark => '다크',
    };
  }

  void _showThemeModePicker(
    BuildContext context,
    WidgetRef ref,
    ThemeMode currentMode,
  ) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        final colors = AppColors.of(sheetContext);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: AppSpacing.all20,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '화면 테마 선택',
                    style: AppTextStyles.titleMedium.copyWith(
                      fontSize: 16,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              RadioGroup<ThemeMode>(
                groupValue: currentMode,
                onChanged: (selectedMode) async {
                  if (selectedMode == null) return;
                  Navigator.pop(sheetContext);
                  if (selectedMode == currentMode) return;
                  await ref
                      .read(themeModeProvider.notifier)
                      .setThemeMode(selectedMode);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children:
                      ThemeMode.values
                          .map(
                            (mode) => ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: RadioListTile<ThemeMode>(
                                overlayColor: PressMark.none,
                                value: mode,
                                activeColor: colors.primary,
                                title: Text(
                                  _themeModeLabel(mode),
                                  style: AppTextStyles.bodyMedium.copyWith(
                                    fontWeight:
                                        mode == currentMode
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          )
                          .toList(),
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
    final themeMode = ref.watch(themeModeProvider);
    final themeModeLabel = _themeModeLabel(themeMode);

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppDecorations.borderXLarge,
        border: Border.all(color: colors.border.withValues(alpha: 0.5)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: AppDecorations.borderXLarge,
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Semantics(
              label: '화면 테마, 현재 $themeModeLabel',
              button: true,
              child: ListTile(
                minTileHeight: 48,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.s20,
                  vertical: AppSpacing.s4,
                ),
                title: Text(
                  '화면 테마',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      themeModeLabel,
                      style: AppTextStyles.bodySmall.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                    Gaps.w6,
                    Icon(
                      Icons.arrow_forward_rounded,
                      color: colors.textSecondary,
                      size: 16,
                    ),
                  ],
                ),
                onTap: () => _showThemeModePicker(context, ref, themeMode),
              ),
            ),
            Divider(
              height: 1,
              indent: AppSpacing.s20,
              endIndent: AppSpacing.s20,
              color: colors.border,
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical: AppSpacing.s4,
              ),
              title: Text(
                '기준 통화',
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    profile.baseCurrency,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.primary,
                    ),
                  ),
                  Gaps.w6,
                  Icon(
                    Icons.arrow_forward_rounded,
                    color: colors.textSecondary,
                    size: 16,
                  ),
                ],
              ),
              onTap:
                  () => _showCurrencyPicker(context, ref, profile.baseCurrency),
            ),
            Divider(
              height: 1,
              indent: AppSpacing.s20,
              endIndent: AppSpacing.s20,
              color: colors.border,
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical: AppSpacing.s4,
              ),
              title: Text(
                '알림 설정',
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              trailing: Icon(
                Icons.arrow_forward_rounded,
                color: colors.textSecondary,
                size: 16,
              ),
              onTap: () => showNotificationSettings(context),
            ),
            Divider(
              height: 1,
              indent: AppSpacing.s20,
              endIndent: AppSpacing.s20,
              color: colors.border,
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical: AppSpacing.s4,
              ),
              title: Text(
                '여행 목록으로 가기',
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              trailing: Icon(
                Icons.arrow_forward_rounded,
                color: colors.textSecondary,
                size: 16,
              ),
              onTap: onGoToTrips,
            ),
            Divider(
              height: 1,
              indent: AppSpacing.s20,
              endIndent: AppSpacing.s20,
              color: colors.border,
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s20,
                vertical: AppSpacing.s4,
              ),
              title: Text(
                '로그아웃',
                style: AppTextStyles.bodySmall.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              trailing: Icon(
                Icons.logout_rounded,
                color: colors.textSecondary,
                size: 16,
              ),
              onTap: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) {
                    final dialogColors = AppColors.of(dialogContext);
                    return Dialog(
                      backgroundColor: dialogColors.surface,
                      elevation: 8,
                      shape: RoundedRectangleBorder(
                        borderRadius: AppDecorations.borderXLarge,
                      ),
                      child: Padding(
                        padding: AppSpacing.all24,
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
                            Text(
                              '로그아웃할까요?',
                              style: AppTextStyles.titleMedium.copyWith(
                                color: dialogColors.textPrimary,
                              ),
                            ),
                            Gaps.h8,
                            Text(
                              '로그아웃하시면 현재 계정의 여행 정보 동기화가 중단되며 로그인 화면으로 이동해요.',
                              textAlign: TextAlign.center,
                              style: AppTextStyles.bodySmall.copyWith(
                                height: 1.5,
                                color: dialogColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 28),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed:
                                        () => Navigator.pop(dialogContext, false),
                                    style: OutlinedButton.styleFrom(
                                      padding: AppSpacing.v14,
                                      side: BorderSide(
                                        color: dialogColors.border,
                                        width: AppBorders.widthRegular,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: AppDecorations.borderLarge,
                                      ),
                                      foregroundColor: dialogColors.textSecondary,
                                    ).withPressMark(context),
                                    child: Text(
                                      '취소',
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: dialogColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                                Gaps.w12,
                                Expanded(
                                  child: ElevatedButton(
                                    onPressed:
                                        () => Navigator.pop(dialogContext, true),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.danger,
                                      foregroundColor: Colors.white,
                                      padding: AppSpacing.v14,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: AppDecorations.borderLarge,
                                      ),
                                    ).withPressMark(context),
                                    child: const Text(
                                      '로그아웃',
                                      style: AppTextStyles.bodySmall,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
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
      ),
    );
  }
}
