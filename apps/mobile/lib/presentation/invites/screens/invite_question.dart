import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';

class InviteQuestion extends StatelessWidget {
  const InviteQuestion({
    super.key,
    required this.invite,
    required this.busy,
    required this.onConfirm,
    required this.onLater,
    this.error,
  });

  final InvitePreview invite;
  final bool busy;
  final VoidCallback onConfirm;
  final VoidCallback onLater;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final member = invite.memberTripId != null;
    final small = AppTextStyles.bodySmall.copyWith(color: colors.textSecondary);
    return Padding(
      padding: AppSpacing.all24,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              member ? '이미 함께하는 여행이에요' : '이 여행에 참여할까요?',
              textAlign: TextAlign.center,
              style: AppTextStyles.titleLarge.copyWith(
                color: colors.textPrimary,
              ),
            ),
            Gaps.h20,
            Container(
              padding: AppSpacing.all20,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: AppDecorations.borderLarge,
                border: Border.all(color: colors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    invite.title,
                    style: AppTextStyles.titleMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  Gaps.h8,
                  Text(
                    invite.period.label(duration: true),
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            if (!member) ...[
              Gaps.h12,
              Text(
                '참여하면 일정, 경비, 사진을 함께 봐요.',
                textAlign: TextAlign.center,
                style: small,
              ),
            ],
            if (error case final message?) ...[
              Gaps.h12,
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodySmall.copyWith(color: colors.danger),
                ),
              ),
            ],
            Gaps.h24,
            CustomButton(
              text: member ? '여행 열기' : '참여하기',
              isLoading: busy,
              enabled: !busy,
              onPressed: onConfirm,
            ),
            Gaps.h8,
            CustomButton.outlined(
              text: member ? '내 여행으로 가기' : '나중에',
              enabled: !busy,
              onPressed: onLater,
            ),
            if (!member) ...[
              Gaps.h12,
              Text(
                '나중에 참여하려면 받은 링크를 다시 눌러 주세요.',
                textAlign: TextAlign.center,
                style: small,
              ),
            ],
            if (error != null) const Center(child: InviteExit()),
          ],
        ),
      ),
    );
  }
}

/// Leaving after a temporary failure keeps the link, unlike choosing 나중에.
class InviteExit extends StatelessWidget {
  const InviteExit({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: PressInk(
      onTap: () => context.go('/trips'),
      canRequestFocus: true,
      decoration: BoxDecoration(borderRadius: AppDecorations.borderLarge),
      child: Padding(
        padding: AppSpacing.all12,
        child: Text(
          '내 여행으로 가기',
          style: AppTextStyles.bodySmall.copyWith(
            color: context.colors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}
