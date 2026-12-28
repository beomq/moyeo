// ignore_for_file: prefer_const_constructors_in_immutables
import 'package:flutter/material.dart';

import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';

/// 공통 Error 상태 위젯.
/// [message] + 재시도 [onRetry] 버튼을 표준화한다.
class AppErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;
  final IconData retryIcon;

  AppErrorState({
    super.key,
    required this.message,
    this.onRetry,
    this.retryLabel = '다시 시도',
    this.retryIcon = Icons.refresh,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return Center(
      child: Padding(
        padding: AppSpacing.all24,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: colors.textSecondary.withAlpha(128),
            ),
            Gaps.h16,
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                color: colors.textSecondary,
                fontSize: 14,
              ),
            ),
            if (onRetry != null) ...[
              Gaps.h16,
              ElevatedButton.icon(
                onPressed: onRetry,
                icon: Icon(retryIcon, size: 18),
                label: Text(retryLabel),
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.buttonBackground,
                  foregroundColor: Colors.white,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
