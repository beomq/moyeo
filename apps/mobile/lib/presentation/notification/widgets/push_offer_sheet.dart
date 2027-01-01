import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

/// The app's own words before the system asks, because the system asks once.
Future<bool> showPushOffer(BuildContext context) async =>
    await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const _PushOffer(),
    ) ??
    false;

class _PushOffer extends StatelessWidget {
  const _PushOffer();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s24,
          AppSpacing.s8,
          AppSpacing.s24,
          AppSpacing.s16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Icon(
              Icons.notifications_none_outlined,
              size: 40,
              color: colors.primary,
            ),
            Gaps.h16,
            Text(
              '여행 소식을 알림으로 받을까요?',
              textAlign: TextAlign.center,
              style: AppTextStyles.titleMedium.copyWith(
                color: colors.textPrimary,
              ),
            ),
            Gaps.h8,
            Text(
              '새 멤버가 참여하거나 보낼 돈이 생기면 알려 드려요.\n마이페이지에서 언제든 바꿀 수 있어요.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(
                height: 1.5,
                color: colors.textSecondary,
              ),
            ),
            Gaps.h24,
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('알림 받기'),
            ),
            Gaps.h4,
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('나중에'),
            ),
          ],
        ),
      ),
    );
  }
}
